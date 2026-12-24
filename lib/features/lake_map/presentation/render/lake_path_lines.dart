import 'dart:ui' as ui;

import 'package:vector_math/vector_math.dart' as vm;

/// The indices of [points] worth drawing: without the others the line stays
/// within [tolerance] of every point (Douglas-Peucker in space). The first
/// and the last point are always kept.
///
/// Dive paths are sampled about once a second, and a line facing the camera
/// is expanded again point by point whenever the camera moves: a site with
/// many long dives has a hundred thousand points, most of them on a straight
/// stretch.
List<int> thinnedPathIndices(List<vm.Vector3> points, double tolerance) {
  if (points.length < 3) return [for (var i = 0; i < points.length; i++) i];
  final keep = List<bool>.filled(points.length, false);
  keep[0] = true;
  keep[points.length - 1] = true;
  final limit = tolerance * tolerance;
  // A list of open stretches rather than recursion, which a long path could
  // take too deep.
  final open = <(int, int)>[(0, points.length - 1)];
  while (open.isNotEmpty) {
    final (start, end) = open.removeLast();
    var farthest = limit;
    var at = -1;
    for (var i = start + 1; i < end; i++) {
      final d = _squaredToSegment(points[i], points[start], points[end]);
      if (d > farthest) {
        farthest = d;
        at = i;
      }
    }
    if (at < 0) continue;
    keep[at] = true;
    open
      ..add((start, at))
      ..add((at, end));
  }
  return [
    for (var i = 0; i < points.length; i++)
      if (keep[i]) i,
  ];
}

/// Squared distance from [p] to the stretch from [a] to [b], not to the
/// endless line through them: a path that turns back runs past its ends.
double _squaredToSegment(vm.Vector3 p, vm.Vector3 a, vm.Vector3 b) {
  final dx = b.x - a.x, dy = b.y - a.y, dz = b.z - a.z;
  final px = p.x - a.x, py = p.y - a.y, pz = p.z - a.z;
  final length = dx * dx + dy * dy + dz * dz;
  final t = length == 0
      ? 0.0
      : ((px * dx + py * dy + pz * dz) / length).clamp(0.0, 1.0);
  final ex = px - t * dx, ey = py - t * dy, ez = pz - t * dz;
  return ex * ex + ey * ey + ez * ez;
}

/// Tells when lines that face the camera have to be turned again: after the
/// view or its size changed, and once for new lines ([reset]). Never for a
/// view without an area: it has no projection to turn them for, and the
/// error of trying would end the scene's ticker for good.
class LakeLineRefresh {
  vm.Matrix4? _transform;
  ui.Size? _viewport;

  /// Whether to turn the lines now; [transformFor] is the camera's view
  /// transform for a viewport.
  bool due(ui.Size viewport, vm.Matrix4 Function(ui.Size) transformFor) {
    if (viewport.isEmpty) return false;
    final transform = transformFor(viewport);
    if (viewport == _viewport && transform == _transform) return false;
    _viewport = viewport;
    _transform = transform;
    return true;
  }

  /// The lines changed: they are due whatever the camera does.
  void reset() {
    _transform = null;
    _viewport = null;
  }
}
