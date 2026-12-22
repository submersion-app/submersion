/// How one cylinder's logged pressure drop spread over the time it was
/// breathed (issue #5308).
///
/// A dive's gas used and RMV come from the cylinder's start and end
/// pressures. Every breakdown of them (segments, phases, the profile's
/// consumption curve, a selected range) splits that one drop, so the parts
/// add up to the whole wherever the dive is shown:
///
/// - Where a transmitter series has readings, it says when the gas went.
/// - Where it has none (a series that stops early, or no transmitter), the
///   rest of the drop goes by time and ambient pressure: a diver breathing
///   steadily uses gas in proportion to both.
///
/// A series that covers the dive is scaled to the logged drop, so one that
/// ends a few bar off the gauge still shapes the split without changing the
/// total.
/// Pure: no Flutter, no database.
library;

import 'dart:math' as math;

import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/core/profile/tank_pressure_glitches.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/tank_usage_range.dart';

/// Below this share of its cylinder's breathing time, a transmitter series
/// covers only part of the dive: the card says so, since the readings past
/// its end say nothing (issue #5308).
const double kPartialSeriesCoverage = 0.9;

/// One cylinder's [totalDrop] laid out over the dive's seconds.
class CylinderDrawdown {
  /// Pressure in bar when the cylinder was first breathed.
  final double startBar;

  /// Pressure in bar after it was last breathed, never above [startBar].
  final double endBar;

  /// The periods the cylinder was breathed, in time order.
  final List<TankUsageWindow> windows;

  /// The share of [windows]' time a transmitter series had readings for:
  /// 0 without one, 1 when it covers every breathing second.
  final double seriesCoverage;

  /// Knot times, ascending, and the drop in bar reached at each.
  final List<int> _times;
  final List<double> _drops;

  const CylinderDrawdown._({
    required this.startBar,
    required this.endBar,
    required this.windows,
    required this.seriesCoverage,
    required List<int> times,
    required List<double> drops,
  }) : _times = times,
       _drops = drops;

  /// The gas drawn over the dive, in bar.
  double get totalDrop => startBar - endBar;

  /// Whether a transmitter series covers only part of the breathing time.
  bool get partialSeries =>
      seriesCoverage > 0 && seriesCoverage < kPartialSeriesCoverage;

  /// The drop in bar reached by [t]: none before the cylinder was breathed,
  /// all of it after.
  double dropAt(num t) {
    if (_times.isEmpty || t <= _times.first) return 0;
    if (t >= _times.last) return _drops.last;
    var lo = 0;
    var hi = _times.length - 1;
    while (hi - lo > 1) {
      final mid = (lo + hi) >> 1;
      if (_times[mid] <= t) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    final span = _times[hi] - _times[lo];
    if (span <= 0) return _drops[hi];
    return _drops[lo] + (_drops[hi] - _drops[lo]) * (t - _times[lo]) / span;
  }

  /// The drop in bar from [from] to [to].
  double dropBetween(num from, num to) => dropAt(to) - dropAt(from);

  /// The cylinder's pressure in bar at [t].
  double pressureAt(num t) => startBar - dropAt(t);

  /// Seconds from [from] to [to] the cylinder was breathed.
  int breathedSecondsBetween(int from, int to) =>
      windows.within(from, to).breathedSeconds;
}

/// [startBar] to [endBar] laid out over [windows], the cylinder's breathing
/// periods (its usage windows less any surface time), shaped by [series]
/// where it has readings. Null with no breathing time.
///
/// [profile] gives the depth, and so the ambient pressure, a minute of
/// breathing counts at. A rise from [startBar] to [endBar] is no gas used.
CylinderDrawdown? cylinderDrawdown({
  required double startBar,
  required double endBar,
  required List<TankUsageWindow> windows,
  required List<DiveProfilePoint> profile,
  required DiveEnvironment environment,
  List<TankPressurePoint>? series,
}) {
  final breathing = [
    for (final w in windows)
      if (w.end > w.start) w,
  ];
  if (breathing.isEmpty) return null;
  final end = endBar < startBar ? endBar : startBar;
  final total = startBar - end;

  final readings = _cleanSeries(series);
  final depth = _DepthLookup(profile);
  final seriesFirst = readings.isEmpty ? null : readings.first.t;
  final seriesLast = readings.isEmpty ? null : readings.last.t;

  // Every stretch between two neighbouring sample times inside a window.
  final pieces = <_Piece>[];
  for (final w in breathing) {
    final cuts = <int>{w.start, w.end};
    for (final p in profile) {
      if (p.timestamp > w.start && p.timestamp < w.end) cuts.add(p.timestamp);
    }
    for (final r in readings) {
      if (r.t > w.start && r.t < w.end) cuts.add(r.t);
    }
    final sorted = cuts.toList()..sort();
    for (var i = 0; i + 1 < sorted.length; i++) {
      final a = sorted[i];
      final b = sorted[i + 1];
      final ambient = environment.pressureAtDepth(
        (depth.at(a) + depth.at(b)) / 2,
      );
      final covered =
          seriesFirst != null && a >= seriesFirst && b <= seriesLast!;
      final seriesDrop = covered
          ? _barAt(readings, a)! - _barAt(readings, b)!
          : 0.0;
      pieces.add(
        _Piece(
          start: a,
          end: b,
          exposure: (b - a) * ambient,
          covered: covered,
          seriesDrop: seriesDrop > 0 ? seriesDrop : 0,
        ),
      );
    }
  }

  final breathedSeconds = breathing.breathedSeconds;
  final coveredSeconds = pieces
      .where((p) => p.covered)
      .fold(0, (sum, p) => sum + p.end - p.start);
  final coveredExposure = pieces
      .where((p) => p.covered)
      .fold(0.0, (sum, p) => sum + p.exposure);
  final uncoveredExposure = pieces
      .where((p) => !p.covered)
      .fold(0.0, (sum, p) => sum + p.exposure);
  final coveredDrop = pieces.fold(0.0, (sum, p) => sum + p.seriesDrop);
  // A series that shows no fall (a flat or lost transmitter) says nothing
  // about when the gas went (issue #3373).
  final useSeries = coveredDrop > 0 && coveredExposure > 0;
  final coverage = useSeries ? coveredSeconds / breathedSeconds : 0.0;
  final List<double> weights;
  if (!useSeries) {
    weights = [for (final p in pieces) p.exposure];
  } else if (coverage >= kPartialSeriesCoverage || uncoveredExposure <= 0) {
    // A series that covers the dive shapes all of it; the few seconds it
    // misses at the edges go at its own rate, and the whole is scaled to
    // the logged drop, so a last reading a few bar off the gauge moves no
    // gas into them.
    final rate = coveredDrop / coveredExposure;
    weights = [
      for (final p in pieces) p.covered ? p.seriesDrop : rate * p.exposure,
    ];
  } else {
    // A series that stopped part way (#5308 example A) says what went while
    // it read; the rest of the logged drop went in the time it did not, by
    // time and depth. Only a series that fell further than the gauge says
    // is scaled down, with nothing left for the rest.
    final remainder = math.max(0.0, total - coveredDrop);
    weights = [
      for (final p in pieces)
        p.covered ? p.seriesDrop : remainder * p.exposure / uncoveredExposure,
    ];
  }
  final weightSum = weights.fold(0.0, (sum, w) => sum + w);

  final times = <int>[];
  final drops = <double>[];
  var reached = 0.0;
  for (var i = 0; i < pieces.length; i++) {
    final piece = pieces[i];
    if (times.isEmpty || times.last != piece.start) {
      times.add(piece.start);
      drops.add(reached);
    }
    if (weightSum > 0) reached += total * weights[i] / weightSum;
    times.add(piece.end);
    drops.add(reached);
  }
  if (drops.isNotEmpty) drops[drops.length - 1] = total;

  return CylinderDrawdown._(
    startBar: startBar,
    endBar: end,
    windows: breathing,
    seriesCoverage: coverage,
    times: times,
    drops: drops,
  );
}

class _Piece {
  final int start;
  final int end;
  final double exposure;
  final bool covered;
  final double seriesDrop;

  const _Piece({
    required this.start,
    required this.end,
    required this.exposure,
    required this.covered,
    required this.seriesDrop,
  });
}

/// [series] in time order without the glitches a transmitter logs when it
/// loses its signal (issue #2441).
List<PressureReading> _cleanSeries(List<TankPressurePoint>? series) {
  if (series == null || series.length < 2) return const [];
  return [
    for (final r in withoutPressureGlitches(
      readingsInTimeOrder([
        for (final p in series) (t: p.timestamp, bar: p.pressure),
      ]),
    ))
      if (r.bar >= kPressureGlitchNearZeroBar) r,
  ];
}

/// [readings] at [t], linear between samples; null outside them.
double? _barAt(List<PressureReading> readings, int t) {
  if (readings.isEmpty || t < readings.first.t || t > readings.last.t) {
    return null;
  }
  var lo = 0;
  var hi = readings.length - 1;
  while (hi - lo > 1) {
    final mid = (lo + hi) >> 1;
    if (readings[mid].t <= t) {
      lo = mid;
    } else {
      hi = mid;
    }
  }
  final a = readings[lo];
  final b = readings[hi];
  if (b.t == a.t || t <= a.t) return a.bar;
  if (t >= b.t) return b.bar;
  return a.bar + (b.bar - a.bar) * (t - a.t) / (b.t - a.t);
}

/// Depth at any second of a profile, linear between samples, held flat
/// beyond its ends.
class _DepthLookup {
  final List<int> _times;
  final List<double> _depths;

  _DepthLookup(List<DiveProfilePoint> profile)
    : _times = [for (final p in profile) p.timestamp],
      _depths = [for (final p in profile) p.depth];

  double at(int t) {
    if (_times.isEmpty) return 0;
    if (t <= _times.first) return _depths.first;
    if (t >= _times.last) return _depths.last;
    var lo = 0;
    var hi = _times.length - 1;
    while (hi - lo > 1) {
      final mid = (lo + hi) >> 1;
      if (_times[mid] <= t) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    final span = _times[hi] - _times[lo];
    if (span <= 0) return _depths[hi];
    return _depths[lo] + (_depths[hi] - _depths[lo]) * (t - _times[lo]) / span;
  }
}
