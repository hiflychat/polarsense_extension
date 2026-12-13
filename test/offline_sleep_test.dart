import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:polar/polar.dart';
import 'package:polarsense_extension/core/ble/polar_ble_manager.dart';
import 'package:polarsense_extension/core/database/models/sleep_record.dart';
import 'package:polarsense_extension/features/sleep/hrv_calculator.dart';
import 'package:polarsense_extension/features/sleep/recovery_score_calculator.dart';
import 'package:polarsense_extension/features/sleep/sleep_engine.dart';
import 'package:polarsense_extension/features/sleep/sleep_session_controller.dart';
import 'package:polarsense_extension/features/sleep/sleep_staging_model.dart';

void main() {
  group('Offline Sleep Processing & Analysis Tests', () {
    test('generateMockSleepExerciseData produces 7.5 hours of continuous 1-second samples', () {
      final exerciseData = PolarBleManager.generateMockSleepExerciseData();

      expect(exerciseData.interval, 1);
      // 7.5 hours * 3600 seconds = 27,000 samples
      expect(exerciseData.samples.length, 27000);

      // Verify samples are in valid RR interval range (ms)
      for (final s in exerciseData.samples) {
        expect(s, greaterThanOrEqualTo(500));
        expect(s, lessThanOrEqualTo(1500));
      }
    });

    test('Correctly identifies RR intervals (ms) vs HR (BPM) based on value threshold', () {
      // Case A: Optical PPG pulse-to-pulse intervals (ms)
      final rrSamples = [950, 970, 960, 940, 1010];
      final avgRr = rrSamples.reduce((a, b) => a + b) / rrSamples.length;
      final isRr = avgRr > 250;
      expect(isRr, isTrue);

      // Case B: Processed Heart Rate (BPM)
      final hrSamples = [62, 63, 61, 60, 64];
      final avgHr = hrSamples.reduce((a, b) => a + b) / hrSamples.length;
      final isHr = avgHr > 250;
      expect(isHr, isFalse);
    });

    test('30-second epoch chunking partitions 1-second samples into 30 samples per epoch', () {
      const intervalSec = 1;
      const samplesPerEpoch = 30 ~/ intervalSec;
      expect(samplesPerEpoch, 30);

      // 600 samples = 20 epochs
      final mockSamples = List.generate(600, (i) => 900 + (i % 50));
      int epochCount = 0;

      for (int i = 0; i < mockSamples.length; i += samplesPerEpoch) {
        final chunk = mockSamples.sublist(i, min(i + samplesPerEpoch, mockSamples.length));
        expect(chunk.length, 30);
        epochCount++;
      }

      expect(epochCount, 20);
    });

    test('Offline HR samples synthesized to equivalent RR intervals for RMSSD calculation', () {
      // 30 BPM samples at 60 bpm -> 1000 ms RR intervals
      final hrSamples = List.generate(30, (i) => i.isEven ? 60 : 62);
      final rrs = hrSamples.map((hr) => (60000.0 / hr).round()).toList();

      expect(rrs.first, 1000);
      expect(rrs[1], 968);

      final rmssd = HrvCalculator.calculateRmssd(rrs);
      expect(rmssd, closeTo(32.0, 1.0));
    });

    test('Full 7.5-hour offline mock session stages into Deep, Light, REM, and Wake', () {
      final exerciseData = PolarBleManager.generateMockSleepExerciseData();

      const baselineRestingHr = 58.0;
      const baselineRmssd = 42.0;

      final stageCounts = <SleepStage, int>{
        SleepStage.wake: 0,
        SleepStage.light: 0,
        SleepStage.deep: 0,
        SleepStage.rem: 0,
      };

      final allEpochHr = <double>[];
      final allEpochRmssd = <double>[];
      final generatedEpochs = <SleepEpoch>[];

      // Slicing into 900 30-second epochs
      for (int i = 0; i < exerciseData.samples.length; i += 30) {
        final chunk = exerciseData.samples.sublist(i, i + 30);
        final epochHrList = chunk.map((ppi) => 60000.0 / ppi).toList();
        final meanHr = epochHrList.reduce((a, b) => a + b) / epochHrList.length;
        final rmssd = HrvCalculator.calculateRmssd(chunk);

        final maxHr = epochHrList.reduce(max);
        final minHr = epochHrList.reduce(min);
        double movementIndex = 0.005;
        if (maxHr - minHr > 12.0) {
          movementIndex = (maxHr - minHr) / 100.0;
        }

        final stage = SleepStagingModel.classifyEpoch(
          epochMovementIndex: movementIndex,
          epochMeanHr: meanHr,
          epochRmssd: rmssd,
          baselineRestingHr: baselineRestingHr,
          baselineRmssd: baselineRmssd,
        );

        allEpochHr.add(meanHr);
        allEpochRmssd.add(rmssd);

        generatedEpochs.add(SleepEpoch(
          sessionId: 'mock-offline-session',
          timestamp: DateTime.now().add(Duration(seconds: (i ~/ 30) * 30)),
          stage: stage,
          meanHr: meanHr,
          rmssd: rmssd,
          movementIndex: movementIndex,
        ));
      }

      // Apply continuity smoother
      final smoothedEpochs = SleepStagingModel.smoothEpochs(generatedEpochs);
      for (final ep in smoothedEpochs) {
        stageCounts[ep.stage] = (stageCounts[ep.stage] ?? 0) + 1;
      }

      // Assert that all four stages are detected
      expect(stageCounts[SleepStage.wake]!, greaterThan(0));
      expect(stageCounts[SleepStage.deep]!, greaterThan(50)); // deep slow wave sleep
      expect(stageCounts[SleepStage.rem]!, greaterThan(50));   // rem sleep
      expect(stageCounts[SleepStage.light]!, greaterThan(50)); // light sleep

      // Assert resting HR (10th percentile)
      allEpochHr.sort();
      final p10Index = (allEpochHr.length * 0.10).floor();
      final restingHr = allEpochHr[p10Index];
      expect(restingHr, closeTo(52.0, 4.0));

      // Assert average RMSSD
      final avgRmssd = allEpochRmssd.reduce((a, b) => a + b) / allEpochRmssd.length;
      expect(avgRmssd, greaterThan(35.0));

      // Calculate recovery score
      final recovery = RecoveryScoreCalculator.calculate(
        durationMinutes: 450,
        deepMinutes: (stageCounts[SleepStage.deep]! * 0.5).round(),
        remMinutes: (stageCounts[SleepStage.rem]! * 0.5).round(),
        nightRmssd: avgRmssd,
        baseline14DayRmssd: baselineRmssd,
      );

      expect(recovery.totalScore, greaterThanOrEqualTo(80));
      expect(recovery.totalScore, lessThanOrEqualTo(100));
    });

    test('Deduplication logic accurately detects overlapping sessions within 15 minutes', () {
      final baseDate = DateTime(2026, 11, 10, 8, 0, 0);
      final existingSessions = [
        SleepSession(
          id: 'test-session-1',
          startTime: baseDate,
          endTime: baseDate.add(const Duration(hours: 7)),
          durationMinutes: 420,
          wakeMinutes: 20,
          remMinutes: 90,
          lightMinutes: 210,
          deepMinutes: 100,
          restingHr: 54,
          avgRmssd: 45,
          recoveryScore: 88,
          syncedToHealth: false,
        ),
      ];

      bool isAlreadyImported(DateTime entryDate) {
        return existingSessions.any((s) =>
            s.startTime.difference(entryDate).inMinutes.abs() < 15);
      }

      // Exact time -> true
      expect(isAlreadyImported(baseDate), isTrue);
      // 5 minutes difference -> true
      expect(isAlreadyImported(baseDate.add(const Duration(minutes: 5))), isTrue);
      // 2 hours difference -> false (new session)
      expect(isAlreadyImported(baseDate.add(const Duration(hours: 2))), isFalse);
    });

    test('OfflineSyncResult distinguishes errors, empty scans, and synced sessions', () {
      const errorResult = OfflineSyncResult(
        entriesFound: 0,
        errorMessage: 'SYSTEM_BUSY',
        diagnostics: {'u0Paths': []},
      );
      expect(errorResult.isSuccess, isFalse);
      expect(errorResult.errorMessage, 'SYSTEM_BUSY');

      final session = SleepSession(
        id: 'sense_20261112083000',
        startTime: DateTime(2026, 11, 12, 0, 30),
        endTime: DateTime(2026, 11, 12, 8, 0),
        durationMinutes: 450,
        wakeMinutes: 20,
        remMinutes: 100,
        lightMinutes: 230,
        deepMinutes: 100,
        restingHr: 54,
        avgRmssd: 48,
        recoveryScore: 90,
        syncedToHealth: false,
      );
      final okResult = OfflineSyncResult(
        session: session,
        entriesFound: 1,
        syncedCount: 1,
      );
      expect(okResult.isSuccess, isTrue);
      expect(okResult.syncedCount, 1);
    });

    test('SleepEngine.analyzeOfflineSamples stages Green-LED 1Hz HR data without fake RMSSD', () {
      // Simulate 7 hours (25,200 1Hz BPM samples) with Deep, REM, Light, and brief Wake
      final hrSamples = <int>[];
      final rand = Random(7);
      for (int epoch = 0; epoch < 840; epoch++) {
        for (int s = 0; s < 30; s++) {
          if (epoch < 20 || epoch >= 820) {
            // Wake onset & morning wake
            hrSamples.add(74 + rand.nextInt(5));
          } else if ((epoch >= 100 && epoch < 260) || (epoch >= 420 && epoch < 560)) {
            // Deep slow-wave sleep: calm low HR around 52-53 bpm
            hrSamples.add(52 + (s % 5 == 0 ? 1 : 0));
          } else if ((epoch >= 280 && epoch < 360) || (epoch >= 600 && epoch < 740)) {
            // REM sleep: phasic oscillation between 58 and 66 bpm
            hrSamples.add(59 + ((s % 6 < 3) ? 6 : 0) + rand.nextInt(2));
          } else {
            // Light sleep: intermediate ~56 bpm with mild drift
            hrSamples.add(56 + (s % 4 == 0 ? 2 : 0));
          }
        }
      }

      final analyzed = SleepEngine.analyzeOfflineSamples(
        sessionId: 'hr_only_test',
        startTime: DateTime(2026, 11, 11, 23, 30),
        exerciseData: PolarExerciseData(interval: 1, samples: hrSamples),
      );

      expect(analyzed, isNotNull);
      final session = analyzed!.session;
      expect(session.dataSource, SleepSession.sourceOfflineHrOnly);
      expect(session.isHrOnlyOffline, isTrue);
      expect(session.hasHrvData, isFalse);
      expect(session.avgRmssd, 0.0); // Does not fabricate PPI RMSSD from 1Hz BPM
      expect(session.deepMinutes, greaterThan(60));
      expect(session.lightMinutes, greaterThan(60));
      expect(session.remMinutes, greaterThan(60));
      expect(session.wakeMinutes, greaterThan(10));
      expect(session.recoveryScore, greaterThanOrEqualTo(80));
    });

    test('SleepEngine.analyzeOfflineSamples anchors first-night baseline to low RHR sleepers (48 bpm)', () {
      // Simulate a fit sleeper with 48 bpm resting HR on night 1 (prior default = 60 bpm)
      final ppiSamples = <int>[];
      for (int epoch = 0; epoch < 240; epoch++) {
        final targetHr = epoch < 120 ? 48.0 : 56.0; // Deep 48 bpm, Light/REM 56 bpm
        final basePpi = (60000.0 / targetHr).round();
        for (int s = 0; s < 30; s++) {
          final diff = epoch < 120 ? (s.isEven ? 30 : -30) : (s.isEven ? 18 : -18);
          ppiSamples.add(basePpi + diff);
        }
      }

      final analyzed = SleepEngine.analyzeOfflineSamples(
        sessionId: 'ppi_low_rhr_test',
        startTime: DateTime(2026, 11, 11, 23, 0),
        exerciseData: PolarExerciseData(interval: 1, samples: ppiSamples),
        priorBaselineRestingHr: 60.0,
        priorBaseline14DayRmssd: 42.0,
      );

      expect(analyzed, isNotNull);
      expect(analyzed!.session.dataSource, SleepSession.sourceOfflinePpi);
      expect(analyzed.session.hasHrvData, isTrue);
      expect(analyzed.session.restingHr, closeTo(48.0, 1.5));
      expect(analyzed.session.deepMinutes, greaterThan(30));
      expect(analyzed.session.remMinutes, greaterThan(30));
    });

    test('SleepEngine.analyzeOfflineSamples keeps Deep Sleep robust across +6 bpm night-to-night RHR drift & RSA', () {
      // Simulate Night 2 where RHR jumped from 54 -> 60 bpm and Deep has 5-6 bpm RSA breathing swings
      final hrSamples = <int>[];
      for (int epoch = 0; epoch < 600; epoch++) {
        for (int s = 0; s < 30; s++) {
          if (epoch < 200) {
            // Deep slow-wave sleep at ~61 bpm with gentle 5-6 bpm respiratory swing (58..64)
            const wave = [58, 59, 61, 63, 64, 62, 60, 59];
            hrSamples.add(wave[s % wave.length]);
          } else if (epoch < 360) {
            // REM sleep: autonomic variability at 65..73 bpm
            hrSamples.add(66 + ((s % 6 < 3) ? 7 : 0));
          } else {
            // Light sleep steady at 65..67 bpm
            hrSamples.add(65 + (s % 4 == 0 ? 2 : 0));
          }
        }
      }

      final analyzed = SleepEngine.analyzeOfflineSamples(
        sessionId: 'hr_shift_rsa_test',
        startTime: DateTime(2026, 11, 15, 23, 30),
        exerciseData: PolarExerciseData(interval: 1, samples: hrSamples),
        priorBaselineRestingHr: 54.0, // Prior night was 6 bpm lower
      );

      expect(analyzed, isNotNull);
      expect(analyzed!.session.deepMinutes, greaterThan(60));
      expect(analyzed.session.remMinutes, greaterThan(40));
    });

    test('v2 HMM preserves early-night Deep Sleep even when HR slopes downward by 7 bpm overnight', () {
      // Realistic night: early HR is ~63 bpm (late meal/load) sloping down to ~55 bpm by 05:30 AM.
      // Global P10 lands at ~54 bpm near morning, yet genuine Deep Slow-Wave bouts happen in hours 0.5-2.5!
      final hrSamples = <int>[];
      const totalEpochs = 900; // 7.5 hours
      for (int ep = 0; ep < totalEpochs; ep++) {
        final progress = ep / (totalEpochs - 1);
        final circadianBase = 64.0 - 7.0 * progress; // Slopes from 64 down to 57 bpm
        for (int s = 0; s < 30; s++) {
          if (ep < 24 || ep >= 876) {
            // Pre-sleep wake & morning wake
            hrSamples.add((circadianBase + 16.0 + (s % 4)).round());
          } else if ((ep >= 60 && ep < 180) || (ep >= 300 && ep < 390)) {
            // Early-night Deep SWS troughs (-4 bpm below local circadian curve, steady)
            hrSamples.add((circadianBase - 4.0 + (s % 6 == 0 ? 1 : 0)).round());
          } else if ((ep >= 460 && ep < 550) || (ep >= 700 && ep < 820)) {
            // Late-night REM bouts (+4 bpm above local curve with phasic oscillation)
            hrSamples.add((circadianBase + 3.0 + ((s % 6 < 3) ? 6 : 0)).round());
          } else {
            // Light sleep riding the circadian baseline
            hrSamples.add((circadianBase + (s % 5 == 0 ? 1 : 0)).round());
          }
        }
      }

      final analyzed = SleepEngine.analyzeOfflineSamples(
        sessionId: 'sloping_circadian_test',
        startTime: DateTime(2026, 12, 12, 23, 30),
        exerciseData: PolarExerciseData(interval: 1, samples: hrSamples),
      );

      expect(analyzed, isNotNull);
      final session = analyzed!.session;
      final epochs = analyzed.epochs;

      // Must recover substantial Deep Sleep (> 60 min) despite sloping HR curve
      expect(session.deepMinutes, greaterThan(60));
      expect(session.remMinutes, greaterThan(45));
      expect(session.sleepOnsetLatencyMin, greaterThanOrEqualTo(8));
      expect(session.algorithmVersion, SleepSession.currentAlgorithmVersion);

      // Verify Viterbi prevents impossible direct Wake -> Deep jumps
      int wakeToDeepJumps = 0;
      for (int i = 1; i < epochs.length; i++) {
        if (epochs[i - 1].stage == SleepStage.wake && epochs[i].stage == SleepStage.deep) {
          wakeToDeepJumps++;
        }
      }
      expect(wakeToDeepJumps, 0);
    });

    test('SleepEngine.reanalyzeStoredSession silently upgrades legacy v1 records to v2', () {
      final t0 = DateTime(2026, 12, 10, 23, 30);
      // Legacy v1 epochs (hrStd=0, hrRange=0) that previously showed only 4 min of Deep
      // despite clear early-night slow-wave HR troughs.
      final legacyEpochs = List.generate(720, (i) {
        final progress = i / 719.0;
        final circadian = 63.0 - 6.0 * progress;
        double hr;
        if (i < 20 || i >= 700) {
          hr = 78.0;
        } else if (i >= 60 && i < 200) {
          hr = circadian - 4.0; // Calm deep trough
        } else if (i >= 460 && i < 600) {
          hr = circadian + 4.5 + (i.isEven ? 3.5 : -1.5); // REM phasic wander
        } else {
          hr = circadian;
        }
        return SleepEpoch(
          sessionId: 'legacy_v1_night',
          timestamp: t0.add(Duration(seconds: i * 30)),
          stage: i >= 100 && i < 108 ? SleepStage.deep : SleepStage.light,
          meanHr: hr,
          rmssd: 0.0,
          movementIndex: 0.005,
        );
      });

      final legacySession = SleepSession(
        id: 'legacy_v1_night',
        startTime: t0,
        endTime: t0.add(const Duration(hours: 6)),
        durationMinutes: 360,
        wakeMinutes: 20,
        remMinutes: 40,
        lightMinutes: 296,
        deepMinutes: 4,
        restingHr: 56.0,
        avgRmssd: 0.0,
        recoveryScore: 52,
        dataSource: SleepSession.sourceOfflineHrOnly,
        algorithmVersion: 1,
      );

      final upgraded = SleepEngine.reanalyzeStoredSession(
        existingSession: legacySession,
        existingEpochs: legacyEpochs,
      );

      expect(upgraded, isNotNull);
      expect(upgraded!.session.algorithmVersion, SleepSession.currentAlgorithmVersion);
      expect(upgraded.session.deepMinutes, greaterThan(45));
      expect(upgraded.session.remMinutes, greaterThan(30));
    });
  });
}
