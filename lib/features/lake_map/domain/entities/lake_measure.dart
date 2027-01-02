import 'dart:math' as math;

import 'package:equatable/equatable.dart';

import 'package:submersion/core/utils/geo_math.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_spot.dart';

/// The points of a measurement over a lake's terrain (issue #6221), in the
/// order they were set.
class LakeMeasure extends Equatable {
  const LakeMeasure(this.points);

  final List<LakeSpot> points;

  LakeMeasure copyWith({List<LakeSpot>? points}) =>
      LakeMeasure(points ?? this.points);

  LakeMeasure add(LakeSpot point) => LakeMeasure([...points, point]);

  /// The point at [index] put at [point].
  LakeMeasure move(int index, LakeSpot point) => LakeMeasure([
    for (final (i, p) in points.indexed) i == index ? point : p,
  ]);

  LakeMeasure removeAt(int index) => LakeMeasure([
    for (final (i, p) in points.indexed)
      if (i != index) p,
  ]);

  LakeMeasure removeLast() =>
      points.isEmpty ? this : LakeMeasure(points.sublist(0, points.length - 1));

  /// The heading from each point to the next, degrees from true north; null
  /// between two points on the same place, which has none.
  List<double?> get headings => [
    for (var i = 1; i < points.length; i++) _heading(points[i - 1], points[i]),
  ];

  static double? _heading(LakeSpot a, LakeSpot b) =>
      a.latitude == b.latitude && a.longitude == b.longitude
      ? null
      : initialBearingDegrees(
          GeoPoint(a.latitude, a.longitude),
          GeoPoint(b.latitude, b.longitude),
        );

  @override
  List<Object?> get props => [points];
}

/// The terrain at [distance] metres along a measured line, measured level:
/// [elevation] above the water in metres, null where nothing is known.
typedef LakeProfileSample = ({double distance, double? elevation});

/// The terrain along a measured line, for its cross-section.
class LakeProfile extends Equatable {
  const LakeProfile({required this.stops, required this.samples});

  static const LakeProfile empty = LakeProfile(stops: [], samples: []);

  /// How far along the line each measured point is, metres.
  final List<double> stops;

  /// From the first point to the last.
  final List<LakeProfileSample> samples;

  double get length => stops.isEmpty ? 0 : stops.last;

  /// The level distance from each point to the next.
  List<double> get sections => [
    for (var i = 1; i < stops.length; i++) stops[i] - stops[i - 1],
  ];

  /// The terrain at each measured point.
  List<double?> get stopElevations => [for (final s in stops) elevationAt(s)];

  /// How long each section is along the terrain, up and down with it; null
  /// for one with a gap, whose length nobody knows.
  List<double?> get bedSections => [
    for (var i = 1; i < stops.length; i++) _bedBetween(stops[i - 1], stops[i]),
  ];

  /// The whole line along the terrain; null with a gap in it.
  double? get bedLength => sumOf(bedSections);

  /// How much deeper the end of each section is than its start, metres; below
  /// zero where it is shallower.
  List<double?> get drops {
    final at = stopElevations;
    return [
      for (var i = 1; i < at.length; i++)
        if ((at[i - 1], at[i]) case (final a?, final b?)) a - b else null,
    ];
  }

  /// How much deeper each point after the first is than the first one,
  /// metres; below zero where it is shallower.
  List<double?> get dropsFromStart {
    final at = stopElevations;
    return [
      for (var i = 1; i < at.length; i++)
        if ((at.first, at[i]) case (final a?, final b?)) a - b else null,
    ];
  }

  /// The straight line through the water from each point to the next.
  List<double?> get straightSections {
    final level = sections;
    return [
      for (final (i, drop) in drops.indexed)
        drop == null ? null : _slope(level[i], drop),
    ];
  }

  double? get straightLength => sumOf(straightSections);

  static double _slope(double level, double rise) =>
      math.sqrt(level * level + rise * rise);

  /// All [parts] together; null with an unknown one among them.
  static double? sumOf(List<double?> parts) {
    var sum = 0.0;
    for (final part in parts) {
      if (part == null) return null;
      sum += part;
    }
    return sum;
  }

  /// The samples include every point; a hair of rounding must not lose one.
  static const double _near = 1e-6;

  double? _bedBetween(double from, double to) {
    var length = 0.0;
    LakeProfileSample? before;
    for (var i = _firstFrom(from - _near); i < samples.length; i++) {
      final s = samples[i];
      if (s.distance > to + _near) break;
      final e = s.elevation;
      if (e == null) return null;
      if (before case (:final distance, elevation: final was?)) {
        length += _slope(s.distance - distance, e - was);
      }
      before = s;
    }
    return before == null ? null : length;
  }

  /// The first of [samples] at [distance] or farther along.
  int _firstFrom(double distance) {
    var lo = 0, hi = samples.length;
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      if (samples[mid].distance < distance) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  /// The greatest depth along the line, metres; null where none of it is
  /// known to be under water.
  double? get greatestDepth {
    double? deepest;
    for (final s in samples) {
      final e = s.elevation;
      if (e == null || e >= 0) continue;
      deepest = math.max(deepest ?? 0, -e);
    }
    return deepest;
  }

  /// The terrain at [distance] along the line, between the samples around
  /// it; null beside the line and next to a gap.
  double? elevationAt(double distance) {
    if (samples.isEmpty || distance < 0 || distance > length) return null;
    var lo = 0, hi = samples.length - 1;
    while (hi - lo > 1) {
      final mid = (lo + hi) ~/ 2;
      if (samples[mid].distance <= distance) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    final a = samples[lo], b = samples[hi];
    final ea = a.elevation, eb = b.elevation;
    // On a sample: its own height, also right beside a gap.
    if ((distance - a.distance).abs() < _near) return ea;
    if ((distance - b.distance).abs() < _near) return eb;
    if (ea == null || eb == null) return null;
    final span = b.distance - a.distance;
    return span <= 0 ? ea : ea + (eb - ea) * (distance - a.distance) / span;
  }

  @override
  List<Object?> get props => [stops, samples];
}
