import 'dart:math' as math;
import 'dart:typed_data';

import '../models/vault_models.dart';

/// Statistical randomness analyzer for plausible deniability verification.
class EntropyAnalyzer {
  const EntropyAnalyzer._();

  /// Computes exact Shannon entropy (bits/byte), Pearson Chi-Square statistic
  /// across 256 byte values (`df = 255`), and byte histogram over [data].
  static EntropyReport analyze(Uint8List data) {
    final histogram = List<int>.filled(256, 0);
    if (data.isEmpty) {
      return EntropyReport(
        shannonBitsPerByte: 0.0,
        chiSquareStatistic: 0.0,
        sampleByteCount: 0,
        histogram: List<int>.unmodifiable(histogram),
        minByteCount: 0,
        maxByteCount: 0,
      );
    }

    for (var i = 0; i < data.length; i++) {
      histogram[data[i]]++;
    }

    final n = data.length.toDouble();
    final expected = n / 256.0;

    var entropy = 0.0;
    var chiSquare = 0.0;
    var minCount = histogram[0];
    var maxCount = histogram[0];

    for (var i = 0; i < 256; i++) {
      final count = histogram[i];
      if (count < minCount) {
        minCount = count;
      }
      if (count > maxCount) {
        maxCount = count;
      }
      if (count > 0) {
        final probability = count / n;
        entropy -= probability * (math.log(probability) / math.ln2);
      }
      final diff = count - expected;
      chiSquare += (diff * diff) / expected;
    }

    return EntropyReport(
      shannonBitsPerByte: entropy,
      chiSquareStatistic: chiSquare,
      sampleByteCount: data.length,
      histogram: List<int>.unmodifiable(histogram),
      minByteCount: minCount,
      maxByteCount: maxCount,
    );
  }

  /// Aggregates the 256-bin byte histogram into [bucketCount] normalized
  /// `[0.0..1.0]` bucket heights for UI histogram rendering.
  static List<double> normalizeBuckets(
    EntropyReport report, {
    int bucketCount = 32,
  }) {
    if (bucketCount < 1) {
      throw ArgumentError.value(bucketCount, 'bucketCount', 'Must be >= 1');
    }

    final sums = List<int>.filled(bucketCount, 0);
    var maxSum = 0;

    for (var b = 0; b < bucketCount; b++) {
      final start = (b * 256) ~/ bucketCount;
      final end = ((b + 1) * 256) ~/ bucketCount;
      var sum = 0;
      for (var i = start; i < end && i < report.histogram.length; i++) {
        sum += report.histogram[i];
      }
      sums[b] = sum;
      if (sum > maxSum) {
        maxSum = sum;
      }
    }

    if (maxSum == 0) {
      return List<double>.filled(bucketCount, 0.0, growable: false);
    }

    return List<double>.generate(
      bucketCount,
      (index) => (sums[index] / maxSum).clamp(0.0, 1.0),
      growable: false,
    );
  }
}
