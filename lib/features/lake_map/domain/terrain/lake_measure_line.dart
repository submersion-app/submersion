import 'dart:math' as math;

import 'package:submersion/features/lake_map/domain/entities/lake_measure.dart';
import 'package:submersion/features/lake_map/domain/terrain/ground_height.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';

/// The two ends of a section, local.
typedef _Ends = ((double, double), (double, double));

/// The heights read along a section, evenly spaced, and how fine the terrain
/// under each was.
class _Reading {
  const _Reading(this.elevation, this.zoom);

  final List<double?> elevation;
  final List<int> zoom;

  int get steps => zoom.length - 1;
  double get fineness => zoom.reduce((a, b) => a + b) / zoom.length;
}

/// A measured line laid over the drawn terrain (issue #6221): its samples in
/// the lake's local frame, each at the finest terrain seen there so far.
/// [exaggeration] is the one the terrain is drawn with. Sections it shares
/// with the line [before] the last change keep the heights known there, and
/// so does every point that stays: the diver has moved on, and the terrain
/// they were read from is coarser now.
/// One a view [startsOver] with keeps them until it sees equally fine
/// terrain, which may be another release's.
class LakeMeasureLine {
  LakeMeasureLine(
    LakeMeasure measure, {
    required LocalFrame frame,
    required this.exaggeration,
    LakeMeasureLine? before,
    bool startsOver = false,
  }) : _corners = [
         for (final p in measure.points) frame.toLocal(p.longitude, p.latitude),
       ] {
    var along = 0.0;
    for (final (i, (x, z)) in _corners.indexed) {
      if (i > 0) {
        final (px, pz) = _corners[i - 1];
        along += math.sqrt((x - px) * (x - px) + (z - pz) * (z - pz));
      }
      stops.add(along);
    }
    _place();
    if (before != null) _takeOver(before, readAgain: startsOver);
  }

  /// Samples of a whole line: about one for every two pixels of its
  /// cross-section on a phone. Every corner has one of its own besides.
  static const int sampleCount = 200;

  final double exaggeration;
  final List<(double, double)> _corners;

  /// Local x and z of the measured points.
  List<(double, double)> get corners => _corners;

  /// How far along the line each corner is, metres.
  final List<double> stops = [];

  final List<({double x, double z, double distance})> _at = [];
  late final List<double?> _elevation = List.filled(_at.length, null);
  late final List<int> _zoom = List.filled(_at.length, -1);

  /// Local x and z of the samples.
  List<({double x, double z, double distance})> get samples => _at;

  /// Where the samples of each section are in [_at]: from the one at its
  /// start to the one at its end. Null for one without a length.
  final List<({int first, int last})?> _spans = [];

  /// What was once read along each section, by its ends. Heights carried over
  /// come from here and not from ones already carried over, so a line that
  /// changes with every step of a drag does not wear them down.
  final Map<_Ends, _Reading> _readings = {};

  /// Which heights lie between carried ones instead of being read there, or
  /// are to be read again.
  late final List<bool> _between = List.filled(_at.length, false);

  /// The sample at each corner; one of its own, however near the next is.
  late final List<int> _cornerAt = [
    if (_at.isNotEmpty) 0,
    for (final (i, span) in _spans.indexed) span?.last ?? _lastBefore(i),
  ];

  int _lastBefore(int section) {
    for (var i = section - 1; i >= 0; i--) {
      if (_spans[i] case final span?) return span.last;
    }
    return 0;
  }

  _Ends _endsOf(int section) => (_corners[section], _corners[section + 1]);

  /// The best known reading of [section]: the one it was carried over from,
  /// unless its own samples are about as many and from finer terrain.
  _Reading? _readingOf(int section) {
    final span = _spans[section];
    if (span == null) return null;
    final (:first, :last) = span;
    final own = _Reading(
      _elevation.sublist(first, last + 1),
      _zoom.sublist(first, last + 1),
    );
    final carried = _readings[_endsOf(section)];
    if (carried == null) return own;
    final asMany = own.steps >= carried.steps;
    if (asMany && !_between.sublist(first, last + 1).contains(true)) return own;
    return own.steps * 2 >= carried.steps && own.fineness > carried.fineness
        ? own
        : carried;
  }

  void _takeOver(LakeMeasureLine before, {required bool readAgain}) {
    final old = {
      for (var i = 0; i < before._spans.length; i++)
        before._endsOf(i): ?before._readingOf(i),
    };
    for (final (i, span) in _spans.indexed) {
      final from = span == null ? null : old[_endsOf(i)];
      if (span == null || from == null) continue;
      _readings[_endsOf(i)] = from;
      final steps = span.last - span.first;
      for (var s = 0; s <= steps; s++) {
        final at = s * from.steps / steps;
        final a = at.floor(), b = at.ceil();
        final ea = from.elevation[a], eb = from.elevation[b];
        if (ea == null || eb == null) continue;
        _elevation[span.first + s] = ea + (eb - ea) * (at - a);
        _zoom[span.first + s] = math.min(from.zoom[a], from.zoom[b]);
        _between[span.first + s] = readAgain || a != b;
      }
    }
    _takeOverCorners(before, readAgain: readAgain);
  }

  /// Keeps the height of every point that stays: also of one no section
  /// beside it stays with, as the first point has none yet.
  void _takeOverCorners(LakeMeasureLine before, {required bool readAgain}) {
    final old = <(double, double), int>{};
    for (final (i, corner) in before._corners.indexed) {
      final at = before._cornerAt[i], known = old[corner];
      if (known == null || before._zoom[at] > before._zoom[known]) {
        old[corner] = at;
      }
    }
    for (final (i, corner) in _corners.indexed) {
      final from = old[corner], at = _cornerAt[i];
      if (from == null || before._zoom[from] < _zoom[at]) continue;
      _elevation[at] = before._elevation[from];
      _zoom[at] = before._zoom[from];
      _between[at] = readAgain;
    }
  }

  void _place() {
    if (_corners.isEmpty) return;
    void put(double x, double z, double distance) =>
        _at.add((x: x, z: z, distance: distance));
    final (startX, startZ) = _corners.first;
    put(startX, startZ, 0);
    final length = stops.last;
    if (length <= 0) return;
    for (var i = 1; i < _corners.length; i++) {
      final from = stops[i - 1], section = stops[i] - from;
      if (section <= 0) {
        _spans.add(null);
        continue;
      }
      final (ax, az) = _corners[i - 1];
      final (bx, bz) = _corners[i];
      final first = _at.length - 1;
      final steps = math.max(1, (section / length * sampleCount).round());
      for (var s = 1; s <= steps; s++) {
        final t = s / steps;
        put(ax + (bx - ax) * t, az + (bz - az) * t, from + section * t);
      }
      _spans.add((first: first, last: _at.length - 1));
    }
  }

  /// Reads the terrain drawn now. Returns whether a height became known or
  /// more exact; one that did not keeps what it has.
  bool read(DrawnGround? Function(double x, double z) groundOf) {
    var changed = false;
    for (final (i, p) in _at.indexed) {
      final ground = groundOf(p.x, p.z);
      if (ground == null || ground.zoom < _zoom[i]) continue;
      if (ground.zoom == _zoom[i] && !_between[i]) continue;
      _between[i] = false;
      _zoom[i] = ground.zoom;
      _elevation[i] = ground.height / exaggeration;
      changed = true;
    }
    return changed;
  }

  LakeProfile get profile => LakeProfile(
    stops: List.unmodifiable(stops),
    samples: [
      for (final (i, p) in _at.indexed)
        (distance: p.distance, elevation: _elevation[i]),
    ],
  );

  /// The local point at [distance] metres along the line; null without one.
  (double, double)? pointAt(double distance) {
    if (_corners.isEmpty) return null;
    for (var i = 1; i < stops.length; i++) {
      final section = stops[i] - stops[i - 1];
      if (distance > stops[i] || section <= 0) continue;
      final t = ((distance - stops[i - 1]) / section).clamp(0.0, 1.0);
      final (ax, az) = _corners[i - 1];
      final (bx, bz) = _corners[i];
      return (ax + (bx - ax) * t, az + (bz - az) * t);
    }
    return _corners.last;
  }
}
