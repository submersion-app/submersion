import 'dart:math' as math;

import 'package:submersion/features/lake_map/domain/entities/lake_measure.dart';
import 'package:submersion/features/lake_map/domain/terrain/ground_height.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';

/// A measured line laid over the drawn terrain (issue #6221): its samples in
/// the lake's local frame, each at the finest terrain seen there so far.
/// [exaggeration] is the one the terrain is drawn with. Sections it shares
/// with the line [before] the last change keep the heights known there: the
/// diver has moved on, and the terrain they were read from is coarser now.
class LakeMeasureLine {
  LakeMeasureLine(
    LakeMeasure measure, {
    required LocalFrame frame,
    required this.exaggeration,
    LakeMeasureLine? before,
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
    if (before != null) _takeOver(before);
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

  void _takeOver(LakeMeasureLine before) {
    final old = <((double, double), (double, double)), ({int first, int last})>{
      for (final (i, span) in before._spans.indexed)
        (before._corners[i], before._corners[i + 1]): ?span,
    };
    for (final (i, span) in _spans.indexed) {
      final from = span == null ? null : old[(_corners[i], _corners[i + 1])];
      if (span == null || from == null) continue;
      final steps = span.last - span.first, had = from.last - from.first;
      for (var s = 0; s <= steps; s++) {
        final at = from.first + s * had / steps;
        final a = at.floor(), b = at.ceil();
        final ea = before._elevation[a], eb = before._elevation[b];
        if (ea == null || eb == null) continue;
        _elevation[span.first + s] = ea + (eb - ea) * (at - a);
        _zoom[span.first + s] = math.min(before._zoom[a], before._zoom[b]);
      }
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
      if (ground == null || ground.zoom <= _zoom[i]) continue;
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
