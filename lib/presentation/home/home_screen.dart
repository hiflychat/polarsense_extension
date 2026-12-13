import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/ble/polar_ble_manager.dart';
import '../../core/database/models/sleep_record.dart';
import '../../core/localization/app_strings.dart';
import '../../features/sedentary/sedentary_notifier.dart';
import '../../features/sleep/sleep_engine.dart';
import '../../features/sleep/sleep_session_controller.dart';
import '../../main.dart';
import '../theme/app_theme.dart';
import '../widgets/offline_sync_helper.dart';
import '../widgets/pulse_indicator.dart';
import '../widgets/recovery_gauge.dart';
import '../widgets/sedentary_progress_bar.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = ref.watch(stringsProvider);
    final p = AppTheme.of(context);
    final bleManager = ref.watch(polarBleManagerProvider);
    final sleepState = ref.watch(sleepHistoryProvider);
    final liveSleep = ref.watch(liveSleepStatusProvider).valueOrNull;

    final connectionState =
        ref.watch(bleConnectionStateProvider).valueOrNull ?? bleManager.connectionState;
    final isBleConnected = connectionState == BleConnectionState.connected ||
        connectionState == BleConnectionState.streaming;

    final latestSession = sleepState.sessions.isNotEmpty ? sleepState.sessions.first : null;

    return Scaffold(
      appBar: AppBar(
        title: Padding(
          padding: const EdgeInsets.only(left: 4),
          child: Text(strings.appTitle),
        ),
        actions: [
          StreamBuilder<int>(
            stream: bleManager.hrStream,
            initialData: bleManager.currentHr,
            builder: (context, snapshot) {
              return Padding(
                padding: const EdgeInsets.only(right: 16),
                child: Center(
                  child: PulseIndicator(
                    hr: snapshot.data ?? bleManager.currentHr,
                    isConnected: isBleConnected,
                  ),
                ),
              );
            },
          ),
        ],
      ),
      body: RefreshIndicator(
        color: p.accent,
        onRefresh: () => ref.read(sleepHistoryProvider.notifier).loadSessions(),
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 1. Sedentary Live Rhythm Hero Card (isolated Consumer prevents screen-wide rebuilds)
              Consumer(
                builder: (context, ref, _) {
                  final status = ref.watch(sedentaryStatusProvider);
                  return SedentaryProgressBar(
                    status: status,
                    onReset: () => ref.read(sedentaryStatusProvider.notifier).resetTimer(),
                  );
                },
              ),

              const SizedBox(height: 16),

              // 2. Latest Sleep & Recovery Summary Card (tappable -> jumps to Sleep tab)
              if (latestSession != null)
                _buildLatestRecoveryCard(context, ref, latestSession, strings, p)
              else
                _buildEmptyRecoveryCard(strings, p),

              const SizedBox(height: 16),

              // 3. Active Sleep Banner or Compact Sleep Sync/Track Controls
              if (liveSleep != null && liveSleep.isTracking)
                _buildActiveSleepBanner(context, ref, liveSleep, strings, p)
              else
                _buildSleepActionCard(context, ref, isBleConnected, strings, p),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLatestRecoveryCard(
    BuildContext context,
    WidgetRef ref,
    SleepSession session,
    AppStrings strings,
    AppPalette p,
  ) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          ref.read(sleepHistoryProvider.notifier).selectSession(session);
          ref.read(navigationTabProvider.notifier).state = 1;
        },
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    strings.lastNightRecovery,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                      letterSpacing: -0.2,
                    ),
                  ),
                  if (session.isNap) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: p.rem.withOpacity(p.isDark ? 0.16 : 0.12),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        strings.napModeChip,
                        style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: p.rem),
                      ),
                    ),
                  ],
                  const Spacer(),
                  Icon(Icons.chevron_right_rounded, size: 20, color: p.textMuted),
                ],
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  RecoveryGauge(
                    score: session.recoveryScore,
                    size: 118,
                    isNap: session.isNap,
                    subtitle: session.formattedActualSleep(isZh: strings.isZh),
                  ),
                  const SizedBox(width: 20),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildCompactStat(
                          strings.restingHrLowest,
                          '${session.restingHr.round()} ${strings.bpm}',
                          p.heart,
                          p,
                        ),
                        const SizedBox(height: 12),
                        _buildCompactStat(
                          strings.deep,
                          '${session.deepMinutes}${strings.min} (${session.deepOfSleepPercentage.round()}%)',
                          p.deep,
                          p,
                        ),
                        const SizedBox(height: 12),
                        _buildCompactStat(
                          session.hasHrvData ? strings.hrvTitle : strings.rem,
                          session.hasHrvData
                              ? '${session.avgRmssd.round()} ${strings.ms}'
                              : '${session.remMinutes}${strings.min} (${session.remOfSleepPercentage.round()}%)',
                          session.hasHrvData ? p.accent : p.rem,
                          p,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              // Subtle 4-color mini architecture bar
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: SizedBox(
                  height: 5,
                  child: Row(
                    children: [
                      if (session.deepMinutes > 0)
                        Expanded(
                          flex: session.deepMinutes,
                          child: Container(color: p.deep),
                        ),
                      if (session.lightMinutes > 0)
                        Expanded(
                          flex: session.lightMinutes,
                          child: Container(color: p.light),
                        ),
                      if (session.remMinutes > 0)
                        Expanded(
                          flex: session.remMinutes,
                          child: Container(color: p.rem),
                        ),
                      if (session.wakeMinutes > 0)
                        Expanded(
                          flex: session.wakeMinutes,
                          child: Container(color: p.wake),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCompactStat(String label, String value, Color dotColor, AppPalette p) {
    return Row(
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            label,
            style: TextStyle(fontSize: 12, color: p.textSecondary),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: p.textPrimary,
            fontFeatures: AppTheme.tabularFigures,
          ),
        ),
      ],
    );
  }

  Widget _buildActiveSleepBanner(
    BuildContext context,
    WidgetRef ref,
    LiveSleepStatus liveSleep,
    AppStrings strings,
    AppPalette p,
  ) {
    final minutes = liveSleep.elapsed.inMinutes;
    final seconds = liveSleep.elapsed.inSeconds % 60;
    final stageName = _getLocalizedSleepStage(liveSleep.currentStage, strings);

    return Card(
      color: p.rem.withOpacity(p.isDark ? 0.14 : 0.08),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: p.rem.withOpacity(0.45), width: 1.2),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: p.rem.withOpacity(0.18),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(Icons.bedtime_rounded, color: p.rem, size: 22),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    strings.sleepTrackingActive,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${minutes}${strings.min} ${seconds}${strings.sec} · $stageName',
                    style: TextStyle(
                      fontSize: 12,
                      color: p.textSecondary,
                      fontFeatures: AppTheme.tabularFigures,
                    ),
                  ),
                ],
              ),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: p.heart,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              ),
              onPressed: () => ref.read(sleepHistoryProvider.notifier).stopTracking(),
              child: Text(strings.wakeUpAndSave, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSleepActionCard(
    BuildContext context,
    WidgetRef ref,
    bool isBleConnected,
    AppStrings strings,
    AppPalette p,
  ) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(
                  strings.trackOvernightSleep,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                    letterSpacing: -0.2,
                  ),
                ),
                const Spacer(),
                InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => _showOfflineGuideDialog(context, strings, p),
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Icon(Icons.help_outline_rounded, color: p.textMuted, size: 18),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: p.accent,
                      foregroundColor: p.onAccent,
                      disabledBackgroundColor: p.surfaceAlt,
                      disabledForegroundColor: p.textMuted,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    onPressed: isBleConnected
                        ? () => runOfflineSyncWithModal(
                              context: context,
                              ref: ref,
                              strings: strings,
                            )
                        : null,
                    icon: const Icon(Icons.download_for_offline_outlined, size: 18),
                    label: Text(
                      isBleConnected ? strings.syncOfflineSleep : strings.connectBleFirst,
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: p.rem,
                    side: BorderSide(color: isBleConnected ? p.rem.withOpacity(0.6) : p.hairline),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: isBleConnected
                      ? () => ref.read(sleepHistoryProvider.notifier).startTracking()
                      : null,
                  icon: const Icon(Icons.play_arrow_rounded, size: 18),
                  label: Text(
                    strings.liveTrackingMode,
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyRecoveryCard(AppStrings strings, AppPalette p) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 30),
        child: Center(
          child: Column(
            children: [
              Icon(Icons.bedtime_outlined, size: 36, color: p.textMuted),
              const SizedBox(height: 12),
              Text(
                strings.noSleepRecorded,
                style: TextStyle(color: p.textPrimary, fontWeight: FontWeight.w600, fontSize: 14),
              ),
              const SizedBox(height: 6),
              Text(
                strings.noSleepRecordedDesc,
                textAlign: TextAlign.center,
                style: TextStyle(color: p.textMuted, fontSize: 12, height: 1.45),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showOfflineGuideDialog(BuildContext context, AppStrings strings, AppPalette p) {
    showDialog(
      context: context,
      builder: (ctx) {
        final dp = AppTheme.of(ctx);
        return AlertDialog(
          title: Text(
            strings.offlineGuideDialogTitle,
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: dp.textPrimary),
          ),
          content: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(strings.offlineGuideStep1, style: TextStyle(fontSize: 13, height: 1.45, color: dp.textSecondary)),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: dp.recoveryGood.withOpacity(dp.isDark ? 0.14 : 0.10),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    strings.offlineGuideStep2,
                    style: TextStyle(fontSize: 13, height: 1.45, color: dp.recoveryGood, fontWeight: FontWeight.w600),
                  ),
                ),
                const SizedBox(height: 10),
                Text(strings.offlineGuideStep3, style: TextStyle(fontSize: 13, height: 1.45, color: dp.textSecondary)),
                const SizedBox(height: 10),
                Text(strings.offlineGuideStep4, style: TextStyle(fontSize: 13, height: 1.45, color: dp.accent)),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(strings.gotIt, style: TextStyle(color: dp.accent)),
            ),
          ],
        );
      },
    );
  }

  String _getLocalizedSleepStage(SleepStage stage, AppStrings strings) {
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
