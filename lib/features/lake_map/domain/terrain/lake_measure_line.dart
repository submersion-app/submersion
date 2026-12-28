import 'dart:math' as math;

import 'package:submersion/features/lake_map/domain/entities/lake_measure.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_spot.dart';
import 'package:submersion/features/lake_map/domain/terrain/ground_height.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';

/// The two ends of a section, local.
typedef _Ends = ((double, double), (double, double));

/// The first and the last sample of a section.
typedef _Span = ({int first, int last});

/// A measured line laid over the drawn terrain (issue #6221): its samples in
/// the lake's local frame, each at the finest terrain seen there so far.
/// [exaggeration] is the one the terrain is drawn with. Sections it shares
/// with the line [before] the last change keep the heights known there, and
/// so does every point that stays: the diver has moved on, and the terrain
/// they were read from is coarser now.
/// One a view [startsOver] with keeps them until it sees equally fine
/// terrain, which may be another release's. The [known] spot is one read
/// before, at a tile's zoom: a point there starts with its height.
class LakeMeasureLine {
  LakeMeasureLine(
    LakeMeasure measure, {
    required LocalFrame frame,
    required this.exaggeration,
    LakeMeasureLine? before,
    bool startsOver = false,
    ({LakeSpot spot, int zoom})? known,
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
    final kept = before?._sections() ?? const {};
    _place(kept);
    if (before != null) _takeOver(before, kept, readAgain: startsOver);
    if (known case (:final spot, :final zoom)) {
      final at = frame.toLocal(spot.longitude, spot.latitude);
      for (final (i, corner) in _corners.indexed) {
        if (corner == at) _know(_cornerAt[i], spot.elevationMeters, zoom);
      }
    }
  }

  /// Samples of a new line: about one for every two pixels of its
  /// cross-section on a phone. Every corner has one of its own besides, and a
  /// section that stays has no fewer than it was read with.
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
  final List<_Span?> _spans = [];

  /// The sample at each corner. Corners on the same spot share one.
  final List<int> _cornerAt = [];

  /// Which heights lie between known ones instead of being read there, or
  /// are to be read again.
  late final List<bool> _between = List.filled(_at.length, false);

  _Ends _endsOf(int section) => (_corners[section], _corners[section + 1]);

  /// Where the samples of the sections are, by their ends; of one measured
  /// twice, where it has more.
  Map<_Ends, _Span> _sections() {
    final sections = <_Ends, _Span>{};
    for (final (i, span) in _spans.indexed) {
      if (span == null) continue;
      final other = sections[_endsOf(i)];
      if (other == null || _stepsOf(span) > _stepsOf(other)) {
        sections[_endsOf(i)] = span;
      }
    }
    return sections;
  }

  static int _stepsOf(_Span span) => span.last - span.first;

  /// Lays the samples out. A section that was in the line before, where it is
  /// in [kept], has one at every spot it had one, and more between them where
  /// it is a larger part of the line now: whatever was read stays as it was.
  void _place(Map<_Ends, _Span> kept) {
    if (_corners.isEmpty) return;
    final (startX, startZ) = _corners.first;
    _at.add((x: startX, z: startZ, distance: 0));
    _cornerAt.add(0);
    for (var i = 1; i < _corners.length; i++) {
      final from = stops[i - 1], section = stops[i] - from;
      if (section <= 0) {
        _spans.add(null);
        _cornerAt.add(_at.length - 1);
        continue;
      }
      final (ax, az) = _corners[i - 1];
      final (bx, bz) = _corners[i];
      final first = _at.length - 1;
      var steps = math.max(1, (section / stops.last * sampleCount).round());
      if (kept[_endsOf(i - 1)] case final span?) {
        steps = _stepsOf(span) * (steps / _stepsOf(span)).ceil();
      }
      for (var s = 1; s <= steps; s++) {
        final t = s / steps;
        _at.add((
          x: ax + (bx - ax) * t,
          z: az + (bz - az) * t,
          distance: from + section * t,
        ));
      }
      _spans.add((first: first, last: _at.length - 1));
      _cornerAt.add(_at.length - 1);
    }
  }

  /// Takes over what the line [before] knows: along the sections [kept] from
  /// it, and at every point that stays, also one no section beside it stays
  /// with.
  void _takeOver(
    LakeMeasureLine before,
    Map<_Ends, _Span> kept, {
    required bool readAgain,
  }) {
    for (final (i, span) in _spans.indexed) {
      final from = span == null ? null : kept[_endsOf(i)];
      if (span == null || from == null) continue;
      final each = _stepsOf(span) ~/ _stepsOf(from);
      for (var s = 0; s <= _stepsOf(span); s++) {
        final a = from.first + s ~/ each, past = s % each;
        final b = past == 0 ? a : a + 1;
        final ea = before._elevation[a], eb = before._elevation[b];
        if (ea == null || eb == null) continue;
        final at = span.first + s;
        _elevation[at] = ea + (eb - ea) * past / each;
        _zoom[at] = math.min(before._zoom[a], before._zoom[b]);
        _between[at] = readAgain || past > 0 || before._between[a];
      }
    }
    for (final (i, corner) in before._corners.indexed) {
      final from = before._cornerAt[i];
      final elevation = before._elevation[from];
      if (elevation == null) continue;
      for (final (j, other) in _corners.indexed) {
        if (other != corner) continue;
        _know(
          _cornerAt[j],
          elevation,
          before._zoom[from],
          readAgain: readAgain || before._between[from],
        );
      }
    }
  }

  /// Gives sample [at] a height read before, unless it has a finer one.
  void _know(int at, double elevation, int zoom, {bool readAgain = true}) {
    if (zoom < _zoom[at]) return;
    _elevation[at] = elevation;
    _zoom[at] = zoom;
    _between[at] = readAgain;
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
