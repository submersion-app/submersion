import 'dart:math' as math;

import 'package:equatable/equatable.dart';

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

  LakeMeasure removeLast() =>
      points.isEmpty ? this : LakeMeasure(points.sublist(0, points.length - 1));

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
  double? get bedLength => _sum(bedSections);

  /// The straight lines through the water from each point to the next.
  double? get straightLength {
    final at = stopElevations, level = sections;
    return _sum([
      for (var i = 0; i < level.length; i++)
        if ((at[i], at[i + 1]) case (final a?, final b?))
          _slope(level[i], b - a)
        else
          null,
    ]);
  }

  /// How much deeper one of two points is than the other; null for more
  /// points, where it would say little.
  double? get heightDifference => switch (stopElevations) {
    [final a?, final b?] => (b - a).abs(),
    _ => null,
  };

  static double _slope(double level, double rise) =>
      math.sqrt(level * level + rise * rise);

  static double? _sum(List<double?> parts) {
    var sum = 0.0;
    for (final part in parts) {
      if (part == null) return null;
      sum += part;
    }
    return sum;
  }

  double? _bedBetween(double from, double to) {
    var length = 0.0;
    // The samples include every point; a hair of rounding must not lose one.
    const near = 1e-6;
    LakeProfileSample? before;
    for (final s in samples) {
      if (s.distance < from - near) continue;
      if (s.distance > to + near) break;
      final e = s.elevation;
      if (e == null) return null;
      if (before case (:final distance, elevation: final was?)) {
        length += _slope(s.distance - distance, e - was);
      }
      before = s;
    }
    return before == null ? null : length;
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
    if (ea == null || eb == null) return null;
    final span = b.distance - a.distance;
    return span <= 0 ? ea : ea + (eb - ea) * (distance - a.distance) / span;
  }

  @override
  List<Object?> get props => [stops, samples];
}
