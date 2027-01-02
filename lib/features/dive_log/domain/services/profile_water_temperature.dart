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

  /// The warmest, the coldest and the average temperature of the water in
  /// [points], in any order, from the plausible readings taken underwater
  /// (deeper than [kGasUseSurfaceDepthM]), or null when there is none.
  ///
  /// The average is over the time underwater, not over samples, so a short
  /// drop at the end of a dive hardly moves it however densely it was sampled
  /// (issue #5273). A sample without a temperature holds the reading before
  /// it: many profiles store one only when it changed (issue #5585).
  /// Underwater time before the first reading of a descent counts at that
  /// reading. Readings with no time to weigh take their plain mean.
  ///
  /// Time at the surface counts for nothing and no reading is held across it,
  /// so the interval between the halves of a combined dive leaves the average
  /// alone. Neither does a gap in the recording (see [_maxSampleGapFactor]):
  /// a combined dive has surface samples in one computer's series only.
  ///
  /// The first [settleSeconds] underwater are left out, as [inWaterOf] leaves
  /// them out and with the same exception for a short dive: until then the
  /// sensor can read the deck or the winter air. A warm upper layer still
  /// counts, from the ascent through it.
  ///
  /// Unlike [minimumOf] its minimum leaves out the surface, as the other two
  /// do, so the three always describe the same readings.
  static ({double maximum, double minimum, double average})? underwaterRangeOf(
    List<DiveProfilePoint> points,
  ) {
    final moments = _momentsOf(points);
    final seconds = _secondsUnderwaterAfter(moments);
    final held = _heldPerDescent(moments, seconds);
    final settled = _rangeOf(moments, held, seconds, skip: settleSeconds);
    return settled != null && settled.seconds >= settleSeconds
        ? settled.range
        : _rangeOf(moments, held, seconds, skip: 0)?.range;
  }

  /// How many times its own mean sample interval a recording may skip before
  /// the skip counts as a gap in it rather than time underwater, as
  /// `maxSampleGapFactor` has it for the time at depth. A skip of up to
  /// [_minSampleGapSeconds] never does.
  static const int _maxSampleGapFactor = 4;
  static const int _minSampleGapSeconds = 60;

  /// [points] in time order, with the samples of one second put together so
  /// that their order among themselves, which nothing defines, changes no
  /// result.
  static List<_Moment> _momentsOf(List<DiveProfilePoint> points) {
    final bySecond = <int, List<DiveProfilePoint>>{};
    for (final p in points) {
      (bySecond[p.timestamp] ??= []).add(p);
    }
    return [
      for (final second in bySecond.keys.toList()..sort())
        (
          second: second,
          surface: bySecond[second]!.any(
            (p) => p.depth <= kGasUseSurfaceDepthM,
          ),
          underwater: bySecond[second]!.any(
            (p) => p.depth > kGasUseSurfaceDepthM,
          ),
          readings: [for (final p in bySecond[second]!) ?_inWaterReading(p)]
            ..sort(),
        ),
    ];
  }

  /// For each of [moments], the seconds to the next one when the diver
  /// stayed underwater between the two, else null: from the surface, before
  /// surfacing, before a gap in the recording and at the end.
  static List<int?> _secondsUnderwaterAfter(List<_Moment> moments) {
    if (moments.isEmpty) return const [];
    final span = moments.last.second - moments.first.second;
    final longest = math.max(
      _minSampleGapSeconds,
      _maxSampleGapFactor * span / math.max(1, moments.length - 1),
    );
    int? after(int i) {
      if (i + 1 >= moments.length) return null;
      if (moments[i].surface || !moments[i + 1].underwater) return null;
      final seconds = moments[i + 1].second - moments[i].second;
      return seconds <= longest ? seconds : null;
    }

    return [for (var i = 0; i < moments.length; i++) after(i)];
  }

  /// The water temperature that stood at each of [moments]: the mean of its
  /// own readings, else the one before it, else the first one after it,
  /// within one descent (as [secondsAfter] separates them). Null at the
  /// surface and in a descent without any reading.
  static List<double?> _heldPerDescent(
    List<_Moment> moments,
    List<int?> secondsAfter,
  ) {
    final held = [
      for (final m in moments) m.readings.isEmpty ? null : _meanOf(m.readings),
    ];
    for (var i = 1; i < held.length; i++) {
      if (secondsAfter[i - 1] != null) held[i] ??= held[i - 1];
    }
    for (var i = held.length - 2; i >= 0; i--) {
      if (secondsAfter[i] != null) held[i] ??= held[i + 1];
    }
    return held;
  }

  static double _meanOf(List<double> temps) =>
      temps.reduce((a, b) => a + b) / temps.length;

  /// The range of [moments] with the first [skip] seconds underwater left
  /// out, and the seconds it was weighed over. The time goes to [held], the
  /// maximum and the minimum to each reading. Null when nothing is left.
  static ({
    ({double maximum, double minimum, double average}) range,
    int seconds,
  })?
  _rangeOf(
    List<_Moment> moments,
    List<double?> held,
    List<int?> secondsAfter, {
    required int skip,
  }) {
    final temps = <double>[];
    var weighted = 0.0;
    var weighedSeconds = 0;
    var underwater = 0;
    for (var i = 0; i < moments.length; i++) {
      final start = underwater;
      underwater += secondsAfter[i] ?? 0;
      final t = held[i];
      // Wholly inside the settle window, or nothing known about it.
      if (t == null || (start < skip && underwater <= skip)) continue;
      final counted = underwater - math.max<int>(start, skip);
      weighted += counted * t;
      weighedSeconds += counted;
      final own = moments[i].readings;
      temps.addAll(own.isEmpty ? [t] : own);
    }
    if (temps.isEmpty) return null;
    return (
      range: (
        maximum: temps.reduce(math.max),
        minimum: temps.reduce(math.min),
        average: weighedSeconds > 0
            ? weighted / weighedSeconds
            : _meanOf(temps),
      ),
      seconds: weighedSeconds,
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

/// The samples of one second of a profile: whether any was at the surface,
/// whether any was underwater, and the readings taken underwater, coldest
/// first.
typedef _Moment = ({
  int second,
  bool surface,
  bool underwater,
  List<double> readings,
});
