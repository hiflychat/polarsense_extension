import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization/app_strings.dart';
import '../theme/app_theme.dart';

class PulseIndicator extends ConsumerStatefulWidget {
  final int? hr;
  final bool isConnected;

  const PulseIndicator({
    super.key,
    required this.hr,
    required this.isConnected,
  });

  @override
  ConsumerState<PulseIndicator> createState() => _PulseIndicatorState();
}

class _PulseIndicatorState extends ConsumerState<PulseIndicator>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _scaleAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );

    _scaleAnimation = Tween<double>(begin: 0.9, end: 1.15).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );

    if (widget.isConnected) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void didUpdateWidget(covariant PulseIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isConnected != oldWidget.isConnected) {
      if (widget.isConnected) {
        if (!_controller.isAnimating) {
          _controller.repeat(reverse: true);
        }
      } else {
        _controller.stop();
      }
    }

    if (widget.hr != null && widget.hr! > 0 && widget.hr != oldWidget.hr) {
      final msPerBeat = (60000 / widget.hr!).clamp(400, 1500).round();
      final newDuration = Duration(milliseconds: msPerBeat ~/ 2);
      if (_controller.duration != newDuration) {
        _controller.duration = newDuration;
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(stringsProvider);
    final p = AppTheme.of(context);

    if (!widget.isConnected) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: p.surfaceAlt,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: p.textMuted, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
            Text(
              strings.disconnected,
              style: TextStyle(fontSize: 11.5, color: p.textMuted, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
      decoration: BoxDecoration(
        color: p.accent.withOpacity(p.isDark ? 0.14 : 0.10),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          RepaintBoundary(
            child: ScaleTransition(
              scale: _scaleAnimation,
              child: Icon(
                Icons.favorite_rounded,
                color: p.heart,
                size: 13.5,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Text(
            widget.hr != null && widget.hr! > 0
                ? '${widget.hr} ${strings.bpm}'
                : strings.connected,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: p.textPrimary,
              fontFeatures: AppTheme.tabularFigures,
            ),
          ),
        ],
      ),
    );
  }
}
