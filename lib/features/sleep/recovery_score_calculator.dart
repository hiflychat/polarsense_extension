import 'dart:math';

class RecoveryBreakdown {
  final int totalScore;
  final double durationScore;
  final double stageRatioScore;
  final double deepBalanceScore;
  final double remBalanceScore;
  final double efficiencyScore;
  final double hrvScore;
  final double hrvFactor;
  final double autonomicHrScore;
  final double? rhrDeltaBpm;
  final bool hasHrvData;
  final bool isNap;
  final String statusDescription;

  RecoveryBreakdown({
    required this.totalScore,
    required this.durationScore,
    required this.stageRatioScore,
    this.deepBalanceScore = 0.0,
    this.remBalanceScore = 0.0,
    this.efficiencyScore = 100.0,
    required this.hrvScore,
    required this.hrvFactor,
    this.autonomicHrScore = 80.0,
    this.rhrDeltaBpm,
    this.hasHrvData = true,
    this.isNap = false,
    required this.statusDescription,
  });
}

class RecoveryScoreCalculator {
  /// Computes 0 - 100 Nightly Recovery Score (or Nap Restorative Score when [isNap] is true).
  ///
  /// Overnight PPI/HRV Mode:
  /// - 25% Sleep Duration (target 7-9h)
  /// - 30% Sleep Architecture & Efficiency (Deep balance + REM balance + Efficiency)
  /// - 30% HRV / ANS Index (lnRMSSD / RMSSD vs 14-day baseline)
  /// - 15% Resting HR Trend (tonight RHR vs 14-day RHR baseline)
  ///
  /// Overnight 1Hz HR-Only Offline Mode (no PPI):
  /// - 35% Sleep Duration
  /// - 35% Sleep Architecture & Efficiency (Deep + REM balance + Efficiency)
  /// - 30% Autonomic HR Recovery (ΔRHR vs 14-day baseline + nocturnal HR dip)
  ///
  /// Nap Mode (< 3h / 180 min):
  /// - Scores restorative quality against a 20-90 min nap curve without penalizing
  ///   for not reaching 7 hours.
  static RecoveryBreakdown calculate({
    required int durationMinutes,
    required int deepMinutes,
    required int remMinutes,
    required double nightRmssd,
    required double baseline14DayRmssd,
    bool hasHrvData = true,
    double sleepEfficiencyPct = 92.0,
    double? restingHr,
    double? baselineRestingHr,
    double? nocturnalHrDip,
    bool isNap = false,
  }) {
    final includeHrv = hasHrvData && nightRmssd > 0;

    // 1. Duration Score (0 - 100)
    final durationHours = durationMinutes / 60.0;
    double durationScore;
    if (isNap) {
      // Ideal power/full nap: 20 - 95 minutes
      if (durationMinutes >= 20 && durationMinutes <= 95) {
        durationScore = 100.0;
      } else if (durationMinutes < 20) {
        durationScore = ((durationMinutes / 20.0) * 100.0).clamp(0.0, 100.0);
      } else {
        durationScore = max(75.0, 100.0 - ((durationMinutes - 95) / 60.0) * 15.0);
      }
    } else {
      if (durationHours >= 7.0 && durationHours <= 9.0) {
        durationScore = 100.0;
      } else if (durationHours < 7.0) {
        durationScore = max(0.0, (durationHours / 7.0) * 100.0);
      } else {
        durationScore = max(80.0, 100.0 - (durationHours - 9.0) * 10.0);
      }
    }

    // 2. Balanced Sleep Architecture & Efficiency Score (0 - 100)
    // Scores Deep (target 15-25% of TST) and REM (target 18-25% of TST) independently
    // so 0% Deep cannot be masked by excess REM.
    final deepRatio = durationMinutes > 0 ? deepMinutes / durationMinutes : 0.0;
    final remRatio = durationMinutes > 0 ? remMinutes / durationMinutes : 0.0;

    double deepBalanceScore;
    if (deepRatio >= 0.15 && deepRatio <= 0.28) {
      deepBalanceScore = 100.0;
    } else if (deepRatio < 0.15) {
      deepBalanceScore = ((deepRatio / 0.15) * 100.0).clamp(0.0, 100.0);
    } else {
      deepBalanceScore = max(88.0, 100.0 - (deepRatio - 0.28) * 40.0);
    }

    double remBalanceScore;
    if (remRatio >= 0.18 && remRatio <= 0.28) {
      remBalanceScore = 100.0;
    } else if (remRatio < 0.18) {
      remBalanceScore = ((remRatio / 0.18) * 100.0).clamp(0.0, 100.0);
    } else {
      remBalanceScore = max(88.0, 100.0 - (remRatio - 0.28) * 40.0);
    }

    final efficiencyScore = sleepEfficiencyPct >= 88.0
        ? 100.0
        : ((sleepEfficiencyPct / 88.0) * 100.0).clamp(0.0, 100.0);

    final stageRatioScore = isNap
        ? (0.55 * efficiencyScore + 0.45 * min(100.0, ((deepRatio + remRatio) / 0.25) * 100.0))
        : (0.42 * deepBalanceScore + 0.33 * remBalanceScore + 0.25 * efficiencyScore);

    // 3. Autonomic RHR Trend & Nocturnal Dip Score (0 - 100)
    double? rhrDeltaBpm;
    double rhrTrendScore = 88.0;
    if (restingHr != null &&
        restingHr > 30 &&
        baselineRestingHr != null &&
        baselineRestingHr > 30) {
      rhrDeltaBpm = restingHr - baselineRestingHr;
      // Lower or matching personal baseline RHR = strong recovery (95-100);
      // Elevated RHR (+2 to +8 bpm) indicates physiological stress/load.
      if (rhrDeltaBpm <= 0.5) {
        rhrTrendScore = (95.0 + (-rhrDeltaBpm).clamp(0.0, 2.5) * 2.0).clamp(90.0, 100.0);
      } else {
        rhrTrendScore = (95.0 - (rhrDeltaBpm - 0.5) * 8.5).clamp(25.0, 95.0);
      }
    }

    double dipScore = 88.0;
    if (nocturnalHrDip != null) {
      // Healthy overnight HR dip between median and p10 is typically >= 4.0 bpm
      if (nocturnalHrDip >= 4.0) {
        dipScore = 100.0;
      } else {
        dipScore = (55.0 + (nocturnalHrDip / 4.0) * 45.0).clamp(55.0, 100.0);
      }
    }

    final autonomicHrScore = (rhrDeltaBpm != null && nocturnalHrDip != null)
        ? (0.65 * rhrTrendScore + 0.35 * dipScore)
        : (rhrDeltaBpm != null ? rhrTrendScore : dipScore);

    // 4. HRV / ANS Score (0 - 100)
    double hrvFactor = 0.0;
    double hrvScore = 0.0;
    double totalComposite;

    if (includeHrv) {
      final effectiveBaseline = baseline14DayRmssd > 0 ? baseline14DayRmssd : 42.0;
      hrvFactor = nightRmssd / effectiveBaseline;
      // Factor 1.0 (baseline) -> 80, Factor >= 1.25 -> 100, Factor 0.50 -> 40
      hrvScore = (hrvFactor * 80.0).clamp(0.0, 100.0);

      if (isNap) {
        totalComposite = (0.40 * durationScore) +
            (0.30 * stageRatioScore) +
            (0.30 * hrvScore);
      } else if (rhrDeltaBpm != null) {
        totalComposite = (0.25 * durationScore) +
            (0.30 * stageRatioScore) +
            (0.30 * hrvScore) +
            (0.15 * autonomicHrScore);
      } else {
        totalComposite = (0.30 * durationScore) +
            (0.30 * stageRatioScore) +
            (0.40 * hrvScore);
      }
    } else {
      // HR-only offline mode: Duration + Architecture/Efficiency + Autonomic HR (ΔRHR + Dip)
      if (isNap) {
        totalComposite = (0.50 * durationScore) + (0.50 * stageRatioScore);
      } else if (rhrDeltaBpm != null || nocturnalHrDip != null) {
        totalComposite = (0.35 * durationScore) +
            (0.35 * stageRatioScore) +
            (0.30 * autonomicHrScore);
      } else {
        totalComposite = (0.50 * durationScore) + (0.50 * stageRatioScore);
      }
    }

    final finalScore = totalComposite.round().clamp(0, 100);

    String status;
    if (isNap) {
      status = finalScore >= 75 ? 'Restorative Nap' : 'Light Nap';
    } else if (finalScore >= 85) {
      status = 'Optimal Recovery';
    } else if (finalScore >= 70) {
      status = 'Good Recovery';
    } else if (finalScore >= 50) {
      status = 'Moderate Recovery';
    } else {
      status = 'Suboptimal / High Fatigue';
    }

    return RecoveryBreakdown(
      totalScore: finalScore,
      durationScore: durationScore,
      stageRatioScore: stageRatioScore,
      deepBalanceScore: deepBalanceScore,
      remBalanceScore: remBalanceScore,
      efficiencyScore: efficiencyScore,
      hrvScore: hrvScore,
      hrvFactor: hrvFactor,
      autonomicHrScore: autonomicHrScore,
      rhrDeltaBpm: rhrDeltaBpm,
      hasHrvData: includeHrv,
      isNap: isNap,
      statusDescription: status,
    );
  }
}
