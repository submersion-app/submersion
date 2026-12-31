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

  /// The temperature [p] read in the water, or null: when it carries none, an
  /// implausible one, or was taken at the surface, where the sensor reads the
  /// air, the deck or the sun rather than the water.
  static double? _inWaterReading(DiveProfilePoint p) {
    final t = p.temperature;
    return t != null && p.depth > kGasUseSurfaceDepthM && isPlausible(t)
        ? t
        : null;
  }

  /// Whether [points] holds a plausible reading taken underwater, which is
  /// when [underwaterRangeOf] has an answer. Stops at the first one.
  static bool hasInWaterReading(List<DiveProfilePoint> points) =>
      points.any((p) => _inWaterReading(p) != null);

  /// The warmest, the coldest and the average of the plausible readings taken
  /// underwater (deeper than [kGasUseSurfaceDepthM]) in [points], in any
  /// order, or null when there is none.
  ///
  /// The average is over the time underwater, not over samples: each stretch
  /// between two readings counts at its own length, at the mean of its two
  /// ends, so a short drop at the end of a dive hardly moves it however
  /// densely it was sampled (issue #5273). Samples without a temperature are
  /// bridged, as many computers write one only every few samples. Time at the
  /// surface counts for nothing, so the interval between the halves of a
  /// combined dive leaves the average alone, and no stretch is bridged across
  /// it: underwater time before the first reading of a descent, or after its
  /// last, counts at that reading. Readings with no time to weigh take their
  /// plain mean.
  ///
  /// Unlike [inWaterOf] it keeps the first minutes: a warm upper layer the
  /// diver descended through is water, and belongs in the maximum. Unlike
  /// [minimumOf] its minimum leaves out the surface, as the other two do, so
  /// the three always describe the same readings.
  static ({double maximum, double minimum, double average})? underwaterRangeOf(
    List<DiveProfilePoint> points,
  ) {
    final ordered = [...points]
      ..sort((a, b) => a.timestamp.compareTo(b.timestamp));
    double? previousReading;
    double? maximum;
    double? minimum;
    var sum = 0.0;
    var count = 0;
    var weighted = 0.0;
    var weighedSeconds = 0;
    // Underwater since the previous reading, or since the descent began.
    var stretch = 0;
    void weigh(double celsius) {
      weighted += stretch * celsius;
      weighedSeconds += stretch;
      stretch = 0;
    }

    for (var i = 0; i < ordered.length; i++) {
      final p = ordered[i];
      if (p.depth <= kGasUseSurfaceDepthM) {
        if (previousReading != null) weigh(previousReading);
        previousReading = null;
        stretch = 0;
        continue;
      }
      if (i > 0 && ordered[i - 1].depth > kGasUseSurfaceDepthM) {
        stretch += p.timestamp - ordered[i - 1].timestamp;
      }
      final reading = _inWaterReading(p);
      if (reading == null) continue;
      weigh(
        previousReading == null ? reading : (previousReading + reading) / 2,
      );
      maximum = maximum == null ? reading : math.max(maximum, reading);
      minimum = minimum == null ? reading : math.min(minimum, reading);
      sum += reading;
      count++;
      previousReading = reading;
    }
    if (previousReading != null) weigh(previousReading);
    if (maximum == null || minimum == null) return null;
    return (
      maximum: maximum,
      minimum: minimum,
      average: weighedSeconds > 0 ? weighted / weighedSeconds : sum / count,
    );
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

    final settled = _secondsAtEachReading(ordered, skip: settleSeconds);
    final settledSeconds = settled.values.fold(0, (a, b) => a + b);
    return _median(
      settledSeconds >= settleSeconds
          ? settled
          : _secondsAtEachReading(ordered, skip: 0),
    );
  }

  /// The seconds spent underwater at each held reading of [ordered], with
  /// the first [skip] seconds underwater left out. Only underwater time
  /// counts towards [skip], so a surface interval between descents does not
  /// use up the settle window.
  static Map<double, int> _secondsAtEachReading(
    List<DiveProfilePoint> ordered, {
    required int skip,
  }) {
    final secondsAt = <double, int>{};
    double? held;
    var underwater = 0;
    for (var i = 0; i < ordered.length - 1; i++) {
      final p = ordered[i];
      // A reading at the surface is air or deck, not the water: it never
      // stands for the time underwater after it.
      if (p.depth <= kGasUseSurfaceDepthM) continue;
      if (p.temperature case final t? when isPlausible(t)) held = t;
      final seconds = ordered[i + 1].timestamp - p.timestamp;
      if (seconds <= 0) continue;
      final skipped = math.min(seconds, math.max(0, skip - underwater));
      underwater += seconds;
      final counted = seconds - skipped;
      if (held == null || counted <= 0) continue;
      secondsAt[held] = (secondsAt[held] ?? 0) + counted;
    }
    return secondsAt;
  }

  /// The time-weighted median of [secondsAt], or null when it is empty.
  static double? _median(Map<double, int> secondsAt) {
    if (secondsAt.isEmpty) return null;
    final total = secondsAt.values.fold(0, (a, b) => a + b);
    final temps = secondsAt.keys.toList()..sort();
    // The running total reaches the whole by the last reading, so the walk
    // stops at the latest there and that one needs no check of its own.
    var running = 0;
    for (final t in temps.take(temps.length - 1)) {
      running += secondsAt[t]!;
      if (running * 2 >= total) return t;
    }
    return temps.last;
  }
}
