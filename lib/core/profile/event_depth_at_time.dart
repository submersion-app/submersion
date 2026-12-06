/// Find the depth at a given timestamp by interpolating between profile
/// points.
///
/// Returns the depth of the closest point, or null if no points exist.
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
