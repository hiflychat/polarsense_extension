import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../core/database/models/sleep_record.dart';
import '../../core/localization/app_strings.dart';
import '../theme/app_theme.dart';

/// Minimalist banded sleep hypnogram (Apple Health / Oura style) built with pure CustomPainter.
/// Supports smooth touch-scrubbing to inspect exact time, stage, HR, and RMSSD at any 30s epoch.
class HypnogramChart extends ConsumerStatefulWidget {
  final List<SleepEpoch> epochs;

  const HypnogramChart({
    super.key,
    required this.epochs,
  });

  @override
  ConsumerState<HypnogramChart> createState() => _HypnogramChartState();
}

class _HypnogramChartState extends ConsumerState<HypnogramChart> {
  int? _selectedIndex;

  @override
  void didUpdateWidget(covariant HypnogramChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.epochs != widget.epochs) {
      _selectedIndex = null;
    }
  }

  void _updateScrub(Offset localPosition, double chartWidth) {
    if (widget.epochs.isEmpty || chartWidth <= 0) return;
    final frac = (localPosition.dx / chartWidth).clamp(0.0, 1.0);
    final idx = (frac * (widget.epochs.length - 1)).round().clamp(0, widget.epochs.length - 1);
    if (idx != _selectedIndex) {
      setState(() => _selectedIndex = idx);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(stringsProvider);
    final p = AppTheme.of(context);
    final epochs = widget.epochs;

    if (epochs.length < 2) {
      return Card(
        child: Container(
          height: 170,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Text(
            epochs.isEmpty ? strings.noEpochData : strings.recordingNeed2Epochs,
            textAlign: TextAlign.center,
            style: TextStyle(color: p.textMuted, fontSize: 13),
          ),
        ),
      );
    }

    final timeFormat = DateFormat('HH:mm');
    final inspected = _selectedIndex != null ? epochs[_selectedIndex!] : null;

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header: Title or Live Scrub Readout
            SizedBox(
              height: 28,
              child: inspected != null
                  ? _buildScrubHeader(inspected, timeFormat, strings, p)
                  : Row(
                      children: [
                        Expanded(
                          child: Text(
                            strings.sleepHypnogram,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: p.textPrimary,
                              letterSpacing: -0.2,
                            ),
                          ),
                        ),
                        InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => _showLegendSheet(context, strings, p),
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: Icon(Icons.help_outline_rounded, size: 18, color: p.textMuted),
                          ),
                        ),
                      ],
                    ),
            ),
            const SizedBox(height: 14),

            // Banded Hypnogram Canvas + Axis Labels
            SizedBox(
              height: 162,
              child: Row(
                children: [
                  // Left Stage Axis
                  SizedBox(
                    width: 40,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _AxisLabel(text: strings.stageWakeAxis, color: p.wake),
                        _AxisLabel(text: strings.stageRemAxis, color: p.rem),
                        _AxisLabel(text: strings.stageLightAxis, color: p.light),
                        _AxisLabel(text: strings.stageDeepAxis, color: p.deep),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),

                  // Interactive Banded Painter
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final w = constraints.maxWidth;
                        return GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTapDown: (d) => _updateScrub(d.localPosition, w),
                          onHorizontalDragStart: (d) => _updateScrub(d.localPosition, w),
                          onHorizontalDragUpdate: (d) => _updateScrub(d.localPosition, w),
                          onHorizontalDragEnd: (_) => setState(() => _selectedIndex = null),
                          onTapUp: (_) {
                            // Keep tapped inspection visible briefly; tapping outside or dragging clears
                          },
                          child: RepaintBoundary(
                            child: CustomPaint(
                              size: Size(w, 162),
                              painter: _BandedHypnogramPainter(
                                epochs: epochs,
                                palette: p,
                                selectedIndex: _selectedIndex,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 8),

            // Time X-Axis Ticks
            Padding(
              padding: const EdgeInsets.only(left: 48),
              child: _buildTimeTicks(epochs, timeFormat, p),
            ),

            const SizedBox(height: 12),

            // Single Minimal Legend & Scrub Hint
            Row(
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 12,
                    runSpacing: 4,
                    children: [
                      _LegendPill(color: p.deep, label: strings.stageDeepAxis, textColor: p.textSecondary),
                      _LegendPill(color: p.light, label: strings.stageLightAxis, textColor: p.textSecondary),
                      _LegendPill(color: p.rem, label: strings.stageRemAxis, textColor: p.textSecondary),
                      _LegendPill(color: p.wake, label: strings.stageWakeAxis, textColor: p.textSecondary),
                    ],
                  ),
                ),
                if (_selectedIndex != null)
                  GestureDetector(
                    onTap: () => setState(() => _selectedIndex = null),
                    child: Icon(Icons.close_rounded, size: 16, color: p.textMuted),
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              strings.hypnogramScrubHint,
              style: TextStyle(fontSize: 10.5, color: p.textMuted),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildScrubHeader(
    SleepEpoch ep,
    DateFormat timeFormat,
    AppStrings strings,
    AppPalette p,
  ) {
    final stageColor = _colorForStage(ep.stage, p);
    final stageLabel = _labelForStage(ep.stage, strings);
    final hasRmssd = ep.rmssd > 0;

    return Row(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: stageColor.withOpacity(p.isDark ? 0.18 : 0.12),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            stageLabel,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: stageColor,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          timeFormat.format(ep.timestamp),
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: p.textPrimary,
            fontFeatures: AppTheme.tabularFigures,
          ),
        ),
        const Spacer(),
        Icon(Icons.favorite_rounded, size: 13, color: p.heart),
        const SizedBox(width: 4),
        Text(
          '${ep.meanHr.round()} ${strings.bpm}',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: p.textPrimary,
            fontFeatures: AppTheme.tabularFigures,
          ),
        ),
        if (hasRmssd) ...[
          const SizedBox(width: 10),
          Text(
            'HRV ${ep.rmssd.round()}${strings.ms}',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: p.accent,
              fontFeatures: AppTheme.tabularFigures,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildTimeTicks(List<SleepEpoch> epochs, DateFormat fmt, AppPalette p) {
    final count = min(5, epochs.length);
    final indices = List<int>.generate(
      count,
      (i) => count == 1 ? 0 : ((epochs.length - 1) * i / (count - 1)).round(),
    );

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: indices
          .map(
            (idx) => Text(
              fmt.format(epochs[idx].timestamp),
              style: TextStyle(
                fontSize: 10.5,
                color: p.textMuted,
                fontFeatures: AppTheme.tabularFigures,
              ),
            ),
          )
          .toList(),
    );
  }

  void _showLegendSheet(BuildContext context, AppStrings strings, AppPalette p) {
    showModalBottomSheet(
      context: context,
      backgroundColor: p.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: p.hairline,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              strings.sleepHypnogram,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: p.textPrimary,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              strings.hypnogramAxisNote,
              style: TextStyle(fontSize: 12.5, color: p.textSecondary, height: 1.5),
            ),
            const SizedBox(height: 14),
            Wrap(
              spacing: 14,
              runSpacing: 8,
              children: [
                _LegendPill(color: p.wake, label: strings.hypnogramLegendWake, textColor: p.textPrimary),
                _LegendPill(color: p.rem, label: strings.hypnogramLegendRem, textColor: p.textPrimary),
                _LegendPill(color: p.light, label: strings.hypnogramLegendLight, textColor: p.textPrimary),
                _LegendPill(color: p.deep, label: strings.hypnogramLegendDeep, textColor: p.textPrimary),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static Color _colorForStage(SleepStage stage, AppPalette p) {
    switch (stage) {
      case SleepStage.wake:
        return p.wake;
      case SleepStage.rem:
        return p.rem;
      case SleepStage.light:
        return p.light;
      case SleepStage.deep:
        return p.deep;
    }
  }

  static String _labelForStage(SleepStage stage, AppStrings strings) {
    switch (stage) {
      case SleepStage.wake:
        return strings.wake;
      case SleepStage.rem:
        return strings.rem;
      case SleepStage.light:
        return strings.light;
      case SleepStage.deep:
        return strings.deep;
    }
  }
}

class _AxisLabel extends StatelessWidget {
  final String text;
  final Color color;

  const _AxisLabel({required this.text, required this.color});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 30,
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: color,
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _LegendPill extends StatelessWidget {
  final Color color;
  final String label;
  final Color textColor;

  const _LegendPill({
    required this.color,
    required this.label,
    required this.textColor,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: TextStyle(fontSize: 11, color: textColor, fontWeight: FontWeight.w500),
        ),
      ],
    );
  }
}

class _BandedHypnogramPainter extends CustomPainter {
  final List<SleepEpoch> epochs;
  final AppPalette palette;
  final int? selectedIndex;

  _BandedHypnogramPainter({
    required this.epochs,
    required this.palette,
    required this.selectedIndex,
  });

  int _rowForStage(SleepStage s) {
    switch (s) {
      case SleepStage.wake:
        return 0;
      case SleepStage.rem:
        return 1;
      case SleepStage.light:
        return 2;
      case SleepStage.deep:
        return 3;
    }
  }

  Color _colorForStage(SleepStage s) {
    switch (s) {
      case SleepStage.wake:
        return palette.wake;
      case SleepStage.rem:
        return palette.rem;
      case SleepStage.light:
        return palette.light;
      case SleepStage.deep:
        return palette.deep;
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final n = epochs.length;
    if (n == 0) return;

    const double barHeight = 20.0;
    const double topPad = 15.0;
    const double bottomPad = 15.0;
    final usableHeight = max(1.0, size.height - topPad - bottomPad);
    final rowSpacing = usableHeight / 3.0;

    double rowCenterY(int row) => topPad + row * rowSpacing;

    // 1. Subtle horizontal guide rails
    final railPaint = Paint()
      ..color = palette.hairline
      ..strokeWidth = 1.0;

    for (int row = 0; row < 4; row++) {
      final y = rowCenterY(row);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), railPaint);
    }

    // 2. Group contiguous epochs of the same stage into clean rounded segments
    final segments = <({int start, int end, SleepStage stage})>[];
    int segStart = 0;
    SleepStage segStage = epochs.first.stage;
    for (int i = 1; i < n; i++) {
      if (epochs[i].stage != segStage) {
        segments.add((start: segStart, end: i, stage: segStage));
        segStart = i;
        segStage = epochs[i].stage;
      }
    }
    segments.add((start: segStart, end: n, stage: segStage));

    final dx = size.width / n;

    // 3. Subtle vertical transition connectors between adjacent segments
    final connectorPaint = Paint()
      ..color = palette.textMuted.withOpacity(palette.isDark ? 0.28 : 0.22)
      ..strokeWidth = 1.25
      ..strokeCap = StrokeCap.round;

    for (int i = 0; i < segments.length - 1; i++) {
      final curr = segments[i];
      final next = segments[i + 1];
      final x = curr.end * dx;
      final y1 = rowCenterY(_rowForStage(curr.stage));
      final y2 = rowCenterY(_rowForStage(next.stage));
      canvas.drawLine(Offset(x, y1), Offset(x, y2), connectorPaint);
    }

    // 4. Rounded stage bars
    for (final seg in segments) {
      final left = seg.start * dx;
      final right = seg.end * dx;
      final width = max(2.0, right - left);
      final centerY = rowCenterY(_rowForStage(seg.stage));
      final color = _colorForStage(seg.stage);

      final rect = Rect.fromLTWH(
        left,
        centerY - barHeight / 2,
        width,
        barHeight,
      );
      final radius = Radius.circular(min(6.0, width / 2));
      final rrect = RRect.fromRectAndRadius(rect, radius);

      final paint = Paint()
        ..color = color
        ..style = PaintingStyle.fill;

      canvas.drawRRect(rrect, paint);
    }

    // 5. Scrub cursor hairline & highlight dot
    if (selectedIndex != null && selectedIndex! >= 0 && selectedIndex! < n) {
      final idx = selectedIndex!;
      final x = ((idx + 0.5) * dx).clamp(0.0, size.width);
      final cursorPaint = Paint()
        ..color = palette.textPrimary.withOpacity(0.55)
        ..strokeWidth = 1.2;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), cursorPaint);

      final cy = rowCenterY(_rowForStage(epochs[idx].stage));
      final dotBg = Paint()..color = palette.surface;
      final dotFg = Paint()..color = _colorForStage(epochs[idx].stage);
      canvas.drawCircle(Offset(x, cy), 5.5, dotBg);
      canvas.drawCircle(Offset(x, cy), 3.8, dotFg);
    }
  }

  @override
  bool shouldRepaint(covariant _BandedHypnogramPainter oldDelegate) {
    return oldDelegate.epochs != epochs ||
        oldDelegate.selectedIndex != selectedIndex ||
        oldDelegate.palette.brightness != palette.brightness;
  }
}
