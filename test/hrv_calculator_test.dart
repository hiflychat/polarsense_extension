import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:polarsense_extension/features/sleep/hrv_calculator.dart';

void main() {
  group('HrvCalculator Mathematical Tests', () {
    test('calculateRmssd calculates correct RMSSD for known intervals', () {
      // Intervals: [800, 850, 820, 860]
      // Successive diffs: +50, -30, +40
      // Squared diffs: 2500, 900, 1600 -> sum = 5000
      // N = 4, pairs = 3 -> mean squared = 5000 / 3 = 1666.6667
      // sqrt(1666.6667) = 40.8248...
      final ppiList = [800, 850, 820, 860];
      final rmssd = HrvCalculator.calculateRmssd(ppiList);
      expect(rmssd, closeTo(40.8248, 0.001));
    });

    test('calculateMeanHr calculates correct BPM', () {
      // 1000ms PPI -> 60 bpm
      expect(HrvCalculator.calculateMeanHr([1000, 1000]), closeTo(60.0, 0.01));
      // 750ms PPI -> 80 bpm
      expect(HrvCalculator.calculateMeanHr([750, 750]), closeTo(80.0, 0.01));
      // Empty list returns 0.0
      expect(HrvCalculator.calculateMeanHr([]), 0.0);
    });

    test('isValidPpi discards blockerBit and outliers outside [300, 2000] ms', () {
      // Blocker bit true -> must discard
      expect(HrvCalculator.isValidPpi(ppiMs: 800, blockerBit: true), isFalse);

      // Too fast (< 300ms, > 200 bpm) -> discard
      expect(HrvCalculator.isValidPpi(ppiMs: 250, blockerBit: false), isFalse);

      // Too slow (> 2000ms, < 30 bpm) -> discard
      expect(HrvCalculator.isValidPpi(ppiMs: 2100, blockerBit: false), isFalse);

      // Normal physiological PPI -> valid
      expect(HrvCalculator.isValidPpi(ppiMs: 850, blockerBit: false), isTrue);
      expect(HrvCalculator.isValidPpi(ppiMs: 300, blockerBit: false), isTrue);
      expect(HrvCalculator.isValidPpi(ppiMs: 2000, blockerBit: false), isTrue);
    });

    test('calculateFilteredRmssd rejects PPG dropout ectopic spikes', () {
      // Clean ~40ms RMSSD sequence around 950ms with 2 dropped-beat spikes (1650ms, 480ms)
      final clean = <int>[];
      for (int i = 0; i < 30; i++) {
        clean.add(950 + (i.isEven ? 20 : -20));
      }
      final noisy = List<int>.from(clean);
      noisy[10] = 1650; // Missed optical beat artifact
      noisy[20] = 480;  // Double-triggered artifact

      final rawRmssd = HrvCalculator.calculateRmssd(noisy);
      final filteredRmssd = HrvCalculator.calculateFilteredRmssd(noisy);
      final cleanRmssd = HrvCalculator.calculateRmssd(clean);

      expect(rawRmssd, greaterThan(150.0)); // Raw RMSSD explodes from artifacts
      expect(filteredRmssd, closeTo(cleanRmssd, 4.0)); // Filtered stays accurate
    });

    test('calculateTrimmedMean resists extreme outlier epochs', () {
      final values = [
        ...List.filled(18, 45.0),
        220.0, // Outlier spike
        5.0,   // Outlier drop
      ];
      expect(HrvCalculator.calculateTrimmedMean(values), closeTo(45.0, 0.1));
    });
  });
}
