import 'dart:math' as math;

import 'package:submersion/features/dive_centers/domain/services/stamp_mask.dart';

/// A closed outline as pixel-corner points, the last joined to the first.
typedef StampRing = List<(int, int)>;

// Directions in image coordinates (y down), clockwise from east.
const _dx = [1, 0, -1, 0];
const _dy = [0, 1, 0, -1];

/// The outlines of the ink in [mask]: every border between an ink pixel and
/// paper, chained into closed rings along pixel corners.
///
/// Each ink pixel's open sides run clockwise around it, so outlines and holes
/// come out as closed rings and an even-odd fill of all of them redraws the
/// mask exactly. Where two pixels meet only at a corner the walk turns
/// clockwise, keeping them apart as the 4-connected areas the despeckle step
/// counts. Points along straight runs are left out.
List<StampRing> traceOutlines(StampMask mask) {
  final stride = mask.width + 1;
  // For each corner, a bit per direction of an unwalked border leaving it.
  final out = <int, int>{};
  void edge(int x, int y, int dir) {
    final key = y * stride + x;
    out[key] = (out[key] ?? 0) | (1 << dir);
  }

  for (var y = 0; y < mask.height; y++) {
    for (var x = 0; x < mask.width; x++) {
      if (!mask.at(x, y)) continue;
      if (!mask.at(x, y - 1)) edge(x, y, 0);
      if (!mask.at(x + 1, y)) edge(x + 1, y, 1);
      if (!mask.at(x, y + 1)) edge(x + 1, y + 1, 2);
      if (!mask.at(x - 1, y)) edge(x, y + 1, 3);
    }
  }

  final rings = <StampRing>[];
  for (final start in out.keys.toList()) {
    while ((out[start] ?? 0) != 0) {
      final ring = <(int, int)>[];
      var key = start;
      var dir = _lowestBit(out[start]!);
      while (true) {
        out[key] = out[key]! & ~(1 << dir);
        final x = key % stride, y = key ~/ stride;
        final nx = x + _dx[dir], ny = y + _dy[dir];
        final nextKey = ny * stride + nx;
        final nextDir = _turn(out[nextKey] ?? 0, dir);
        if (nextDir != dir) ring.add((nx, ny));
        key = nextKey;
        if (nextDir == null) break;
        dir = nextDir;
      }
      if (ring.length >= 3) rings.add(ring);
    }
  }
  return rings;
}

/// The direction to leave a corner by, arriving along [dir]: clockwise first,
/// then straight on, then anticlockwise.
int? _turn(int available, int dir) {
  for (final d in [(dir + 1) % 4, dir, (dir + 3) % 4]) {
    if (available & (1 << d) != 0) return d;
  }
  return null;
}

int _lowestBit(int bits) {
  var d = 0;
  while (bits & (1 << d) == 0) {
    d++;
  }
  return d;
}

/// A ring of sub-pixel points, the last joined to the first.
typedef SmoothRing = List<(double, double)>;

/// [corners] with half a pixel cut off each corner: every corner becomes the
/// two points half a pixel along its sides.
///
/// A staircase of one-pixel steps, which is how a pixel grid draws a slanted
/// or curved edge, turns into a straight run of step midpoints, while a
/// corner between long sides stays within half a pixel of where it was. So
/// the grid goes and the ink's own shape, bumps and all, stays.
SmoothRing cutCorners(StampRing corners) {
  final out = <(double, double)>[];
  final n = corners.length;
  for (var i = 0; i < n; i++) {
    final (px, py) = corners[(i - 1 + n) % n];
    final (cx, cy) = corners[i];
    final (nx, ny) = corners[(i + 1) % n];
    final before = (cx - (cx - px).sign * 0.5, cy - (cy - py).sign * 0.5);
    final after = (cx + (nx - cx).sign * 0.5, cy + (ny - cy).sign * 0.5);
    if (out.isEmpty || out.last != before) out.add(before);
    out.add(after);
  }
  if (out.length > 1 && out.first == out.last) out.removeLast();
  return out;
}

/// [ring] with the points that lie within [epsilon] of the line through their
/// neighbours removed (Ramer-Douglas-Peucker on a closed ring). Keeps at
/// least three points.
StampRing simplifyRing(StampRing ring, double epsilon) => [
  for (final (x, y) in simplifySmoothRing([
    for (final (x, y) in ring) (x.toDouble(), y.toDouble()),
  ], epsilon))
    (x.round(), y.round()),
];

/// [simplifyRing] for a ring of sub-pixel points.
SmoothRing simplifySmoothRing(SmoothRing ring, double epsilon) {
  if (ring.length <= 3) return ring;
  final far = _farthestFrom(ring, ring.first);
  final first = _simplifyOpen(ring.sublist(0, far + 1), epsilon);
  final second = _simplifyOpen([...ring.sublist(far), ring.first], epsilon);
  final result = [...first, ...second.sublist(1, second.length - 1)];
  if (result.length >= 3) return result;

  final a = ring.first, b = ring[far];
  var third = 0;
  var best = -1.0;
  for (var i = 0; i < ring.length; i++) {
    final d = _distanceToLine(ring[i], a, b);
    if (d > best) {
      best = d;
      third = i;
    }
  }
  return [a, ring[math.min(far, third)], ring[math.max(far, third)]];
}

int _farthestFrom(SmoothRing ring, (double, double) p) {
  var far = 0;
  var best = -1.0;
  for (var i = 0; i < ring.length; i++) {
    final dx = ring[i].$1 - p.$1, dy = ring[i].$2 - p.$2;
    if (dx * dx + dy * dy > best) {
      best = dx * dx + dy * dy;
      far = i;
    }
  }
  return far;
}

SmoothRing _simplifyOpen(SmoothRing points, double epsilon) {
  if (points.length <= 2) return points;
  final keep = List<bool>.filled(points.length, false);
  keep[0] = keep[points.length - 1] = true;
  final stack = <(int, int)>[(0, points.length - 1)];
  while (stack.isNotEmpty) {
    final (lo, hi) = stack.removeLast();
    var index = -1;
    var best = epsilon;
    for (var i = lo + 1; i < hi; i++) {
      final d = _distanceToLine(points[i], points[lo], points[hi]);
      if (d > best) {
        best = d;
        index = i;
      }
    }
    if (index < 0) continue;
    keep[index] = true;
    stack
      ..add((lo, index))
      ..add((index, hi));
  }
  return [
    for (var i = 0; i < points.length; i++)
      if (keep[i]) points[i],
  ];
}

double _distanceToLine(
  (double, double) p,
  (double, double) a,
  (double, double) b,
) {
  final dx = b.$1 - a.$1, dy = b.$2 - a.$2;
  final length = math.sqrt(dx * dx + dy * dy);
  final px = p.$1 - a.$1, py = p.$2 - a.$2;
  if (length == 0) return math.sqrt(px * px + py * py);
  return (dx * py - dy * px).abs() / length;
}

/// SVG path data drawing every ring in [rings] as a closed polygon, with
/// [offsetX] and [offsetY] subtracted from each point. Points sit on whole
/// or half pixels, so one decimal is exact.
String ringsToPathData(
  List<SmoothRing> rings, {
  required int offsetX,
  required int offsetY,
}) {
  final out = StringBuffer();
  for (final ring in rings) {
    for (var i = 0; i < ring.length; i++) {
      out
        ..write(i == 0 ? 'M' : 'L')
        ..write(_number(ring[i].$1 - offsetX))
        ..write(' ')
        ..write(_number(ring[i].$2 - offsetY));
    }
    out.write('Z');
  }
  return out.toString();
}

String _number(double v) =>
    v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(1);
