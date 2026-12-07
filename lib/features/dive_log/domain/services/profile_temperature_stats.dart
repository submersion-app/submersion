import 'dart:math' as math;

import 'package:submersion/features/dive_log/domain/entities/dive.dart';

/// Water temperature read from a dive's profile samples, in Celsius.
abstract final class ProfileTemperatureStats {
  /// Whether a sample temperature, in Celsius, is believable as water.
  ///
  /// The band every temperature path applies (the v36 water_temp backfill,
  /// the UDDF import checks, the repository's profile minimum): a computer
  /// with no thermistor, or a transmitter standing in for one, reports a
  /// sentinel such as -128, and `isFinite` covers a decoder's NaN/infinity.
  static bool isPlausible(double celsius) =>
      celsius.isFinite && celsius >= -2 && celsius <= 40;

  /// The coldest plausible reading in [points] (see [isPlausible]; the rest
  /// are left out), or null when there is none. It is what an import stores
  /// as the dive's water temperature when its computer records no minimum of
  /// its own, so it stands in for a dive that stores none (issue #5273).
  static double? minimumOf(List<DiveProfilePoint> points) {
    double? minimum;
    for (final p in points) {
      if (p.temperature case final t? when isPlausible(t)) {
        minimum = minimum == null ? t : math.min(minimum, t);
      }
    }
    return minimum;
  }
}
