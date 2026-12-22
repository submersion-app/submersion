import 'package:equatable/equatable.dart';

/// A point of the lake map's auxiliary data: WGS84 and depth below the lake
/// surface in metres (0 on the surface).
class LakeOverlayPoint extends Equatable {
  const LakeOverlayPoint({
    required this.longitude,
    required this.latitude,
    this.depthMeters = 0,
  });

  final double longitude;
  final double latitude;
  final double depthMeters;

  @override
  List<Object?> get props => [longitude, latitude, depthMeters];
}

/// A numbered marker the diver set on the recording device along a path
/// (issue #4231).
class LakePathMark extends Equatable {
  const LakePathMark({required this.label, required this.point});

  final String label;
  final LakeOverlayPoint point;

  @override
  List<Object?> get props => [label, point];
}

/// A dive's path through the lake, drawn as a line coloured by depth.
class LakeOverlayPath extends Equatable {
  const LakeOverlayPath({
    required this.id,
    required this.points,
    this.active = false,
    this.timesSeconds,
    this.marks = const [],
  });

  /// The dive (or route) the path belongs to.
  final String id;
  final List<LakeOverlayPoint> points;

  /// The path being played back: drawn wider, on top of the others.
  final bool active;

  /// Seconds into the dive at each point, for playback; null when the path
  /// has no timeline.
  final List<double>? timesSeconds;

  /// The markers set while the path was recorded.
  final List<LakePathMark> marks;

  /// The point at [fraction] (0..1) of the timeline, interpolated between
  /// the two points around it; null without a timeline or points.
  LakeOverlayPoint? pointAt(double fraction) {
    final times = timesSeconds;
    if (times == null || times.length != points.length || points.isEmpty) {
      return null;
    }
    final start = times.first;
    final span = times.last - start;
    if (span <= 0) return points.first;
    final t = start + span * fraction.clamp(0.0, 1.0);
    var lo = 0;
    var hi = times.length - 1;
    while (hi - lo > 1) {
      final mid = (lo + hi) ~/ 2;
      if (times[mid] <= t) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    final a = points[lo];
    final b = points[hi];
    final dt = times[hi] - times[lo];
    final f = dt <= 0 ? 0.0 : (t - times[lo]) / dt;
    return LakeOverlayPoint(
      longitude: a.longitude + (b.longitude - a.longitude) * f,
      latitude: a.latitude + (b.latitude - a.latitude) * f,
      depthMeters: a.depthMeters + (b.depthMeters - a.depthMeters) * f,
    );
  }

  @override
  List<Object?> get props => [id, points, active, timesSeconds, marks];
}
