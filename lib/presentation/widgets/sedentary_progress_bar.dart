import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/localization/app_strings.dart';
import '../../features/sedentary/sedentary_engine.dart';
import '../theme/app_theme.dart';

class SedentaryProgressBar extends ConsumerWidget {
  final SedentaryStatus status;
  final VoidCallback onReset;

  const SedentaryProgressBar({
    super.key,
    required this.status,
    required this.onReset,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = ref.watch(stringsProvider);
    final p = AppTheme.of(context);
    final isAlerting = !status.isPausedForSleep && status.progressToAlert >= 1.0;
    final accentColor = status.isPausedForSleep
        ? p.rem
        : (isAlerting
            ? p.recoveryLow
            : (status.progressToAlert > 0.75 ? p.recoveryModerate : p.accent));

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header row
            Row(
              children: [
                Text(
                  strings.sedentaryTracker,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                    letterSpacing: -0.2,
                  ),
                ),
                const SizedBox(width: 6),
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => _showLegendDialog(context, strings, p),
                  child: Padding(
                    padding: const EdgeInsets.all(2),
                    child: Icon(Icons.info_outline_rounded, size: 16, color: p.textMuted),
                  ),
                ),
                const Spacer(),
                _buildStateChip(strings, p),
              ],
            ),

            const SizedBox(height: 18),

            // Big tabular timer + reset button
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  status.formattedDuration,
                  style: TextStyle(
                    fontSize: 42,
                    fontWeight: FontWeight.w800,
                    color: accentColor,
                    height: 1.0,
                    letterSpacing: -1.2,
                    fontFeatures: AppTheme.tabularFigures,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '/ ${status.alertThresholdMinutes}:00',
                  style: TextStyle(
                    fontSize: 15,
                    color: p.textMuted,
                    fontWeight: FontWeight.w600,
                    fontFeatures: AppTheme.tabularFigures,
                  ),
                ),
                const Spacer(),
                IconButton(
                  tooltip: strings.resetManually,
                  visualDensity: VisualDensity.compact,
                  style: IconButton.styleFrom(
                    backgroundColor: p.surfaceAlt,
                    foregroundColor: p.textSecondary,
                  ),
                  onPressed: onReset,
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                ),
              ],
            ),

            const SizedBox(height: 14),

            // Slim pill progress bar
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: status.isPausedForSleep ? 0.0 : status.progressToAlert,
                minHeight: 7,
                backgroundColor: p.surfaceAlt,
                valueColor: AlwaysStoppedAnimation<Color>(accentColor),
              ),
            ),

            // Active walking streak bar (shown only when moving/resetting)
            if (status.activeWalkingSeconds > 0 && !status.isPausedForSleep) ...[
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.directions_walk_rounded,
                        size: 14,
                        color: status.isWalkingGraceActive ? p.recoveryModerate : p.recoveryGood,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        status.isWalkingGraceActive
                            ? '${strings.walkingGraceActive} ${status.walkingPauseGraceCounter}s'
                            : strings.walkingStreak,
                        style: TextStyle(
                          fontSize: 12,
                          color: status.isWalkingGraceActive ? p.recoveryModerate : p.textSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  Text(
                    strings.isZh
                        ? '${status.activeWalkingSeconds} / 60 秒'
                        : '${status.activeWalkingSeconds} / 60s',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: status.isWalkingGraceActive ? p.recoveryModerate : p.recoveryGood,
                      fontFeatures: AppTheme.tabularFigures,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: status.walkingResetProgress,
                  minHeight: 5,
                  backgroundColor: p.surfaceAlt,
                  valueColor: AlwaysStoppedAnimation<Color>(
                    status.isWalkingGraceActive ? p.recoveryModerate : p.recoveryGood,
                  ),
                ),
              ),
            ],

            const SizedBox(height: 12),

            // Single concise status description
            Text(
              status.pauseReason == SedentaryPauseReason.sleepTracking
                  ? strings.sedentaryPausedSleepDesc
                  : (status.pauseReason == SedentaryPauseReason.nocturnalQuietHours
                      ? strings.sedentaryPausedNightDesc
                      : (isAlerting
                          ? '${strings.sedentaryAlert} (${status.sedentaryMinutes} ${strings.min})'
                          : strings.walkingResetTip)),
              style: TextStyle(
                fontSize: 12,
                height: 1.4,
                color: status.isPausedForSleep
                    ? p.rem
                    : (isAlerting ? p.recoveryLow : p.textMuted),
                fontWeight: isAlerting ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showLegendDialog(BuildContext context, AppStrings strings, AppPalette p) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          strings.sedentaryTracker,
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: p.textPrimary),
        ),
        content: Text(
          strings.vmuSedentaryLegend,
          style: TextStyle(fontSize: 13, color: p.textSecondary, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(strings.gotIt, style: TextStyle(color: p.accent)),
          ),
        ],
      ),
    );
  }

  Widget _buildStateChip(AppStrings strings, AppPalette p) {
    if (status.isPausedForSleep) {
      final label = status.pauseReason == SedentaryPauseReason.sleepTracking
          ? strings.sedentaryPausedSleepChip
          : strings.sedentaryPausedNightChip;
      return _pill(
        color: p.rem,
        isDark: p.isDark,
        icon: Icons.bedtime_rounded,
        label: label,
      );
    }

    if (!status.isDeviceConnected) {
      return _pill(
        color: p.textMuted,
        isDark: p.isDark,
        label: strings.sedentaryDisconnected,
      );
    }

    String label;
    Color color;
    switch (status.state) {
      case PostureState.sedentary:
        label = strings.sedentaryStationary;
        color = p.textSecondary;
        break;
      case PostureState.typingDesk:
        label = strings.sedentaryTyping;
        color = p.recoveryModerate;
        break;
      case PostureState.activeArmMove:
        label = strings.sedentaryMovingArm;
        color = p.accent;
        break;
      case PostureState.activeWalking:
        label = strings.sedentaryWalking;
        color = p.recoveryGood;
        break;
    }

    return _pill(color: color, isDark: p.isDark, label: label);
  }

  Widget _pill({
    required Color color,
    required bool isDark,
    required String label,
    IconData? icon,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withOpacity(isDark ? 0.14 : 0.10),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null)
            Icon(icon, size: 12, color: color)
          else
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
          const SizedBox(width: 5),
          Text(
            label,
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: color),
          ),
        ],
      ),
    );
  }
}
