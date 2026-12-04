import 'dart:math' as math;

import 'package:submersion/features/dive_log/domain/entities/dive.dart';

/// The average and warmest water temperature a dive's profile recorded, in
/// Celsius. A dive's stored water temperature is the minimum its computer
/// logged, so these sit beside it rather than replacing it (issue #5273).
class ProfileTemperatureStats {
  const ProfileTemperatureStats({
    required this.minimum,
    required this.average,
    required this.maximum,
  });

  /// The coldest reading: what an import stores as the dive's water
  /// temperature when its computer records no minimum of its own.
  final double minimum;

  /// The temperature over the dive's time, each stretch between two readings
  /// counted for as long as it lasted.
  final double average;

  /// The warmest reading.
  final double maximum;

  /// Stats over [points], in any order, or null when no point carries a
  /// temperature. A source's series is not always in timestamp order, so
  /// the readings are put in time order before the stretches are weighed.
  ///
  /// Many computers write a temperature only every few samples, so points
  /// without one are skipped and the readings either side bridge the gap. A
  /// plain mean of the readings would let a stretch that was sampled densely
  /// outweigh a longer one that was not; each stretch between two readings
  /// counts instead at its own length, at the mean of its two ends. Readings
  /// that all share one timestamp have no length to weigh, so they take
  /// their plain mean.
  static ProfileTemperatureStats? fromProfile(List<DiveProfilePoint> points) {
    final readings = [
      for (final p in points)
        if (p.temperature != null)
          (seconds: p.timestamp, celsius: p.temperature!),
    ]..sort((a, b) => a.seconds.compareTo(b.seconds));
    if (readings.isEmpty) return null;

    var minimum = readings.first.celsius;
    var maximum = readings.first.celsius;
    var sum = readings.first.celsius;
    var weighted = 0.0;
    var span = 0;
    for (var i = 1; i < readings.length; i++) {
      final prev = readings[i - 1];
      final cur = readings[i];
      minimum = math.min(minimum, cur.celsius);
      maximum = math.max(maximum, cur.celsius);
      sum += cur.celsius;
      final dt = cur.seconds - prev.seconds;
      if (dt == 0) continue;
      weighted += dt * (prev.celsius + cur.celsius) / 2;
      span += dt;
    }
    return ProfileTemperatureStats(
      minimum: minimum,
      average: span > 0 ? weighted / span : sum / readings.length,
      maximum: maximum,
    );
  }
}
