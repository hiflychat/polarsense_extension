import '../../core/database/models/sleep_record.dart';

enum SleepInsightCode {
  healthyRestorative,
  napDetectedNote,
  lowDeepPossibleStrictFilter,
  elevatedFirstHalfHr,
  narrowNocturnalDip,
  fragmentedWakeOrMotion,
  hrOnlyCalibrationNote,
}

class SleepDiagnosticReport {
  final double p10Hr;
  final double medianHr;
  final double maxHr;
  final double firstHalfMeanHr;
  final double secondHalfMeanHr;
  final DateTime? hrNadirTime;
  final bool hasMotionTelemetry;
  final double meanMovementG;
  final double subtleMotionSharePct;
  final double highMotionSharePct;
  final int longestDeepBoutMinutes;
  final int awakeningCount;
  final int sleepOnsetLatencyMin;
  final int wasoMin;
  final List<SleepInsightCode> insights;

  const SleepDiagnosticReport({
    required this.p10Hr,
    required this.medianHr,
    required this.maxHr,
    required this.firstHalfMeanHr,
    required this.secondHalfMeanHr,
    this.hrNadirTime,
    required this.hasMotionTelemetry,
    required this.meanMovementG,
    required this.subtleMotionSharePct,
    required this.highMotionSharePct,
    required this.longestDeepBoutMinutes,
    this.awakeningCount = 0,
    this.sleepOnsetLatencyMin = 0,
    this.wasoMin = 0,
    required this.insights,
  });

  double get nocturnalHrDrop => (medianHr - p10Hr).clamp(0.0, 60.0);
  double get firstToSecondHalfDelta => firstHalfMeanHr - secondHalfMeanHr;
}

class SleepDiagnosticsAnalyzer {
  /// Computes per-night physiological & algorithmic diagnostics directly from a
  /// [SleepSession] and its 30-second [SleepEpoch] timeline.
  static SleepDiagnosticReport analyze(
    SleepSession session,
    List<SleepEpoch> epochs,
  ) {
    if (epochs.isEmpty) {
      return SleepDiagnosticReport(
        p10Hr: session.restingHr,
        medianHr: session.restingHr,
        maxHr: session.restingHr,
        firstHalfMeanHr: session.restingHr,
        secondHalfMeanHr: session.restingHr,
        hasMotionTelemetry: false,
        meanMovementG: 0.0,
        subtleMotionSharePct: 0.0,
        highMotionSharePct: 0.0,
        longestDeepBoutMinutes: session.deepMinutes,
        awakeningCount: 0,
        sleepOnsetLatencyMin: session.sleepOnsetLatencyMin,
        wasoMin: session.wasoMin,
        insights: [
          if (session.isNap) SleepInsightCode.napDetectedNote,
          if (session.isHrOnlyOffline) SleepInsightCode.hrOnlyCalibrationNote,
        ],
      );
    }

    final hrs = epochs.map((e) => e.meanHr).where((h) => h > 25 && h < 230).toList();
    final sortedHrs = List<double>.from(hrs)..sort();
    final p10Hr = sortedHrs.isNotEmpty
        ? sortedHrs[(sortedHrs.length * 0.10).floor().clamp(0, sortedHrs.length - 1)]
        : session.restingHr;
    final medianHr = sortedHrs.isNotEmpty
        ? sortedHrs[sortedHrs.length ~/ 2]
        : session.restingHr;
    final maxHr = sortedHrs.isNotEmpty ? sortedHrs.last : session.restingHr;

    // Find the smoothed HR nadir time (lowest 10-epoch / 5-min rolling mean HR)
    DateTime? hrNadirTime;
    if (epochs.isNotEmpty) {
      double bestWindowHr = double.infinity;
      final win = epochs.length >= 10 ? 10 : epochs.length;
      double runningSum = 0.0;
      for (int i = 0; i < epochs.length; i++) {
        runningSum += epochs[i].meanHr;
        if (i >= win) runningSum -= epochs[i - win].meanHr;
        if (i >= win - 1) {
          final avg = runningSum / win;
          if (avg < bestWindowHr) {
            bestWindowHr = avg;
            hrNadirTime = epochs[i - (win ~/ 2)].timestamp;
          }
        }
      }
    }

    final mid = epochs.length ~/ 2;
    final firstHalf = epochs.take(mid > 0 ? mid : 1).map((e) => e.meanHr).toList();
    final secondHalf = epochs.skip(mid > 0 ? mid : 0).map((e) => e.meanHr).toList();
    final firstHalfMeanHr = firstHalf.isNotEmpty
        ? firstHalf.reduce((a, b) => a + b) / firstHalf.length
        : medianHr;
    final secondHalfMeanHr = secondHalf.isNotEmpty
        ? secondHalf.reduce((a, b) => a + b) / secondHalf.length
        : medianHr;

    // Only live ACC+PPI streams carry true accelerometer telemetry; offline HR-only
    // files synthesize a surrogate movementIndex from HR spikes and must not be reported as ACC.
    final hasMotionTelemetry =
        session.dataSource == SleepSession.sourceLiveAccPpi &&
        epochs.any((e) => e.movementIndex > 0.0);
    final meanMovementG = hasMotionTelemetry
        ? epochs.map((e) => e.movementIndex).reduce((a, b) => a + b) / epochs.length
        : 0.0;
    final subtleMotionCount = hasMotionTelemetry
        ? epochs.where((e) => e.movementIndex >= 0.01 && e.movementIndex < 0.025).length
        : 0;
    final highMotionCount = hasMotionTelemetry
        ? epochs.where((e) => e.movementIndex >= 0.025).length
        : 0;

    final subtleMotionSharePct = (subtleMotionCount / epochs.length) * 100.0;
    final highMotionSharePct = (highMotionCount / epochs.length) * 100.0;

    int maxDeepEpochs = 0;
    int currentDeepEpochs = 0;
    int awakeningCount = 0;
    bool prevWasSleep = false;

    for (final ep in epochs) {
      if (ep.stage == SleepStage.deep) {
        currentDeepEpochs++;
        if (currentDeepEpochs > maxDeepEpochs) {
          maxDeepEpochs = currentDeepEpochs;
        }
      } else {
        currentDeepEpochs = 0;
      }

      if (ep.stage == SleepStage.wake) {
        if (prevWasSleep) awakeningCount++;
        prevWasSleep = false;
      } else {
        prevWasSleep = true;
      }
    }
    final longestDeepBoutMinutes = (maxDeepEpochs * 0.5).round();

    final insights = <SleepInsightCode>[];
    final deepPct = session.deepOfSleepPercentage;

    if (session.isNap) {
      insights.add(SleepInsightCode.napDetectedNote);
    }

    if (!session.isNap &&
        deepPct >= 14.0 &&
        session.remOfSleepPercentage >= 16.0 &&
        session.sleepEfficiency >= 85.0) {
      insights.add(SleepInsightCode.healthyRestorative);
    }

    if (!session.isNap &&
        deepPct < 10.0 &&
        (subtleMotionSharePct >= 20.0 || session.algorithmVersion < SleepSession.currentAlgorithmVersion)) {
      insights.add(SleepInsightCode.lowDeepPossibleStrictFilter);
    }

    if (!session.isNap && firstHalfMeanHr - secondHalfMeanHr > 1.5) {
      insights.add(SleepInsightCode.elevatedFirstHalfHr);
    }

    if (!session.isNap && medianHr - p10Hr < 3.0) {
      insights.add(SleepInsightCode.narrowNocturnalDip);
    }

    if (!session.isNap && (session.sleepEfficiency < 82.0 || highMotionSharePct > 25.0)) {
      insights.add(SleepInsightCode.fragmentedWakeOrMotion);
    }

    if (session.isHrOnlyOffline && !insights.contains(SleepInsightCode.hrOnlyCalibrationNote)) {
      insights.add(SleepInsightCode.hrOnlyCalibrationNote);
    }

    return SleepDiagnosticReport(
      p10Hr: p10Hr,
      medianHr: medianHr,
      maxHr: maxHr,
      firstHalfMeanHr: firstHalfMeanHr,
      secondHalfMeanHr: secondHalfMeanHr,
      hrNadirTime: hrNadirTime,
      hasMotionTelemetry: hasMotionTelemetry,
      meanMovementG: meanMovementG,
      subtleMotionSharePct: subtleMotionSharePct,
      highMotionSharePct: highMotionSharePct,
      longestDeepBoutMinutes: longestDeepBoutMinutes,
      awakeningCount: awakeningCount,
      sleepOnsetLatencyMin: session.sleepOnsetLatencyMin,
      wasoMin: session.wasoMin,
      insights: insights,
    );
  }
}
