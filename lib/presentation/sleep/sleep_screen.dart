import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../core/database/models/sleep_record.dart';
import '../../core/localization/app_strings.dart';
import '../../features/health_sync/health_export_service.dart';
import '../../features/sleep/recovery_score_calculator.dart';
import '../../features/sleep/sleep_diagnostics.dart';
import '../../features/sleep/sleep_session_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/hypnogram_chart.dart';
import '../widgets/metric_card.dart';
import '../widgets/offline_sync_helper.dart';
import '../widgets/recovery_gauge.dart';

class SleepScreen extends ConsumerStatefulWidget {
  const SleepScreen({super.key});

  @override
  ConsumerState<SleepScreen> createState() => _SleepScreenState();
}

class _SleepScreenState extends ConsumerState<SleepScreen> {
  final HealthExportService _healthExportService = HealthExportService();
  bool _isSyncing = false;
  bool _isOfflineSyncing = false;

  @override
  Widget build(BuildContext context) {
    final strings = ref.watch(stringsProvider);
    final p = AppTheme.of(context);
    final sleepState = ref.watch(sleepHistoryProvider);
    final selectedSession = sleepState.selectedSession;
    final epochs = sleepState.selectedEpochs;

    return Scaffold(
      appBar: AppBar(
        title: Padding(
          padding: const EdgeInsets.only(left: 4),
          child: Text(strings.sleepRecoveryTitle),
        ),
        actions: [
          IconButton(
            tooltip: strings.syncOfflineSleep,
            icon: _isOfflineSyncing
                ? SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2, color: p.accent),
                  )
                : Icon(Icons.download_for_offline_outlined, color: p.accent),
            onPressed: _isOfflineSyncing ? null : () => _handleOfflineSync(strings),
          ),
          if (selectedSession != null) ...[
            IconButton(
              tooltip: strings.exportTooltip,
              icon: _isSyncing
                  ? SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2, color: p.accent),
                    )
                  : Icon(
                      selectedSession.syncedToHealth
                          ? Icons.cloud_done_rounded
                          : Icons.ios_share_rounded,
                      color: selectedSession.syncedToHealth ? p.recoveryGood : p.textSecondary,
                      size: 21,
                    ),
              onPressed: _isSyncing ? null : () => _handleSync(selectedSession, strings, p),
            ),
            IconButton(
              tooltip: strings.deleteSessionTitle,
              icon: Icon(Icons.delete_outline_rounded, color: p.textMuted, size: 21),
              onPressed: () => _confirmDeleteSession(selectedSession, strings, p),
            ),
          ],
          const SizedBox(width: 4),
        ],
      ),
      body: sleepState.isLoading
          ? Center(child: CircularProgressIndicator(color: p.accent))
          : (sleepState.sessions.isEmpty
              ? _buildEmptyState(strings, p)
              : RefreshIndicator(
                  color: p.accent,
                  onRefresh: () => ref.read(sleepHistoryProvider.notifier).loadSessions(),
                  child: SingleChildScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 32),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // 1. Minimal Date Capsule Strip
                        _buildSessionPicker(sleepState.sessions, selectedSession, strings, p),

                        const SizedBox(height: 16),

                        if (selectedSession != null) ...[
                          Builder(
                            builder: (context) {
                              final diag = SleepDiagnosticsAnalyzer.analyze(selectedSession, epochs);
                              final hasBaselineHr = sleepState.baselineHrSampleCount > 0;
                              final breakdown = RecoveryScoreCalculator.calculate(
                                durationMinutes: selectedSession.effectiveSleepMinutes,
                                deepMinutes: selectedSession.deepMinutes,
                                remMinutes: selectedSession.remMinutes,
                                nightRmssd: selectedSession.avgRmssd,
                                baseline14DayRmssd: sleepState.baseline14DayRmssd,
                                hasHrvData: selectedSession.hasHrvData,
                                sleepEfficiencyPct: selectedSession.sleepEfficiency,
                                restingHr: selectedSession.restingHr,
                                baselineRestingHr: hasBaselineHr ? sleepState.baselineRestingHr : null,
                                nocturnalHrDip: diag.nocturnalHrDrop,
                                isNap: selectedSession.isNap,
                              );

                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  // 2. Hero Recovery Summary + Compact Data Source Chip
                                  _buildRecoveryHero(
                                    context,
                                    selectedSession,
                                    breakdown,
                                    strings,
                                    p,
                                  ),

                                  const SizedBox(height: 16),

                                  // 3. Interactive Banded Hypnogram
                                  HypnogramChart(epochs: epochs),

                                  const SizedBox(height: 16),

                                  // 4. Clean Stage Architecture Card
                                  _buildStageProportionCard(selectedSession, strings, p),

                                  const SizedBox(height: 16),

                                  // 5. Core Vitals 2x2 Grid
                                  _buildMetricsGrid(
                                    selectedSession,
                                    diag,
                                    breakdown,
                                    strings,
                                    p,
                                  ),

                                  const SizedBox(height: 16),

                                  // 6. Overnight Physiological Insights
                                  _buildDiagnosticInsightsCard(
                                    selectedSession,
                                    diag,
                                    strings,
                                    p,
                                  ),

                                  const SizedBox(height: 14),

                                  // 7. Collapsible Terminology & Algorithm Legend (图注)
                                  _buildCollapsibleGlossary(strings, p),
                                ],
                              );
                            },
                          ),
                        ],
                      ],
                    ),
                  ),
                )),
    );
  }

  Widget _buildEmptyState(AppStrings strings, AppPalette p) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: p.surfaceAlt,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Icon(Icons.bedtime_outlined, size: 32, color: p.textMuted),
            ),
            const SizedBox(height: 18),
            Text(
              strings.noSleepEmpty,
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: p.textPrimary),
            ),
            const SizedBox(height: 8),
            Text(
              strings.noSleepEmptyDesc,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: p.textMuted, height: 1.5),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: p.accent,
                foregroundColor: p.onAccent,
                padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 13),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              onPressed: _isOfflineSyncing ? null : () => _handleOfflineSync(strings),
              icon: _isOfflineSyncing
                  ? SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2, color: p.onAccent),
                    )
                  : const Icon(Icons.download_for_offline_outlined, size: 19),
              label: Text(
                strings.syncOfflineSleep,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(height: 12),
            TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: p.textSecondary),
              onPressed: () async {
                final session =
                    await ref.read(sleepHistoryProvider.notifier).generateMockOfflineSleep();
                if (mounted && session != null) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(strings.offlineSyncSuccess),
                      backgroundColor: p.recoveryGood,
                    ),
                  );
                }
              },
              icon: const Icon(Icons.science_outlined, size: 17),
              label: Text(strings.generateMockOffline, style: const TextStyle(fontSize: 12.5)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSessionPicker(
    List<SleepSession> sessions,
    SleepSession? selected,
    AppStrings strings,
    AppPalette p,
  ) {
    final dayFormat = DateFormat('EEE, MMM d');

    return SizedBox(
      height: 38,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: sessions.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final s = sessions[index];
          final isSelected = selected?.id == s.id;
          final labelText = strings.isZh
              ? _formatChineseDate(s.startTime)
              : dayFormat.format(s.startTime);
          final dotColor = s.isNap ? p.rem : p.recoveryColor(s.recoveryScore);

          return InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: () => ref.read(sleepHistoryProvider.notifier).selectSession(s),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
              decoration: BoxDecoration(
                color: isSelected
                    ? p.accent.withOpacity(p.isDark ? 0.18 : 0.13)
                    : p.surface,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: isSelected ? p.accent.withOpacity(0.6) : p.hairline,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 7),
                  Text(
                    labelText,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                      color: isSelected ? p.accent : p.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  String _formatChineseDate(DateTime dt) {
    const weekdays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
    final wd = weekdays[(dt.weekday - 1).clamp(0, 6)];
    return '${dt.month}月${dt.day}日 $wd';
  }

  Widget _buildRecoveryHero(
    BuildContext context,
    SleepSession session,
    RecoveryBreakdown breakdown,
    AppStrings strings,
    AppPalette p,
  ) {
    final hasHrv = breakdown.hasHrvData;
    final isNap = session.isNap;
    final statusColor = isNap ? p.rem : p.recoveryColor(session.recoveryScore);

    final int durW;
    final int archW;
    final int thirdW;
    final String thirdLabel;
    final double thirdScore;
    if (isNap) {
      durW = hasHrv ? 40 : 50;
      archW = hasHrv ? 30 : 50;
      thirdW = hasHrv ? 30 : 0;
      thirdLabel = strings.hrvFactorWeighted(thirdW);
      thirdScore = breakdown.hrvScore;
    } else if (hasHrv) {
      durW = breakdown.rhrDeltaBpm != null ? 25 : 30;
      archW = 30;
      thirdW = breakdown.rhrDeltaBpm != null ? 30 : 40;
      thirdLabel = strings.hrvFactorWeighted(thirdW);
      thirdScore = breakdown.hrvScore;
    } else {
      durW = 35;
      archW = 35;
      thirdW = 30;
      thirdLabel = strings.autonomicHrFactorWeighted(thirdW);
      thirdScore = breakdown.autonomicHrScore;
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                RecoveryGauge(
                  score: session.recoveryScore,
                  size: 132,
                  isNap: isNap,
                  subtitle: session.formattedActualSleep(isZh: strings.isZh),
                ),
                const SizedBox(width: 20),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              strings.recoveryStatusLabel(
                                session.recoveryScore,
                                isNap: isNap,
                              ),
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: statusColor,
                                letterSpacing: -0.3,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      _buildFactorBar(
                        strings.durationFactorWeighted(durW),
                        breakdown.durationScore,
                        p.accent,
                        p,
                      ),
                      const SizedBox(height: 9),
                      _buildFactorBar(
                        strings.stageRatioFactorWeighted(archW),
                        breakdown.stageRatioScore,
                        p.deep,
                        p,
                      ),
                      if (thirdW > 0) ...[
                        const SizedBox(height: 9),
                        _buildFactorBar(
                          thirdLabel,
                          thirdScore,
                          hasHrv ? p.recoveryGood : p.rem,
                          p,
                        ),
                      ],
                      if (!isNap && hasHrv && breakdown.rhrDeltaBpm != null) ...[
                        const SizedBox(height: 9),
                        _buildFactorBar(
                          strings.autonomicHrFactorWeighted(15),
                          breakdown.autonomicHrScore,
                          p.heart,
                          p,
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),

            const SizedBox(height: 16),

            // Single sleek clickable Data Source pill (replaces bulky amber banner)
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => _showDataSourceSheet(context, session, strings, p),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: p.surfaceAlt,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(
                      session.isHrOnlyOffline
                          ? Icons.auto_awesome_rounded
                          : Icons.verified_outlined,
                      size: 14,
                      color: session.isHrOnlyOffline ? p.recoveryModerate : p.accent,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        strings.dataSourceLabel(session.dataSource),
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: p.textSecondary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Icon(Icons.info_outline_rounded, size: 15, color: p.textMuted),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFactorBar(String label, double score, Color color, AppPalette p) {
    final clamped = (score / 100.0).clamp(0.0, 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(fontSize: 11, color: p.textSecondary, fontWeight: FontWeight.w500),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              '${score.round()}',
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: p.textPrimary,
                fontFeatures: AppTheme.tabularFigures,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: LinearProgressIndicator(
            value: clamped,
            minHeight: 4.5,
            backgroundColor: p.surfaceAlt,
            valueColor: AlwaysStoppedAnimation<Color>(color),
          ),
        ),
      ],
    );
  }

  void _showDataSourceSheet(
    BuildContext context,
    SleepSession session,
    AppStrings strings,
    AppPalette p,
  ) {
    showModalBottomSheet(
      context: context,
      backgroundColor: p.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        final sp = AppTheme.of(ctx);
        return Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 30),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: sp.hairline,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                strings.dataSourceLabel(session.dataSource),
                style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: sp.textPrimary),
              ),
              const SizedBox(height: 10),
              Text(
                session.isHrOnlyOffline
                    ? strings.hrOnlyModeNotice
                    : strings.glossaryItems.first.desc,
                style: TextStyle(fontSize: 13, color: sp.textSecondary, height: 1.55),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildStageProportionCard(SleepSession session, AppStrings strings, AppPalette p) {
    final segments = <(int mins, Color color)>[
      if (session.deepMinutes > 0) (session.deepMinutes, p.deep),
      if (session.lightMinutes > 0) (session.lightMinutes, p.light),
      if (session.remMinutes > 0) (session.remMinutes, p.rem),
      if (session.wakeMinutes > 0) (session.wakeMinutes, p.wake),
    ];

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              strings.stageDistribution,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: p.textPrimary,
                letterSpacing: -0.2,
              ),
            ),
            const SizedBox(height: 14),
            // Clean segmented bar with tiny gaps
            SizedBox(
              height: 11,
              child: Row(
                children: [
                  for (int i = 0; i < segments.length; i++) ...[
                    Expanded(
                      flex: segments[i].$1,
                      child: Container(
                        decoration: BoxDecoration(
                          color: segments[i].$2,
                          borderRadius: BorderRadius.circular(5),
                        ),
                      ),
                    ),
                    if (i < segments.length - 1) const SizedBox(width: 3),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                _buildStageStat(
                  strings.deep,
                  '${session.deepMinutes}${strings.min}',
                  '${session.deepOfSleepPercentage.round()}%',
                  p.deep,
                  p,
                ),
                _buildStageStat(
                  strings.light,
                  '${session.lightMinutes}${strings.min}',
                  '${session.lightOfSleepPercentage.round()}%',
                  p.light,
                  p,
                ),
                _buildStageStat(
                  strings.rem,
                  '${session.remMinutes}${strings.min}',
                  '${session.remOfSleepPercentage.round()}%',
                  p.rem,
                  p,
                ),
                _buildStageStat(
                  strings.wake,
                  '${session.wakeMinutes}${strings.min}',
                  '${session.wakePercentage.round()}%',
                  p.wake,
                  p,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStageStat(
    String stage,
    String duration,
    String percent,
    Color color,
    AppPalette p,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 5),
            Text(stage, style: TextStyle(fontSize: 11.5, color: p.textSecondary)),
          ],
        ),
        const SizedBox(height: 5),
        Text(
          duration,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: p.textPrimary,
            fontFeatures: AppTheme.tabularFigures,
          ),
        ),
        Text(
          percent,
          style: TextStyle(
            fontSize: 11,
            color: p.textMuted,
            fontFeatures: AppTheme.tabularFigures,
          ),
        ),
      ],
    );
  }

  Widget _buildMetricsGrid(
    SleepSession session,
    SleepDiagnosticReport diag,
    RecoveryBreakdown breakdown,
    AppStrings strings,
    AppPalette p,
  ) {
    final asleepHours = (session.effectiveSleepMinutes / 60.0).toStringAsFixed(1);
    final hasHrv = session.hasHrvData;

    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: MetricCard(
                icon: Icons.bedtime_rounded,
                iconColor: p.accent,
                title: strings.totalSleep,
                value: asleepHours,
                unit: strings.hrs,
                subtitle: strings.timeInBedEfficiencySub(
                  session.durationMinutes,
                  session.sleepEfficiency,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: MetricCard(
                icon: Icons.favorite_rounded,
                iconColor: p.heart,
                title: strings.restingHrLowest,
                value: '${session.restingHr.round()}',
                unit: strings.bpm,
                subtitle: breakdown.rhrDeltaBpm != null
                    ? strings.rhrDeltaLabel(breakdown.rhrDeltaBpm!)
                    : strings.restingHrDesc,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: hasHrv
                  ? MetricCard(
                      icon: Icons.insights_rounded,
                      iconColor: p.recoveryGood,
                      title: strings.hrvTitle,
                      value: '${session.avgRmssd.round()}',
                      unit: strings.ms,
                      subtitle: strings.hrvDesc,
                    )
                  : MetricCard(
                      icon: Icons.trending_down_rounded,
                      iconColor: p.deep,
                      title: strings.nocturnalDipTitle,
                      value: diag.nocturnalHrDrop.toStringAsFixed(1),
                      unit: strings.bpm,
                      subtitle: strings.nocturnalDipDesc,
                    ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: MetricCard(
                icon: Icons.timelapse_rounded,
                iconColor: p.rem,
                title: strings.sleepBoundaryTitle,
                value: strings.sleepBoundaryValue(diag.sleepOnsetLatencyMin),
                unit: '',
                subtitle: strings.sleepBoundarySub(diag.wasoMin, diag.awakeningCount),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildDiagnosticInsightsCard(
    SleepSession session,
    SleepDiagnosticReport diag,
    AppStrings strings,
    AppPalette p,
  ) {
    final bpmUnit = strings.bpm;
    final minUnit = strings.min;
    final timeFmt = DateFormat('HH:mm');

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              strings.diagnosticInsightsTitle,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: p.textPrimary,
                letterSpacing: -0.2,
              ),
            ),
            const SizedBox(height: 14),
            _buildInfoRow(
              strings.diagHrRangeLabel,
              '${diag.p10Hr.round()} / ${diag.medianHr.round()} / ${diag.maxHr.round()} $bpmUnit',
              p,
            ),
            const SizedBox(height: 8),
            _buildInfoRow(
              strings.diagHalfNightLabel,
              '${diag.firstHalfMeanHr.toStringAsFixed(1)} vs ${diag.secondHalfMeanHr.toStringAsFixed(1)} $bpmUnit',
              p,
            ),
            if (diag.hrNadirTime != null) ...[
              const SizedBox(height: 8),
              _buildInfoRow(
                strings.diagNadirTimeLabel,
                timeFmt.format(diag.hrNadirTime!),
                p,
              ),
            ],
            const SizedBox(height: 8),
            _buildInfoRow(
              strings.diagLongestDeepLabel,
              '${diag.longestDeepBoutMinutes} $minUnit',
              p,
            ),
            if (diag.hasMotionTelemetry) ...[
              const SizedBox(height: 8),
              _buildInfoRow(
                strings.diagMotionLabel,
                '${diag.subtleMotionSharePct.round()}% / ${diag.highMotionSharePct.round()}%',
                p,
              ),
            ],
            if (diag.insights.isNotEmpty) ...[
              const Divider(height: 24),
              ...diag.insights.map(
                (code) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Container(
                          width: 5,
                          height: 5,
                          decoration: BoxDecoration(
                            color: p.accent,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          strings.insightText(code),
                          style: TextStyle(
                            fontSize: 12.5,
                            color: p.textSecondary,
                            height: 1.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildInfoRow(String label, String value, AppPalette p) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            label,
            style: TextStyle(fontSize: 12, color: p.textMuted),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(width: 8),
        Text(
          value,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
            color: p.textPrimary,
            fontFeatures: AppTheme.tabularFigures,
          ),
        ),
      ],
    );
  }

  Widget _buildCollapsibleGlossary(AppStrings strings, AppPalette p) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
          childrenPadding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
          leading: Icon(Icons.menu_book_outlined, color: p.accent, size: 19),
          title: Text(
            strings.metricGlossaryTitle,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: p.textPrimary,
            ),
          ),
          iconColor: p.textMuted,
          collapsedIconColor: p.textMuted,
          children: strings.glossaryItems
              .map(
                (item) => Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.term,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: p.accent,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        item.desc,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: p.textSecondary,
                          height: 1.45,
                        ),
                      ),
                    ],
                  ),
                ),
              )
              .toList(),
        ),
      ),
    );
  }

  Future<void> _confirmDeleteSession(
    SleepSession session,
    AppStrings strings,
    AppPalette p,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final dp = AppTheme.of(ctx);
        return AlertDialog(
          title: Text(strings.deleteSessionTitle, style: TextStyle(color: dp.textPrimary)),
          content: Text(
            strings.deleteSessionConfirm,
            style: TextStyle(fontSize: 13, color: dp.textSecondary, height: 1.45),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(strings.cancel, style: TextStyle(color: dp.textMuted)),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(strings.deleteLabel, style: TextStyle(color: dp.recoveryLow)),
            ),
          ],
        );
      },
    );

    if (confirmed == true) {
      await ref.read(sleepHistoryProvider.notifier).deleteSession(session.id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(strings.sessionDeleted)),
        );
      }
    }
  }

  Future<void> _handleSync(SleepSession session, AppStrings strings, AppPalette p) async {
    setState(() => _isSyncing = true);
    final ok = await _healthExportService.exportSleepSession(session);
    setState(() => _isSyncing = false);

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(ok ? strings.syncSuccess : strings.syncFail),
          backgroundColor: ok ? p.recoveryGood : p.recoveryLow,
        ),
      );
      ref.read(sleepHistoryProvider.notifier).loadSessions();
    }
  }

  Future<void> _handleOfflineSync(AppStrings strings) async {
    setState(() => _isOfflineSyncing = true);
    try {
      await runOfflineSyncWithModal(
        context: context,
        ref: ref,
        strings: strings,
      );
    } finally {
      if (mounted) {
        setState(() => _isOfflineSyncing = false);
      }
    }
  }
}
