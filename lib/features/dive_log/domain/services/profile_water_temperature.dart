import 'dart:math' as math;

import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/gas_use_window.dart'
    show kGasUseSurfaceDepthM;

/// Water temperature read from a dive's profile samples, in Celsius.
abstract final class ProfileWaterTemperature {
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

  /// How long after the diver first goes under the surface the sensor is
  /// still catching up: a thermistor lags the water by minutes, so the
  /// first readings can carry heat from the deck or the diver's wrist.
  static const int settleSeconds = 300;

  /// The temperature of the water the diver spent the dive in, in Celsius:
  /// the time-weighted median of the plausible readings taken underwater
  /// (deeper than [kGasUseSurfaceDepthM]), with the first [settleSeconds]
  /// underwater left out while the sensor settles. Null when no plausible
  /// reading was taken underwater.
  ///
  /// A computer logs temperature only now and then, so each reading holds
  /// until the next. The settle window is dropped for a dive too short to
  /// spend at least as long again underwater after it, so a few seconds of
  /// ascent never stand for the whole dive.
  ///
  /// It ranks the Warmest dive record: [minimumOf] is the right figure for
  /// the coldest, but where the water warms with depth (a hot layer, a
  /// spring, warm water below a halocline) the minimum is the moment at the
  /// surface, not the water the dive was spent in (issue #5579).
  static double? inWaterOf(List<DiveProfilePoint> points) {
    final ordered = [...points]
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
    final firstUnderwater = ordered
        .where((p) => p.depth > kGasUseSurfaceDepthM)
        .firstOrNull;
    if (firstUnderwater == null) return null;

    final settled = _secondsAtEachReading(
      ordered,
      from: firstUnderwater.timestamp + settleSeconds,
    );
    final settledSeconds = settled.values.fold(0, (a, b) => a + b);
    return _median(
      settledSeconds >= settleSeconds
          ? settled
          : _secondsAtEachReading(ordered, from: firstUnderwater.timestamp),
    );
  }

  /// The seconds spent underwater at each held reading over the intervals of
  /// [ordered] that lie after [from].
  static Map<double, int> _secondsAtEachReading(
    List<DiveProfilePoint> ordered, {
    required int from,
  }) {
    final secondsAt = <double, int>{};
    double? held;
    for (var i = 0; i < ordered.length - 1; i++) {
      final p = ordered[i];
      if (p.temperature case final t? when isPlausible(t)) held = t;
      final start = math.max(p.timestamp, from);
      final seconds = ordered[i + 1].timestamp - start;
      if (held == null || seconds <= 0) continue;
      if (p.depth <= kGasUseSurfaceDepthM) continue;
      secondsAt[held] = (secondsAt[held] ?? 0) + seconds;
    }
    return secondsAt;
  }

  /// The time-weighted median of [secondsAt], or null when it is empty.
  static double? _median(Map<double, int> secondsAt) {
    if (secondsAt.isEmpty) return null;
    final total = secondsAt.values.fold(0, (a, b) => a + b);
    final temps = secondsAt.keys.toList()..sort();
    var running = 0;
    for (final t in temps) {
      running += secondsAt[t]!;
      if (running * 2 >= total) return t;
    }
    return temps.last;
  }
}
