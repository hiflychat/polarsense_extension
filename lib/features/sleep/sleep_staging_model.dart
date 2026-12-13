import 'dart:math';
import '../../core/database/models/sleep_record.dart';

/// Raw feature bundle for a single 30-second epoch passed into the v2 HMM stager.
class EpochStagingInput {
  final DateTime timestamp;
  final double meanHr;
  final double hrStd;
  final double hrRange;
  final double rmssd;
  final double movementIndex;
  final double peakMovement;

  const EpochStagingInput({
    required this.timestamp,
    required this.meanHr,
    this.hrStd = 0.0,
    this.hrRange = 0.0,
    this.rmssd = 0.0,
    this.movementIndex = 0.005,
    this.peakMovement = 0.0,
  });
}

/// Output of full-session HMM/Viterbi staging + sleep boundary detection.
class StagedSessionResult {
  final List<SleepEpoch> epochs;
  final double restingHr;
  final double sleepMedianHr;
  final double nocturnalHrDip;
  final int sleepOnsetIndex;
  final int finalWakeIndex;
  final int sleepOnsetLatencyMin;
  final int wasoMin;

  const StagedSessionResult({
    required this.epochs,
    required this.restingHr,
    required this.sleepMedianHr,
    required this.nocturnalHrDip,
    required this.sleepOnsetIndex,
    required this.finalWakeIndex,
    required this.sleepOnsetLatencyMin,
    required this.wasoMin,
  });
}

class SleepStagingModel {
  /// Single-epoch preview classifier used during live tracking (ACC + PPI)
  /// before the full-night HMM/Viterbi pass runs at session stop.
  static SleepStage classifyEpoch({
    required double epochMovementIndex,
    required double epochMeanHr,
    required double epochRmssd,
    required double baselineRestingHr,
    required double baselineRmssd,
  }) {
    // 1. Wake condition: high body/arm movement or elevated heart rate
    if (epochMovementIndex > 0.08 || epochMeanHr > (baselineRestingHr + 15.0)) {
      return SleepStage.wake;
    }

    // 2. Deep Sleep (Slow Wave Sleep)
    if (epochMovementIndex < 0.025 &&
        epochMeanHr <= (baselineRestingHr + 5.0) &&
        epochRmssd >= (1.10 * baselineRmssd)) {
      return SleepStage.deep;
    }

    if (epochMovementIndex < 0.02 &&
        epochMeanHr <= (baselineRestingHr + 2.0) &&
        epochRmssd >= (0.95 * baselineRmssd)) {
      return SleepStage.deep;
    }

    // 3. REM Sleep
    if (epochMovementIndex < 0.035 &&
        epochMeanHr > baselineRestingHr &&
        epochRmssd < (1.10 * baselineRmssd) &&
        epochRmssd >= (0.7 * baselineRmssd)) {
      return SleepStage.rem;
    }

    // 4. Light Sleep
    return SleepStage.light;
  }

  /// Single-epoch 1Hz HR-only classifier (retained for direct unit checks & previews).
  static SleepStage classifyHrOnlyEpoch({
    required double epochMeanHr,
    required double epochHrStd,
    required double epochHrRange,
    required double baselineRestingHr,
    required double medianHrStd,
  }) {
    if (epochHrRange > 12.0 || epochMeanHr > (baselineRestingHr + 15.0)) {
      return SleepStage.wake;
    }

    final steadyStdThreshold = medianHrStd > 0
        ? (medianHrStd * 1.15).clamp(1.2, 2.6)
        : 1.5;
    final remStdThreshold = medianHrStd > 0
        ? (medianHrStd * 1.10).clamp(1.2, 3.0)
        : 1.5;

    if (epochMeanHr <= (baselineRestingHr + 3.8) &&
        epochHrRange <= 8.0 &&
        epochHrStd <= steadyStdThreshold) {
      return SleepStage.deep;
    }

    if (epochMeanHr > (baselineRestingHr + 2.0) &&
        epochMeanHr <= (baselineRestingHr + 15.0) &&
        (epochHrStd >= remStdThreshold || epochHrRange >= 6.0)) {
      return SleepStage.rem;
    }

    return SleepStage.light;
  }

  /// Temporal continuity smoothing across the hypnogram (Sliding 3-epoch window).
  static List<SleepEpoch> smoothEpochs(List<SleepEpoch> epochs) {
    if (epochs.length < 3) return epochs;

    final smoothed = List<SleepEpoch>.from(epochs);

    for (int i = 1; i < epochs.length - 1; i++) {
      final prev = epochs[i - 1].stage;
      final curr = epochs[i].stage;
      final next = epochs[i + 1].stage;

      if (prev == next && curr != prev) {
        final isTrueWake = curr == SleepStage.wake &&
            (epochs[i].movementIndex >= 0.06 || epochs[i].meanHr >= 80);

        if (!isTrueWake) {
          smoothed[i] = epochs[i].copyWith(stage: prev);
        }
      }
    }

    return smoothed;
  }

  /// v2.0 Full-Session Physiological HMM + Viterbi Sleep Stager.
  ///
  /// Key advances over single-epoch hard thresholds:
  /// 1. 75-minute circadian-detrended local HR baseline (prevents downward overnight HR
  ///    drift from wiping out early-night Slow-Wave / Deep sleep).
  /// 2. Multi-scale volatility: separates regular slow-wave RSA breathing from phasic REM drift.
  /// 3. Self-calibrated per-night ACC resting floor (p10 VMU) in live mode.
  /// 4. Smooth continuous emission log-likelihoods + gentle circadian/ultradian priors.
  /// 5. Viterbi decoding with physiological transition matrix (eliminates sawtooth flicker
  ///    and impossible Wake->Deep / Deep<->REM jumps while preserving genuine arousals).
  /// 6. Sleep boundary detection (SOL, WASO, and sleep-core physiological baselines).
  static StagedSessionResult stageSessionV2({
    required String sessionId,
    required List<EpochStagingInput> inputs,
    required String dataSource,
    double? priorBaselineRestingHr,
    int priorHrSampleCount = 0,
    double? priorBaseline14DayRmssd,
    int priorRmssdSampleCount = 0,
  }) {
    final n = inputs.length;
    if (n == 0) {
      return StagedSessionResult(
        epochs: const [],
        restingHr: priorBaselineRestingHr ?? 60.0,
        sleepMedianHr: priorBaselineRestingHr ?? 60.0,
        nocturnalHrDip: 0.0,
        sleepOnsetIndex: 0,
        finalWakeIndex: 0,
        sleepOnsetLatencyMin: 0,
        wasoMin: 0,
      );
    }

    final hasAcc = dataSource == SleepSession.sourceLiveAccPpi;
    final isHrOnly = dataSource == SleepSession.sourceOfflineHrOnly;
    final validRmssdList = inputs
        .where((e) => e.rmssd > 0)
        .map((e) => e.rmssd)
        .toList();
    final hasPpi = !isHrOnly && validRmssdList.length >= max(2, (n * 0.20).round());
    final hasWithinEpochHrStats = inputs.any((e) => e.hrStd > 0.001 || e.hrRange > 0.001);

    // 1. ACC resting floor calibration (per-night p10 absorbs strap/mattress/breathing floor)
    final allMoves = inputs.map((e) => e.movementIndex).toList();
    final accFloor = hasAcc ? _percentile(allMoves, 0.10).clamp(0.002, 0.024) : 0.005;
    final excessMoves = List<double>.generate(
      n,
      (i) => hasAcc ? max(0.0, inputs[i].movementIndex - accFloor) : 0.0,
    );

    // 2. Preliminary sleep-core mask (excludes obvious pre-sleep / post-wake chatter)
    final allHrs = inputs.map((e) => e.meanHr).where((h) => h > 25 && h < 230).toList();
    final rawP20Hr = allHrs.isNotEmpty ? _percentile(allHrs, 0.20) : 60.0;

    final isCore = List<bool>.generate(n, (i) {
      final hr = inputs[i].meanHr;
      if (hr <= 25 || hr >= 230) return false;
      final hrOk = hr <= rawP20Hr + 14.0;
      final moveOk = hasAcc
          ? (excessMoves[i] < 0.055 && inputs[i].movementIndex < 0.08)
          : (inputs[i].hrRange <= 13.0);
      return hrOk && moveOk;
    });

    final coreHrs = <double>[];
    final coreStds = <double>[];
    final coreRmssds = <double>[];
    for (int i = 0; i < n; i++) {
      if (isCore[i]) {
        coreHrs.add(inputs[i].meanHr);
        if (inputs[i].hrStd > 0) coreStds.add(inputs[i].hrStd);
        if (inputs[i].rmssd > 0) coreRmssds.add(inputs[i].rmssd);
      }
    }

    final effectiveCoreHrs = coreHrs.length >= max(4, (n * 0.25).round()) ? coreHrs : allHrs;
    final sleepP10Hr = effectiveCoreHrs.isNotEmpty ? _percentile(effectiveCoreHrs, 0.10) : 60.0;
    final sleepMedianHr = effectiveCoreHrs.isNotEmpty ? _percentile(effectiveCoreHrs, 0.50) : sleepP10Hr;
    final sleepP25Hr = effectiveCoreHrs.isNotEmpty ? _percentile(effectiveCoreHrs, 0.25) : sleepP10Hr;
    final sleepP75Hr = effectiveCoreHrs.isNotEmpty ? _percentile(effectiveCoreHrs, 0.75) : sleepMedianHr + 3.0;
    final hrScale = max(2.8, (sleepP75Hr - sleepP25Hr) * 0.7413);

    // 3. 75-minute circadian local rolling median baseline (computed every 4 epochs & interpolated)
    final localBaselineHr = _computeRollingBaselineHr(inputs, isCore, sleepMedianHr);

    // 4. Multi-epoch 2.5-minute HR drift (inter-epoch standard deviation)
    final localHrDrift = _computeLocalHrDrift(inputs, isCore);
    final coreDrifts = <double>[];
    for (int i = 0; i < n; i++) {
      if (isCore[i]) coreDrifts.add(localHrDrift[i]);
    }
    final medianDrift = coreDrifts.isNotEmpty
        ? _percentile(coreDrifts, 0.50).clamp(0.35, 3.0)
        : 0.9;
    final medianHrStd = coreStds.isNotEmpty
        ? _percentile(coreStds, 0.50).clamp(0.5, 3.0)
        : 1.4;

    // 5. RMSSD reference (anchored to tonight's sleep-core mean so bimodal/drifted nights stage cleanly)
    double rmssdRef = priorBaseline14DayRmssd ?? 42.0;
    final rmssdPool = coreRmssds.isNotEmpty ? coreRmssds : validRmssdList;
    if (hasPpi && rmssdPool.isNotEmpty) {
      final sessionMeanRmssd = rmssdPool.reduce((a, b) => a + b) / rmssdPool.length;
      if (priorRmssdSampleCount >= 3 && n < 120 && priorBaseline14DayRmssd != null) {
        rmssdRef = (0.5 * priorBaseline14DayRmssd + 0.5 * sessionMeanRmssd).clamp(18.0, 110.0);
      } else if (priorRmssdSampleCount >= 3 && priorBaseline14DayRmssd != null) {
        rmssdRef = (0.20 * priorBaseline14DayRmssd + 0.80 * sessionMeanRmssd).clamp(18.0, 110.0);
      } else {
        rmssdRef = sessionMeanRmssd.clamp(18.0, 110.0);
      }
    }

    // 6. Circadian/ultradian priors apply only to overnight-length recordings (>= 3 hours / 360 epochs)
    final applyCircadianPrior = n >= 360;

    // 7. Compute 4-state emission log-likelihoods: 0=Wake, 1=REM, 2=Light, 3=Deep
    final emissions = List<List<double>>.generate(n, (i) {
      final inp = inputs[i];
      final hr = inp.meanHr;
      final hrAboveP10 = hr - sleepP10Hr;
      final zGlobal = (hr - sleepMedianHr) / hrScale;
      final detrendedHr = hr - localBaselineHr[i];
      final detrendedZ = detrendedHr / hrScale;

      final relDrift = localHrDrift[i] / max(medianDrift, 0.65);
      final relHrStd = hasWithinEpochHrStats ? (inp.hrStd / max(medianHrStd, 0.8)) : relDrift;
      final excessMove = excessMoves[i];

      // --- WAKE emission ---
      double wakeE = -2.6;
      final hrWakeTerm = ((hrAboveP10 - 13.5) / 3.0).clamp(-1.5, 5.2);
      final surgeTerm = inp.hrRange > 11.5 ? ((inp.hrRange - 11.5) * 0.55).clamp(0.0, 3.8) : 0.0;
      double accWakeTerm = 0.0;
      if (hasAcc) {
        if (inp.movementIndex > 0.08 || excessMove > 0.055) {
          accWakeTerm = 3.6 + ((max(excessMove - 0.055, inp.movementIndex - 0.08)) * 35.0).clamp(0.0, 3.0);
        } else if (inp.peakMovement > 0.18) {
          accWakeTerm = 2.4;
        } else if (excessMove > 0.035) {
          accWakeTerm = 0.6;
        } else {
          accWakeTerm = -0.8;
        }
      }
      wakeE = max(
        -3.2,
        -1.2 + hrWakeTerm + surgeTerm + accWakeTerm + (detrendedHr > 10.0 ? 1.2 : 0.0),
      );
      if (hrAboveP10 > 15.0 || inp.hrRange > 12.5 || (hasAcc && inp.movementIndex > 0.085)) {
        wakeE = max(wakeE, 3.6);
      }

      // --- DEEP (SWS) emission ---
      // Combines global sleep-core HR position AND 75-min detrended local trough
      final deepHrScore = (-1.15 * zGlobal - 0.95 * detrendedZ).clamp(-2.8, 2.5);
      double deepMoveScore = 0.0;
      if (hasAcc) {
        if (excessMove < 0.015 && inp.movementIndex < 0.028) {
          deepMoveScore = 0.95;
        } else if (excessMove < 0.030) {
          deepMoveScore = 0.15;
        } else {
          deepMoveScore = -2.6 * ((excessMove - 0.030) / 0.025).clamp(0.0, 1.8);
        }
      }

      double deepAutonomicScore = 0.0;
      if (hasPpi && inp.rmssd > 0) {
        final rmssdRatio = inp.rmssd / rmssdRef;
        deepAutonomicScore = ((rmssdRatio - 1.0) * 3.4).clamp(-2.4, 2.6);
        if (relDrift <= 1.0) deepAutonomicScore += 0.35;
      } else {
        // 1Hz HR-only (or legacy migrated epochs without hrStd):
        // Deep SWS has low inter-epoch wander (localHrDrift) and bounded within-epoch range (<= 8 bpm allows RSA).
        final steadyRange = !hasWithinEpochHrStats || inp.hrRange <= 8.0;
        if (steadyRange && localHrDrift[i] <= 1.25) {
          deepAutonomicScore += 1.05;
        } else if (inp.hrRange > 9.0 || localHrDrift[i] > 2.2) {
          deepAutonomicScore -= 1.8;
        }
        if (hasWithinEpochHrStats) {
          // Only penalize within-epoch volatility when HR is NOT at the nocturnal trough
          // (so natural slow-wave RSA waves near the HR nadir are preserved as Deep).
          if (relHrStd > 1.35 && hrAboveP10 > 4.5) {
            deepAutonomicScore -= 1.1;
          } else if (relHrStd <= 1.05) {
            deepAutonomicScore += 0.45;
          }
        }
      }

      // Guardrail: genuinely high HR that isn't a local trough should not become Deep
      final highHrDeepPenalty = (hrAboveP10 > 8.0 && detrendedHr > -0.5) ? -2.2 : 0.0;
      double deepE = 0.15 + deepHrScore + deepMoveScore + deepAutonomicScore + highHrDeepPenalty;

      // --- REM emission ---
      final remHrScore = (0.85 * zGlobal + 0.65 * detrendedZ).clamp(-2.4, 1.85);
      double remMoveScore = 0.0;
      if (hasAcc) {
        if (excessMove < 0.022 && inp.movementIndex < 0.035) {
          remMoveScore = 0.55;
        } else if (excessMove > 0.040) {
          remMoveScore = -2.2;
        }
      }

      double remAutonomicScore = 0.0;
      if (hasPpi && inp.rmssd > 0) {
        final rmssdRatio = inp.rmssd / rmssdRef;
        // REM: lower vagal RMSSD than Deep (0.55..1.05x) accompanied by higher HR or autonomic drift
        if (rmssdRatio < 1.02 && rmssdRatio >= 0.50) {
          final elevationBonus = (zGlobal > 0.20 || detrendedHr > 0.8) ? 1.15 : -0.45;
          final driftBonus = (relDrift > 1.08 || (hasWithinEpochHrStats && relHrStd > 1.15)) ? 0.85 : 0.0;
          remAutonomicScore = 0.55 + elevationBonus + driftBonus;
        } else if (rmssdRatio >= 1.08) {
          remAutonomicScore = -1.6;
        } else {
          remAutonomicScore = -0.5;
        }
      } else {
        // 1Hz HR-only: REM shows phasic HR volatility (within-epoch std/range OR 2.5-min wander)
        // combined with HR above the resting nadir.
        final hasPhasicBurst = (hasWithinEpochHrStats && (relHrStd >= 1.12 || inp.hrRange >= 6.0)) ||
            relDrift >= 1.25;
        if (hrAboveP10 >= 2.2 && hrAboveP10 <= 14.5 && hasPhasicBurst) {
          remAutonomicScore = 1.65 + ((relHrStd - 1.1) * 0.7).clamp(0.0, 0.9);
        } else if (hrAboveP10 < 2.0) {
          remAutonomicScore = -2.0;
        } else {
          // Calm flat moderate HR -> should stay Light, not REM
          remAutonomicScore = -1.15;
        }
      }
      final tooHighForRem = hrAboveP10 > 14.5 ? -2.0 : 0.0;
      double remE = -0.20 + remHrScore + remMoveScore + remAutonomicScore + tooHighForRem;

      // --- LIGHT (N1/N2) emission ---
      // Transitional baseline anchored near median HR and moderate stability
      final lightCenterFit = (1.15 - 0.75 * zGlobal.abs() - 0.35 * detrendedZ.abs()).clamp(-1.4, 1.15);
      double lightMoveFit = 0.0;
      if (hasAcc) {
        if (excessMove >= 0.015 && excessMove <= 0.050) {
          lightMoveFit = 0.65;
        } else if (excessMove > 0.055) {
          lightMoveFit = -1.6;
        }
      }
      final lightCalmBonus = (!hasPpi && hasWithinEpochHrStats && relHrStd < 1.05 && inp.hrRange < 5.5 && hrAboveP10 > 2.5)
          ? 0.85
          : 0.0;
      double lightE = 0.45 + lightCenterFit + lightMoveFit + lightCalmBonus;

      // --- Gentle Circadian & Ultradian Time-of-Night Priors (overnight >= 3h only) ---
      if (applyCircadianPrior) {
        final tau = n > 1 ? i / (n - 1) : 0.5;
        // Homeostatic Process S: Deep gently favored in first 45% of night
        deepE += 0.42 * (1.0 - 2.0 * tau);
        // REM latency suppression in first ~35 min (70 epochs), gentle late-night rise
        if (i < 70) {
          remE -= 0.65;
        } else {
          remE += 0.45 * (tau - 0.35);
        }
      }

      return [wakeE, remE, lightE, deepE];
    });

    // 8. Viterbi Decoding with Physiological Log-Transition Matrix
    // States: 0 = Wake, 1 = REM, 2 = Light, 3 = Deep
    const logTrans = <List<double>>[
      //  Wake   REM   Light  Deep
      [-0.35, -3.80, -1.50, -4.50], // from Wake
      [-2.10, -0.12, -1.50, -3.80], // from REM
      [-1.80, -1.60, -0.18, -1.60], // from Light
      [-2.60, -3.60, -1.50, -0.10], // from Deep
    ];

    // Initial state log-priors (recording typically starts awake or light)
    const initLogPrior = <double>[0.15, -1.80, 0.25, -0.60];

    final dp = List.generate(n, (_) => List<double>.filled(4, -1e9));
    final backptr = List.generate(n, (_) => List<int>.filled(4, 2));

    for (int s = 0; s < 4; s++) {
      dp[0][s] = initLogPrior[s] + emissions[0][s];
    }

    for (int t = 1; t < n; t++) {
      for (int curr = 0; curr < 4; curr++) {
        double bestVal = -1e9;
        int bestPrev = 2;
        for (int prev = 0; prev < 4; prev++) {
          final candidate = dp[t - 1][prev] + logTrans[prev][curr];
          if (candidate > bestVal) {
            bestVal = candidate;
            bestPrev = prev;
          }
        }
        dp[t][curr] = bestVal + emissions[t][curr];
        backptr[t][curr] = bestPrev;
      }
    }

    // Backtrack globally optimal stage path
    final decodedStates = List<int>.filled(n, 2);
    int bestLast = 2;
    double bestLastVal = -1e9;
    for (int s = 0; s < 4; s++) {
      if (dp[n - 1][s] > bestLastVal) {
        bestLastVal = dp[n - 1][s];
        bestLast = s;
      }
    }
    decodedStates[n - 1] = bestLast;
    for (int t = n - 2; t >= 0; t--) {
      decodedStates[t] = backptr[t + 1][decodedStates[t + 1]];
    }

    // Build SleepEpoch timeline
    final stagedEpochs = List<SleepEpoch>.generate(n, (i) {
      final inp = inputs[i];
      return SleepEpoch(
        sessionId: sessionId,
        timestamp: inp.timestamp,
        stage: SleepStageExtension.fromCode(decodedStates[i]),
        meanHr: inp.meanHr,
        rmssd: inp.rmssd,
        movementIndex: inp.movementIndex,
        hrStd: inp.hrStd,
        hrRange: inp.hrRange,
      );
    });

    // 9. Sleep Boundary Detection (Sleep Onset Latency & WASO)
    final boundaries = _detectSleepBoundaries(stagedEpochs);

    // 10. Compute clean sleep-only physiological summary (restingHr = p10 of asleep epochs)
    final asleepHrs = stagedEpochs
        .where((e) => e.stage != SleepStage.wake && e.meanHr > 25 && e.meanHr < 230)
        .map((e) => e.meanHr)
        .toList();
    final hrPool = asleepHrs.length >= 6 ? asleepHrs : effectiveCoreHrs;
    final finalRestingHr = hrPool.isNotEmpty ? _percentile(hrPool, 0.10) : sleepP10Hr;
    final finalMedianHr = hrPool.isNotEmpty ? _percentile(hrPool, 0.50) : sleepMedianHr;
    final nocturnalDip = (finalMedianHr - finalRestingHr).clamp(0.0, 40.0);

    return StagedSessionResult(
      epochs: stagedEpochs,
      restingHr: finalRestingHr,
      sleepMedianHr: finalMedianHr,
      nocturnalHrDip: nocturnalDip,
      sleepOnsetIndex: boundaries.onsetIndex,
      finalWakeIndex: boundaries.finalWakeIndex,
      sleepOnsetLatencyMin: boundaries.solMin,
      wasoMin: boundaries.wasoMin,
    );
  }

  static ({int onsetIndex, int finalWakeIndex, int solMin, int wasoMin}) _detectSleepBoundaries(
    List<SleepEpoch> epochs,
  ) {
    final n = epochs.length;
    if (n == 0) {
      return (onsetIndex: 0, finalWakeIndex: 0, solMin: 0, wasoMin: 0);
    }

    // Sleep onset: first sustained run of >= minOnsetRun non-wake epochs (5 min for overnight, 2 min for short)
    final minOnsetRun = n >= 40 ? 10 : min(4, n);
    int onsetIndex = 0;
    int run = 0;
    bool foundOnset = false;
    for (int i = 0; i < n; i++) {
      if (epochs[i].stage != SleepStage.wake) {
        run++;
        if (run >= minOnsetRun) {
          onsetIndex = i - minOnsetRun + 1;
          foundOnset = true;
          break;
        }
      } else {
        run = 0;
      }
    }

    if (!foundOnset) {
      final firstNonWake = epochs.indexWhere((e) => e.stage != SleepStage.wake);
      onsetIndex = firstNonWake >= 0 ? firstNonWake : 0;
    }

    // Final wake: last non-wake epoch with sustained sleep behind it
    final minEndRun = n >= 40 ? 6 : min(2, n);
    int finalWakeIndex = n - 1;
    int tailRun = 0;
    bool foundEnd = false;
    for (int i = n - 1; i >= onsetIndex; i--) {
      if (epochs[i].stage != SleepStage.wake) {
        tailRun++;
        if (tailRun >= minEndRun) {
          finalWakeIndex = i + minEndRun - 1;
          foundEnd = true;
          break;
        }
      } else {
        tailRun = 0;
      }
    }
    if (!foundEnd) {
      final lastNonWake = epochs.lastIndexWhere((e) => e.stage != SleepStage.wake);
      finalWakeIndex = lastNonWake >= onsetIndex ? lastNonWake : n - 1;
    }

    int wasoEpochs = 0;
    for (int i = onsetIndex; i <= finalWakeIndex; i++) {
      if (epochs[i].stage == SleepStage.wake) {
        wasoEpochs++;
      }
    }

    return (
      onsetIndex: onsetIndex,
      finalWakeIndex: finalWakeIndex,
      solMin: (onsetIndex * 0.5).round(),
      wasoMin: (wasoEpochs * 0.5).round(),
    );
  }

  static List<double> _computeRollingBaselineHr(
    List<EpochStagingInput> inputs,
    List<bool> isCore,
    double fallbackMedian,
  ) {
    final n = inputs.length;
    if (n <= 10) return List<double>.filled(n, fallbackMedian);

    // 75-minute half-window = 75 epochs each side (total ~75-150 min ultradian scale), capped for shorter sessions
    final halfWindow = min(75, max(12, n ~/ 4));
    const stride = 4;

    final anchorIndices = <int>[];
    final anchorValues = <double>[];

    for (int i = 0; i < n; i += stride) {
      anchorIndices.add(i);
      anchorValues.add(_windowMedianHr(inputs, isCore, i, halfWindow, fallbackMedian));
    }
    if (anchorIndices.last != n - 1) {
      anchorIndices.add(n - 1);
      anchorValues.add(_windowMedianHr(inputs, isCore, n - 1, halfWindow, fallbackMedian));
    }

    final result = List<double>.filled(n, fallbackMedian);
    for (int a = 0; a < anchorIndices.length - 1; a++) {
      final i0 = anchorIndices[a];
      final i1 = anchorIndices[a + 1];
      final v0 = anchorValues[a];
      final v1 = anchorValues[a + 1];
      final span = (i1 - i0).toDouble();
      for (int i = i0; i <= i1; i++) {
        final frac = span > 0 ? (i - i0) / span : 0.0;
        result[i] = v0 + (v1 - v0) * frac;
      }
    }
    return result;
  }

  static double _windowMedianHr(
    List<EpochStagingInput> inputs,
    List<bool> isCore,
    int center,
    int halfWindow,
    double fallback,
  ) {
    final start = max(0, center - halfWindow);
    final end = min(inputs.length - 1, center + halfWindow);
    final vals = <double>[];
    for (int j = start; j <= end; j++) {
      if (isCore[j]) vals.add(inputs[j].meanHr);
    }
    if (vals.length < 4) {
      vals.clear();
      for (int j = start; j <= end; j++) {
        if (inputs[j].meanHr > 25 && inputs[j].meanHr < 230) {
          vals.add(inputs[j].meanHr);
        }
      }
    }
    return vals.isNotEmpty ? _percentile(vals, 0.50) : fallback;
  }

  static List<double> _computeLocalHrDrift(
    List<EpochStagingInput> inputs,
    List<bool> isCore,
  ) {
    final n = inputs.length;
    final drifts = List<double>.filled(n, 0.0);
    for (int i = 0; i < n; i++) {
      final start = max(0, i - 2);
      final end = min(n - 1, i + 2);
      final vals = <double>[];
      for (int j = start; j <= end; j++) {
        if (isCore[j] || !isCore[i]) {
          vals.add(inputs[j].meanHr);
        }
      }
      if (vals.length < 2) {
        drifts[i] = 0.0;
        continue;
      }
      final mean = vals.reduce((a, b) => a + b) / vals.length;
      double sumSq = 0.0;
      for (final v in vals) {
        final d = v - mean;
        sumSq += d * d;
      }
      drifts[i] = sqrt(sumSq / (vals.length - 1));
    }
    return drifts;
  }

  static double _percentile(List<double> values, double p) {
    if (values.isEmpty) return 0.0;
    final sorted = List<double>.from(values)..sort();
    final pos = p.clamp(0.0, 1.0) * (sorted.length - 1);
    final lo = pos.floor();
    final hi = pos.ceil();
    if (lo == hi) return sorted[lo];
    return sorted[lo] + (sorted[hi] - sorted[lo]) * (pos - lo);
  }
}
