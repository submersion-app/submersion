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

  // The nearest points either side by time, not by list order: a profile
  // read in any order brackets the event the same way. Among points sharing a
  // time, before takes the last listed and after the first, as a sorted walk
  // does, so a repeated second keeps the depth read last at it.
  T? before;
  T? after;

  for (final point in points) {
    final t = time(point);
    if (t <= timestamp && (before == null || t >= time(before))) {
      before = point;
    }
    if (t >= timestamp && (after == null || t < time(after))) {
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
