import 'dart:math' as math;
import 'dart:typed_data';

import 'package:submersion/features/lake_map/domain/entities/lake_overlay.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';

/// A point of a path's line in the scene's local frame (metres, y up), and
/// the depth it is coloured by.
typedef LakeLinePoint = ({double x, double y, double z, double depth});

/// How far, in metres, a drawn line may run beside the samples it leaves out.
const double lakeLineTolerance = 0.2;

/// The longest stretch, in metres, a drawn line runs without a point where
/// it has samples: a segment is drawn twisted while the camera is between
/// its ends, which only shows on a long one.
const double lakeLineStretch = 10;

/// Points a drawn line has at most: the lines are expanded again on the UI
/// thread whenever the camera moves, up to 30 of them at one site. The
/// played back path, alone in its scene, may follow its samples closer.
const int lakeLineMaxPoints = 300;
const int lakeActiveLineMaxPoints = 1500;

/// The line that draws [path] in [frame], depths stretched by
/// [exaggeration]: the samples that give it its shape, and some along its
/// straight stretches, where a computer that logs every second records
/// thousands. Empty for a path with fewer than two different points.
List<LakeLinePoint> lakePathLine(
  LakeOverlayPath path, {
  required LocalFrame frame,
  required double exaggeration,
}) {
  final points = <LakeLinePoint>[];
  for (final p in path.points) {
    final (x, z) = frame.toLocal(p.longitude, p.latitude);
    final point = (
      x: x,
      y: -p.depthMeters * exaggeration,
      z: z,
      depth: p.depthMeters,
    );
    // Repeated points make a degenerate strip segment.
    if (points.isNotEmpty && _squared(points.last, point) < 1e-6) continue;
    points.add(point);
  }
  if (points.length < 2) return const [];
  return thinLine(
    points,
    tolerance: lakeLineTolerance,
    maxStretch: lakeLineStretch,
    maxPoints: path.active ? lakeActiveLineMaxPoints : lakeLineMaxPoints,
  );
}

/// The points of [line] that keep it within [tolerance] metres of all of
/// them (Douglas-Peucker), first and last included, with more in between
/// where it runs straight for over [maxStretch] metres; at most [maxPoints],
/// the ones that matter most to its shape, where that is not enough.
List<LakeLinePoint> thinLine(
  List<LakeLinePoint> line, {
  required double tolerance,
  required double maxStretch,
  required int maxPoints,
}) {
  assert(maxPoints >= 2, 'a line needs both of its ends');
  if (line.length <= 2) return line;
  // How far off the line would run without each point; 0 = left out.
  final weights = Float64List(line.length);
  weights.first = weights.last = double.infinity;
  // A list of the stretches left to split, not a recursion: a long path
  // could run deep.
  final open = [(0, line.length - 1, double.infinity)];
  while (open.isNotEmpty) {
    final (from, to, limit) = open.removeLast();
    var farthest = -1;
    var distance = tolerance;
    for (var i = from + 1; i < to; i++) {
      final d = _distance(line[i], line[from], line[to]);
      if (d > distance) {
        distance = d;
        farthest = i;
      }
    }
    if (farthest < 0) {
      if (to - from < 2) continue;
      final length = math.sqrt(_squared(line[from], line[to]));
      if (length <= maxStretch) continue;
      farthest = (from + to) ~/ 2;
      // Below every point that shapes the line, the longest stretch first.
      distance = tolerance * (1 - maxStretch / length);
    }
    // Never more than the split it depends on, so a cut by weight takes no
    // point whose neighbours are gone.
    final weight = math.min(distance, limit);
    weights[farthest] = weight;
    open
      ..add((from, farthest, weight))
      ..add((farthest, to, weight));
  }
  var kept = [
    for (var i = 0; i < line.length; i++)
      if (weights[i] > 0) i,
  ];
  if (kept.length > maxPoints) {
    kept =
        (kept..sort((a, b) => weights[b].compareTo(weights[a])))
            .take(maxPoints)
            .toList()
          ..sort();
  }
  return [for (final i in kept) line[i]];
}

double _squared(LakeLinePoint a, LakeLinePoint b) {
  final dx = a.x - b.x, dy = a.y - b.y, dz = a.z - b.z;
  return dx * dx + dy * dy + dz * dz;
}

/// Distance of [p] from the segment between [a] and [b].
double _distance(LakeLinePoint p, LakeLinePoint a, LakeLinePoint b) {
  final dx = b.x - a.x, dy = b.y - a.y, dz = b.z - a.z;
  final length2 = dx * dx + dy * dy + dz * dz;
  final along = length2 == 0
      ? 0.0
      : (((p.x - a.x) * dx + (p.y - a.y) * dy + (p.z - a.z) * dz) / length2)
            .clamp(0.0, 1.0);
  return math.sqrt(
    _squared(p, (
      x: a.x + dx * along,
      y: a.y + dy * along,
      z: a.z + dz * along,
      depth: 0,
    )),
  );
}
