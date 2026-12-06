/// The depth at [timestamp] in [points]: a point's own depth when one is at
/// [timestamp], else interpolated between the points either side of it, or
/// the nearest point's depth when [timestamp] lies past either end. Null
/// when there are no points.
double? eventDepthAtTime<T>(
  List<T> points,
  int timestamp, {
  required int Function(T) time,
  required double Function(T) depth,
}) {
  if (points.isEmpty) return null;

  // Find the two bracketing points
  T? before;
  T? after;

  for (final point in points) {
    if (time(point) <= timestamp) {
      before = point;
    }
    if (time(point) >= timestamp && after == null) {
      after = point;
    }
  }

  // Exact match or only one side available
  if (before != null && time(before) == timestamp) {
    return depth(before);
  }
  if (after != null && time(after) == timestamp) {
    return depth(after);
  }

  // Interpolate between the two points. Neither is at [timestamp] here, so
  // [before] is strictly earlier than [after] and the span is never zero.
  if (before != null && after != null) {
    final timeDelta = time(after) - time(before);
    final fraction = (timestamp - time(before)) / timeDelta;
    return depth(before) + (depth(after) - depth(before)) * fraction;
  }

  // Only one side available
  final nearest = before ?? after;
  return nearest == null ? null : depth(nearest);
}
