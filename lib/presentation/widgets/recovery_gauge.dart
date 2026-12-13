import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization/app_strings.dart';
import '../theme/app_theme.dart';

class RecoveryGauge extends ConsumerWidget {
  final int score;
  final double size;
  final String? subtitle;
  final bool isNap;

  const RecoveryGauge({
    super.key,
    required this.score,
    this.size = 140,
    this.subtitle,
    this.isNap = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = ref.watch(stringsProvider);
    final p = AppTheme.of(context);
    final scoreColor = isNap ? p.rem : p.recoveryColor(score);

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          CustomPaint(
            size: Size(size, size),
            painter: _MinimalGaugePainter(
              progress: (score / 100.0).clamp(0.0, 1.0),
              activeColor: scoreColor,
              trackColor: p.surfaceAlt,
              isDark: p.isDark,
            ),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '$score',
                style: TextStyle(
                  fontSize: size * 0.29,
                  fontWeight: FontWeight.w800,
                  color: p.textPrimary,
                  letterSpacing: -1.5,
                  height: 1.0,
                  fontFeatures: AppTheme.tabularFigures,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                isNap ? strings.napBadgeLabel : strings.recoveryBadgeLabel,
                style: TextStyle(
                  fontSize: max(9.5, size * 0.078),
                  fontWeight: FontWeight.w600,
                  color: scoreColor,
                  letterSpacing: strings.isZh ? 0.6 : 1.3,
                ),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 4),
                Text(
                  subtitle!,
                  style: TextStyle(
                    fontSize: 11,
                    color: p.textMuted,
                    fontWeight: FontWeight.w500,
                    fontFeatures: AppTheme.tabularFigures,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _MinimalGaugePainter extends CustomPainter {
  final double progress;
  final Color activeColor;
  final Color trackColor;
  final bool isDark;

  _MinimalGaugePainter({
    required this.progress,
    required this.activeColor,
    required this.trackColor,
    required this.isDark,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final strokeWidth = (size.width * 0.068).clamp(7.5, 11.0);
    final radius = (size.width - strokeWidth * 2 - 4) / 2;
    const startAngle = 0.78 * pi;
    const totalSweep = 1.44 * pi;
    final rect = Rect.fromCircle(center: center, radius: radius);

    // Track arc
    final trackPaint = Paint()
      ..color = trackColor
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    canvas.drawArc(rect, startAngle, totalSweep, false, trackPaint);

    // Active sweep arc with soft gradient
    final sweepAngle = totalSweep * progress;
    if (sweepAngle > 0.01) {
      final gradient = SweepGradient(
        startAngle: startAngle,
        endAngle: startAngle + totalSweep,
        colors: [
          activeColor.withOpacity(isDark ? 0.55 : 0.65),
          activeColor,
        ],
      );

      final activePaint = Paint()
        ..shader = gradient.createShader(rect)
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;

      canvas.drawArc(rect, startAngle, sweepAngle, false, activePaint);
    }
  }

  @override
  bool shouldRepaint(covariant _MinimalGaugePainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.activeColor != activeColor ||
        oldDelegate.trackColor != trackColor;
  }
}
