import 'dart:math';

class HrvCalculator {
  /// Computes RMSSD (Root Mean Square of Successive Differences) in ms
  /// RMSSD = sqrt( 1 / (M-1) * sum((PPI[k+1] - PPI[k])^2) )
  static double calculateRmssd(List<int> validPpiMs) {
    if (validPpiMs.length < 2) return 0.0;

    double sumSquaredDiffs = 0.0;
    int count = validPpiMs.length - 1;

    for (int i = 0; i < count; i++) {
      final diff = validPpiMs[i + 1] - validPpiMs[i];
      sumSquaredDiffs += diff * diff;
    }

    return sqrt(sumSquaredDiffs / count);
  }

  /// Malik / Quotient ectopic beat & PPG dropout artifact cleaner.
  /// Discards isolated beats deviating by more than [maxRelativeDeviation] (default 22%)
  /// from the epoch median PPI so dropped beats cannot explode epoch RMSSD.
  static List<int> cleanEctopicPpi(
    List<int> rawPpiMs, {
    double maxRelativeDeviation = 0.22,
  }) {
    final physiological = rawPpiMs.where((p) => p >= 300 && p <= 2000).toList();
    if (physiological.length < 5) return physiological;

    final sorted = List<int>.from(physiological)..sort();
    final median = sorted[sorted.length ~/ 2].toDouble();
    if (median <= 0) return physiological;

    final lower = median * (1.0 - maxRelativeDeviation);
    final upper = median * (1.0 + maxRelativeDeviation);

    final cleaned = <int>[];
    for (final ppi in physiological) {
      if (ppi >= lower && ppi <= upper) {
        cleaned.add(ppi);
      }
    }
    return cleaned.length >= 2 ? cleaned : physiological;
  }

  /// Artifact-resistant RMSSD calculation combining Malik median cleaning and
  /// pairwise successive-jump gating (skips pairs jumping > 25% or > 250ms).
  static double calculateFilteredRmssd(
    List<int> rawPpiMs, {
    double maxRelativeDeviation = 0.22,
    double maxJumpRatio = 0.25,
    int maxJumpMs = 250,
  }) {
    final cleaned = cleanEctopicPpi(
      rawPpiMs,
      maxRelativeDeviation: maxRelativeDeviation,
    );
    if (cleaned.length < 2) return 0.0;

    final sorted = List<int>.from(cleaned)..sort();
    final median = sorted[sorted.length ~/ 2].toDouble();
    final maxAllowedJump = max(maxJumpMs.toDouble(), median * maxJumpRatio);

    double sumSquaredDiffs = 0.0;
    int validPairs = 0;

    for (int i = 0; i < cleaned.length - 1; i++) {
      final diff = (cleaned[i + 1] - cleaned[i]).abs().toDouble();
      if (diff <= maxAllowedJump) {
        sumSquaredDiffs += diff * diff;
        validPairs++;
      }
    }

    if (validPairs == 0) return 0.0;
    return sqrt(sumSquaredDiffs / validPairs);
  }

  /// Computes SDNN (Standard Deviation of NN/PPI intervals) in ms
  static double calculateSdnn(List<int> validPpiMs) {
    if (validPpiMs.length < 2) return 0.0;

    final mean = validPpiMs.reduce((a, b) => a + b) / validPpiMs.length;
    double sumVariance = 0.0;

    for (final ppi in validPpiMs) {
      final diff = ppi - mean;
      sumVariance += diff * diff;
    }

    return sqrt(sumVariance / (validPpiMs.length - 1));
  }

  /// Computes Mean Heart Rate in BPM from PPI sequence
  static double calculateMeanHr(List<int> validPpiMs) {
    if (validPpiMs.isEmpty) return 0.0;
    final meanPpi = validPpiMs.reduce((a, b) => a + b) / validPpiMs.length;
    if (meanPpi <= 0) return 0.0;
    return 60000.0 / meanPpi;
  }

  /// Robust trimmed mean (drops top & bottom [trimFraction], default 5%) for overnight HRV aggregation.
  static double calculateTrimmedMean(
    List<double> values, {
    double trimFraction = 0.05,
  }) {
    final valid = values.where((v) => v.isFinite && v > 0).toList();
    if (valid.isEmpty) return 0.0;
    valid.sort();
    final trimCount = (valid.length * trimFraction).floor();
    if (valid.length <= trimCount * 2) {
      return valid.reduce((a, b) => a + b) / valid.length;
    }
    final slice = valid.sublist(trimCount, valid.length - trimCount);
    return slice.reduce((a, b) => a + b) / slice.length;
  }

  /// Natural logarithm of RMSSD (log-normal autonomic recovery index).
  static double lnRmssd(double rmssd) {
    if (rmssd <= 1.0) return 0.0;
    return log(rmssd);
  }

  /// Validates and cleans raw PPI samples according to the spec:
  /// Discard if blockerBit is true or if PPI < 300ms or PPI > 2000ms
  static bool isValidPpi({required int ppiMs, required bool blockerBit}) {
    if (blockerBit) return false;
    if (ppiMs < 300 || ppiMs > 2000) return false;
    return true;
  }
}
