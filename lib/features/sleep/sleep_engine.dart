import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:polar/polar.dart';
import 'package:uuid/uuid.dart';
import '../../core/database/health_database.dart';
import '../../core/database/models/sleep_record.dart';
import '../../core/notifications/notification_service.dart';
import '../sedentary/sedentary_engine.dart';
import 'hrv_calculator.dart';
import 'sleep_staging_model.dart';
import 'recovery_score_calculator.dart';

class LiveSleepStatus {
  final bool isTracking;
  final String? sessionId;
  final Duration elapsed;
  final double currentHr;
  final double currentRmssd;
  final SleepStage currentStage;
  final int totalEpochs;

  LiveSleepStatus({
    required this.isTracking,
    this.sessionId,
    required this.elapsed,
    required this.currentHr,
    required this.currentRmssd,
    required this.currentStage,
    required this.totalEpochs,
  });
}

class SleepEngine {
  final HealthDatabase _database = HealthDatabase();
  final NotificationService _notifications = NotificationService();

  bool _isTracking = false;
  bool get isTracking => _isTracking;

  String? _activeSessionId;
  DateTime? _sessionStartTime;

  StreamSubscription<PolarAccData>? _accSub;
  StreamSubscription<PolarPpiData>? _ppiSub;

  final List<int> _epochPpiBuffer = [];
  final List<double> _epochVmuBuffer = [];
  DateTime? _epochStartTime;
  static const Duration _epochDuration = Duration(seconds: 30);

  final List<EpochStagingInput> _sessionInputs = [];

  double _baselineRestingHr = 60.0;
  int _baselineHrCount = 0;
  double _baseline14DayRmssd = 42.0;
  int _baselineRmssdCount = 0;

  double _latestHr = 0.0;
  double _latestRmssd = 0.0;
  SleepStage _latestStage = SleepStage.wake;

  final _statusController = StreamController<LiveSleepStatus>.broadcast();
  Stream<LiveSleepStatus> get statusStream => _statusController.stream;

  Timer? _statusTicker;

  Future<void> startSession({
    required Stream<PolarAccData> accStream,
    required Stream<PolarPpiData> ppiStream,
  }) async {
    if (_isTracking) return;

    final hrStats = await _database.getBaselineRestingHrStats();
    final rmssdStats = await _database.get14DayBaselineRmssdStats();
    _baselineRestingHr = hrStats.value;
    _baselineHrCount = hrStats.sampleCount;
    _baseline14DayRmssd = rmssdStats.value;
    _baselineRmssdCount = rmssdStats.sampleCount;

    _activeSessionId = const Uuid().v4();
    _sessionStartTime = DateTime.now();
    _isTracking = true;

    _sessionInputs.clear();
    _epochPpiBuffer.clear();
    _epochVmuBuffer.clear();
    _epochStartTime = DateTime.now();

    _accSub = accStream.listen(
      _processAccData,
      onError: (err) {
        debugPrint('[SleepEngine] ACC stream error: $err');
      },
      cancelOnError: false,
    );
    _ppiSub = ppiStream.listen(
      _processPpiData,
      onError: (err) {
        debugPrint('[SleepEngine] PPI stream error: $err');
      },
      cancelOnError: false,
    );

    _statusTicker?.cancel();
    _statusTicker = Timer.periodic(const Duration(seconds: 1), (_) {
      _emitLiveStatus();
    });

    debugPrint('[SleepEngine] Started sleep tracking session: $_activeSessionId');
    _emitLiveStatus();
  }

  void _processAccData(PolarAccData data) {
    if (!_isTracking) return;

    for (final sample in data.samples) {
      final vmu = SedentaryEngine.calculateVmu(sample.x, sample.y, sample.z);
      _epochVmuBuffer.add(vmu);
    }

    _checkEpochCompletion();
  }

  void _processPpiData(PolarPpiData data) {
    if (!_isTracking) return;

    for (final sample in data.samples) {
      if (HrvCalculator.isValidPpi(ppiMs: sample.ppi, blockerBit: sample.blockerBit)) {
        _epochPpiBuffer.add(sample.ppi);
      }
    }

    _checkEpochCompletion();
  }

  void _checkEpochCompletion() {
    final now = DateTime.now();
    _epochStartTime ??= now;

    if (now.difference(_epochStartTime!) >= _epochDuration) {
      _finalizeEpoch(now);
      _epochStartTime = now;
      _epochPpiBuffer.clear();
      _epochVmuBuffer.clear();
    }
  }

  void _finalizeEpoch(DateTime timestamp) {
    final movementIndex = _epochVmuBuffer.isNotEmpty
        ? _epochVmuBuffer.reduce((a, b) => a + b) / _epochVmuBuffer.length
        : 0.0;
    final peakMovement = _epochVmuBuffer.isNotEmpty
        ? _epochVmuBuffer.reduce(max)
        : 0.0;

    double meanHr;
    double rmssd;
    double hrStd = 0.0;
    double hrRange = 0.0;

    if (_epochPpiBuffer.isNotEmpty) {
      final cleanedPpi = HrvCalculator.cleanEctopicPpi(_epochPpiBuffer);
      meanHr = HrvCalculator.calculateMeanHr(cleanedPpi);
      rmssd = HrvCalculator.calculateFilteredRmssd(_epochPpiBuffer);

      final hrs = cleanedPpi.map((p) => 60000.0 / p).toList();
      if (hrs.length > 1) {
        final maxH = hrs.reduce(max);
        final minH = hrs.reduce(min);
        hrRange = maxH - minH;
        double sumSq = 0.0;
        for (final h in hrs) {
          final d = h - meanHr;
          sumSq += d * d;
        }
        hrStd = sqrt(sumSq / (hrs.length - 1));
      }
    } else {
      meanHr = _latestHr > 0 ? _latestHr : _baselineRestingHr;
      rmssd = _latestRmssd > 0 ? _latestRmssd : _baseline14DayRmssd;
    }

    // Live single-epoch preview classification (re-decoded globally by HMM/Viterbi at stopSession)
    final SleepStage stage;
    if (_epochPpiBuffer.isEmpty && movementIndex > 0.08) {
      stage = SleepStage.wake;
    } else {
      stage = SleepStagingModel.classifyEpoch(
        epochMovementIndex: movementIndex,
        epochMeanHr: meanHr,
        epochRmssd: rmssd,
        baselineRestingHr: _baselineRestingHr,
        baselineRmssd: _baseline14DayRmssd,
      );
    }

    _latestHr = meanHr;
    _latestRmssd = rmssd;
    _latestStage = stage;

    _sessionInputs.add(EpochStagingInput(
      timestamp: timestamp,
      meanHr: meanHr,
      hrStd: hrStd,
      hrRange: hrRange,
      rmssd: rmssd,
      movementIndex: movementIndex,
      peakMovement: peakMovement,
    ));
  }

  Future<SleepSession?> stopSession() async {
    if (!_isTracking || _activeSessionId == null || _sessionStartTime == null) return null;

    final endTime = DateTime.now();
    _isTracking = false;

    _accSub?.cancel();
    _accSub = null;
    _ppiSub?.cancel();
    _ppiSub = null;
    _statusTicker?.cancel();
    _statusTicker = null;

    if (_epochPpiBuffer.length >= 10 || _epochVmuBuffer.isNotEmpty) {
      _finalizeEpoch(endTime);
    }

    final durationMinutes = max(
      endTime.difference(_sessionStartTime!).inMinutes,
      (_sessionInputs.length * 0.5).round(),
    );

    final analyzed = _buildSessionFromInputs(
      sessionId: _activeSessionId!,
      startTime: _sessionStartTime!,
      endTime: endTime,
      durationMinutes: durationMinutes,
      inputs: _sessionInputs,
      dataSource: SleepSession.sourceLiveAccPpi,
      priorBaselineRestingHr: _baselineRestingHr,
      priorHrSampleCount: _baselineHrCount,
      priorBaseline14DayRmssd: _baseline14DayRmssd,
      priorRmssdSampleCount: _baselineRmssdCount,
    );

    await _database.insertSleepSession(analyzed.session);
    await _database.insertSleepEpochs(analyzed.epochs);

    _notifications.showSleepSummary(
      recoveryScore: analyzed.session.recoveryScore,
      durationHours: analyzed.session.durationMinutes / 60.0,
      deepPercent: analyzed.session.deepOfSleepPercentage.round(),
    );

    _emitLiveStatus();
    return analyzed.session;
  }

  /// Batch process an offline sleep session fetched from Polar Verity Sense internal flash memory.
  Future<SleepSession?> processOfflineExercise({
    required DateTime startTime,
    required PolarExerciseData exerciseData,
    String? customSessionId,
  }) async {
    if (exerciseData.samples.isEmpty) {
      debugPrint('[SleepEngine] Offline exercise has 0 samples');
      return null;
    }

    final sessionId = customSessionId ?? const Uuid().v4();
    final hrStats = await _database.getBaselineRestingHrStats(excludeSessionId: sessionId);
    final rmssdStats = await _database.get14DayBaselineRmssdStats(excludeSessionId: sessionId);
    _baselineRestingHr = hrStats.value;
    _baselineHrCount = hrStats.sampleCount;
    _baseline14DayRmssd = rmssdStats.value;
    _baselineRmssdCount = rmssdStats.sampleCount;

    final analyzed = analyzeOfflineSamples(
      sessionId: sessionId,
      startTime: startTime,
      exerciseData: exerciseData,
      priorBaselineRestingHr: _baselineRestingHr,
      priorHrSampleCount: _baselineHrCount,
      priorBaseline14DayRmssd: _baseline14DayRmssd,
      priorRmssdSampleCount: _baselineRmssdCount,
    );
    if (analyzed == null) return null;

    await _database.insertSleepSession(analyzed.session);
    await _database.insertSleepEpochs(analyzed.epochs);

    _notifications.showSleepSummary(
      recoveryScore: analyzed.session.recoveryScore,
      durationHours: analyzed.session.durationMinutes / 60.0,
      deepPercent: analyzed.session.deepOfSleepPercentage.round(),
    );

    debugPrint(
      '[SleepEngine] Successfully imported offline sleep (${analyzed.session.dataSource}, v${analyzed.session.algorithmVersion}): '
      '${analyzed.session.durationFormatted}, recovery: ${analyzed.session.recoveryScore}',
    );
    return analyzed.session;
  }

  /// Pure offline analysis pipeline separated for deterministic unit testing and batch imports.
  static ({SleepSession session, List<SleepEpoch> epochs})? analyzeOfflineSamples({
    required String sessionId,
    required DateTime startTime,
    required PolarExerciseData exerciseData,
    double priorBaselineRestingHr = 60.0,
    int priorHrSampleCount = 0,
    double priorBaseline14DayRmssd = 42.0,
    int priorRmssdSampleCount = 0,
  }) {
    if (exerciseData.samples.isEmpty) return null;

    final intervalSec = exerciseData.interval > 0 ? exerciseData.interval : 1;
    final samples = exerciseData.samples;

    // Determine whether samples are genuine PPI/RR intervals (ms, > 250) or BPM heart rate (<= 250)
    final nonZeroSamples = samples.where((s) => s > 0).take(100).toList();
    final avgVal = nonZeroSamples.isNotEmpty
        ? nonZeroSamples.reduce((a, b) => a + b) / nonZeroSamples.length
        : 60.0;
    final isRrIntervals = avgVal > 250;

    final samplesPerEpoch = (30 / intervalSec).round().clamp(1, 300);
    final inputs = <EpochStagingInput>[];

    int totalSamples = samples.length;
    int epochIndex = 0;

    for (int i = 0; i < totalSamples; i += samplesPerEpoch) {
      final chunk = samples.sublist(i, min(i + samplesPerEpoch, totalSamples));
      if (chunk.isEmpty) continue;

      final epochTime = startTime.add(Duration(seconds: epochIndex * 30));
      final validPpi = <int>[];
      final epochHrList = <double>[];

      if (isRrIntervals) {
        for (final ppi in chunk) {
          if (ppi >= 300 && ppi <= 2000) {
            validPpi.add(ppi);
          }
        }
        final cleanedPpi = HrvCalculator.cleanEctopicPpi(validPpi);
        for (final ppi in cleanedPpi) {
          epochHrList.add(60000.0 / ppi);
        }
      } else {
        for (final hr in chunk) {
          if (hr >= 30 && hr <= 220) {
            epochHrList.add(hr.toDouble());
          }
        }
      }

      if (epochHrList.isEmpty) {
        epochIndex++;
        continue;
      }

      final meanHr = epochHrList.reduce((a, b) => a + b) / epochHrList.length;
      final maxHr = epochHrList.reduce(max);
      final minHr = epochHrList.reduce(min);
      final hrRange = maxHr - minHr;

      double hrStd = 0.0;
      if (epochHrList.length > 1) {
        double sumSq = 0.0;
        for (final h in epochHrList) {
          final d = h - meanHr;
          sumSq += d * d;
        }
        hrStd = sqrt(sumSq / (epochHrList.length - 1));
      }

      // Artifact-resistant RMSSD only when genuine PPI/RR intervals are present
      final double rmssd = isRrIntervals
          ? HrvCalculator.calculateFilteredRmssd(validPpi)
          : 0.0;

      // Without ACC in offline exercise files, keep baseline surrogate minimal unless strong HR surge
      final double movementIndex = hrRange > 12.0 ? (hrRange / 100.0) : 0.005;

      inputs.add(EpochStagingInput(
        timestamp: epochTime,
        meanHr: meanHr,
        hrStd: hrStd,
        hrRange: hrRange,
        rmssd: rmssd,
        movementIndex: movementIndex,
      ));
      epochIndex++;
    }

    if (inputs.isEmpty) {
      debugPrint('[SleepEngine] No valid sleep epochs generated from offline exercise');
      return null;
    }

    final totalDurationSec = samples.length * intervalSec;
    final durationMinutes = max((totalDurationSec / 60).round(), (inputs.length * 0.5).round());
    final endTime = startTime.add(Duration(seconds: totalDurationSec));

    return _buildSessionFromInputs(
      sessionId: sessionId,
      startTime: startTime,
      endTime: endTime,
      durationMinutes: durationMinutes,
      inputs: inputs,
      dataSource: isRrIntervals
          ? SleepSession.sourceOfflinePpi
          : SleepSession.sourceOfflineHrOnly,
      priorBaselineRestingHr: priorBaselineRestingHr,
      priorHrSampleCount: priorHrSampleCount,
      priorBaseline14DayRmssd: priorBaseline14DayRmssd,
      priorRmssdSampleCount: priorRmssdSampleCount,
    );
  }

  /// Pure re-analysis pipeline for silently upgrading previously stored v1 sessions & epochs to v2 HMM staging.
  static ({SleepSession session, List<SleepEpoch> epochs})? reanalyzeStoredSession({
    required SleepSession existingSession,
    required List<SleepEpoch> existingEpochs,
    double priorBaselineRestingHr = 60.0,
    int priorHrSampleCount = 0,
    double priorBaseline14DayRmssd = 42.0,
    int priorRmssdSampleCount = 0,
  }) {
    if (existingEpochs.isEmpty) {
      return (
        session: existingSession.copyWith(
          algorithmVersion: SleepSession.currentAlgorithmVersion,
        ),
        epochs: existingEpochs,
      );
    }

    final inputs = existingEpochs
        .map((e) => EpochStagingInput(
              timestamp: e.timestamp,
              meanHr: e.meanHr,
              hrStd: e.hrStd,
              hrRange: e.hrRange,
              rmssd: existingSession.isHrOnlyOffline ? 0.0 : e.rmssd,
              movementIndex: e.movementIndex,
            ))
        .toList();

    return _buildSessionFromInputs(
      sessionId: existingSession.id,
      startTime: existingSession.startTime,
      endTime: existingSession.endTime,
      durationMinutes: max(existingSession.durationMinutes, (inputs.length * 0.5).round()),
      inputs: inputs,
      dataSource: existingSession.dataSource,
      priorBaselineRestingHr: priorBaselineRestingHr,
      priorHrSampleCount: priorHrSampleCount,
      priorBaseline14DayRmssd: priorBaseline14DayRmssd,
      priorRmssdSampleCount: priorRmssdSampleCount,
      syncedToHealth: existingSession.syncedToHealth,
    );
  }

  static ({SleepSession session, List<SleepEpoch> epochs}) _buildSessionFromInputs({
    required String sessionId,
    required DateTime startTime,
    required DateTime endTime,
    required int durationMinutes,
    required List<EpochStagingInput> inputs,
    required String dataSource,
    required double priorBaselineRestingHr,
    required int priorHrSampleCount,
    required double priorBaseline14DayRmssd,
    required int priorRmssdSampleCount,
    bool syncedToHealth = false,
  }) {
    final staged = SleepStagingModel.stageSessionV2(
      sessionId: sessionId,
      inputs: inputs,
      dataSource: dataSource,
      priorBaselineRestingHr: priorBaselineRestingHr,
      priorHrSampleCount: priorHrSampleCount,
      priorBaseline14DayRmssd: priorBaseline14DayRmssd,
      priorRmssdSampleCount: priorRmssdSampleCount,
    );

    int wakeCount = 0;
    int remCount = 0;
    int lightCount = 0;
    int deepCount = 0;
    final asleepRmssds = <double>[];

    for (final ep in staged.epochs) {
      switch (ep.stage) {
        case SleepStage.wake:
          wakeCount++;
          break;
        case SleepStage.rem:
          remCount++;
          if (ep.rmssd > 0) asleepRmssds.add(ep.rmssd);
          break;
        case SleepStage.light:
          lightCount++;
          if (ep.rmssd > 0) asleepRmssds.add(ep.rmssd);
          break;
        case SleepStage.deep:
          deepCount++;
          if (ep.rmssd > 0) asleepRmssds.add(ep.rmssd);
          break;
      }
    }

    final wakeMinutes = (wakeCount * 0.5).round();
    final remMinutes = (remCount * 0.5).round();
    final lightMinutes = (lightCount * 0.5).round();
    final deepMinutes = (deepCount * 0.5).round();
    final actualSleepMinutes = remMinutes + lightMinutes + deepMinutes;
    final effectiveDuration = max(durationMinutes, wakeMinutes + actualSleepMinutes);
    final sleepEfficiency = effectiveDuration > 0
        ? ((actualSleepMinutes / effectiveDuration) * 100.0).clamp(0.0, 100.0)
        : 0.0;
    final isNap = effectiveDuration < SleepSession.napThresholdMinutes;

    final isHrOnly = dataSource == SleepSession.sourceOfflineHrOnly;
    final allRmssds = staged.epochs.where((e) => e.rmssd > 0).map((e) => e.rmssd).toList();
    final rmssdPool = asleepRmssds.length >= 4 ? asleepRmssds : allRmssds;
    final avgRmssd = !isHrOnly && rmssdPool.isNotEmpty
        ? HrvCalculator.calculateTrimmedMean(rmssdPool)
        : 0.0;
    final hasHrvData = !isHrOnly && avgRmssd > 0;

    final recovery = RecoveryScoreCalculator.calculate(
      durationMinutes: actualSleepMinutes > 0 ? actualSleepMinutes : effectiveDuration,
      deepMinutes: deepMinutes,
      remMinutes: remMinutes,
      nightRmssd: avgRmssd,
      baseline14DayRmssd: priorBaseline14DayRmssd,
      hasHrvData: hasHrvData,
      sleepEfficiencyPct: sleepEfficiency,
      restingHr: staged.restingHr,
      baselineRestingHr: priorHrSampleCount > 0 ? priorBaselineRestingHr : null,
      nocturnalHrDip: staged.nocturnalHrDip,
      isNap: isNap,
    );

    final session = SleepSession(
      id: sessionId,
      startTime: startTime,
      endTime: endTime,
      durationMinutes: effectiveDuration,
      wakeMinutes: wakeMinutes,
      remMinutes: remMinutes,
      lightMinutes: lightMinutes,
      deepMinutes: deepMinutes,
      restingHr: staged.restingHr,
      avgRmssd: avgRmssd,
      recoveryScore: recovery.totalScore,
      syncedToHealth: syncedToHealth,
      dataSource: dataSource,
      sleepOnsetLatencyMin: staged.sleepOnsetLatencyMin,
      wasoMin: staged.wasoMin,
      algorithmVersion: SleepSession.currentAlgorithmVersion,
    );

    return (session: session, epochs: staged.epochs);
  }

  void _emitLiveStatus() {
    if (_statusController.isClosed) return;

    final elapsed = _sessionStartTime != null
        ? DateTime.now().difference(_sessionStartTime!)
        : Duration.zero;

    _statusController.add(LiveSleepStatus(
      isTracking: _isTracking,
      sessionId: _activeSessionId,
      elapsed: elapsed,
      currentHr: _latestHr,
      currentRmssd: _latestRmssd,
      currentStage: _latestStage,
      totalEpochs: _sessionInputs.length,
    ));
  }

  void dispose() {
    _accSub?.cancel();
    _accSub = null;
    _ppiSub?.cancel();
    _ppiSub = null;
    _statusTicker?.cancel();
    _statusTicker = null;
    _statusController.close();
  }
}
