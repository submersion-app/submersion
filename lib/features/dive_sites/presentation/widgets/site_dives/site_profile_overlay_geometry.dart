import 'dart:math' as math;

import 'package:flutter/painting.dart';

import 'package:submersion/features/dive_log/domain/entities/dive.dart';

/// Where the site profile overlay draws each dive (issue #5365): time from
/// entry across, depth downward, both scaled to the longest and the deepest
/// dive drawn, and which line a tap is nearest.
///
/// Both scales are floored at 1 so a set of surface-only or single-sample
/// dives never divides by zero.
class SiteProfileOverlayGeometry {
  const SiteProfileOverlayGeometry._(
    this._lines,
    this.maxSeconds,
    this.maxDepth,
  );

  /// The geometry of [profiles], with the axes also reaching every point of
  /// [fit]: the highlighted dive drawn at full resolution, whose deepest
  /// sample a downsampled band line can miss.
  factory SiteProfileOverlayGeometry.of(
    Map<String, List<DiveProfilePoint>> profiles, {
    List<DiveProfilePoint> fit = const [],
  }) {
    final lines = {
      for (final entry in profiles.entries)
        if (entry.value.isNotEmpty) entry.key: entry.value,
    };
    var maxSeconds = 1;
    var maxDepth = 1.0;
    for (final line in [...lines.values, fit]) {
      for (final point in line) {
        maxSeconds = math.max(maxSeconds, point.timestamp);
        maxDepth = math.max(maxDepth, point.depth);
      }
    }
    return SiteProfileOverlayGeometry._(lines, maxSeconds, maxDepth);
  }

  final Map<String, List<DiveProfilePoint>> _lines;

  /// The right edge of the time axis, in seconds from entry.
  final int maxSeconds;

  /// The bottom of the depth axis, in metres.
  final double maxDepth;

  /// True when no dive has a sample to draw.
  bool get isEmpty => _lines.isEmpty;

  /// The ids of the dives with a line, in the order they were given.
  Iterable<String> get diveIds => _lines.keys;

  /// The line drawn for [diveId], empty when it has none.
  List<DiveProfilePoint> lineOf(String diveId) => _lines[diveId] ?? const [];

  /// [point]'s place in a chart of [size].
  Offset toOffset(DiveProfilePoint point, Size size) => Offset(
    point.timestamp / maxSeconds * size.width,
    point.depth / maxDepth * size.height,
  );

  /// The dive whose line passes nearest [at] in a chart of [size], or null
  /// when none passes within [tolerance] logical pixels.
  String? nearestDiveId(Offset at, Size size, {double tolerance = 24}) {
    String? nearest;
    var best = tolerance;
    for (final MapEntry(key: id, value: line) in _lines.entries) {
      final distance = _distanceTo(at, line, size);
      if (distance <= best) {
        best = distance;
        nearest = id;
      }
    }
    return nearest;
  }

  double _distanceTo(Offset at, List<DiveProfilePoint> line, Size size) {
    var start = toOffset(line.first, size);
    var best = (at - start).distance;
    for (final point in line.skip(1)) {
      final end = toOffset(point, size);
      best = math.min(best, _segmentDistance(at, start, end));
      start = end;
    }
    return best;
  }

  static double _segmentDistance(Offset p, Offset a, Offset b) {
    final ab = b - a;
    final lengthSquared = ab.dx * ab.dx + ab.dy * ab.dy;
    if (lengthSquared == 0) return (p - a).distance;
    final ap = p - a;
    final t = ((ap.dx * ab.dx + ap.dy * ab.dy) / lengthSquared).clamp(0.0, 1.0);
    return (p - (a + ab * t)).distance;
  }
}
