import 'dart:math' as math;
import 'dart:ui';

import 'package:submersion/features/dive_log/data/services/profile_surface_lead_in.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/presentation/utils/profile_time_domain.dart';

/// The axes and depth line of the dive list's mini profile
/// (`DiveProfileMiniChart`), shared with the dot that marks the profile
/// cursor on it (issue #5223), so the dot always lands on the drawn curve.
class MiniProfileGeometry {
  MiniProfileGeometry._({
    required this.minX,
    required this.maxX,
    required this.depthScale,
    required this.leadIn,
    required List<DiveProfilePoint> line,
  }) : _line = line;

  factory MiniProfileGeometry.of(List<DiveProfilePoint> profile) {
    final domain = profileTimeDomain(profile);
    final leadIn = shouldDrawSurfaceLeadIn(profile);
    final deepest = profile.isEmpty
        ? 0.0
        : profile.map((p) => p.depth).reduce(math.max);
    return MiniProfileGeometry._(
      minX: domain.min.toDouble(),
      maxX: domain.max.toDouble(),
      depthScale: deepest * 1.1,
      leadIn: leadIn,
      line: [
        if (leadIn) const DiveProfilePoint(timestamp: 0, depth: 0),
        ...profile,
      ],
    );
  }

  /// The time axis, in seconds.
  final double minX;
  final double maxX;

  /// The depth at the bottom edge: the deepest sample plus 10% headroom. The
  /// chart draws depth negated, so its y axis runs from `-depthScale` to 0.
  final double depthScale;

  /// Whether the line descends from the surface at t=0 (issue #684).
  final bool leadIn;

  /// The points the chart joins with straight segments.
  final List<DiveProfilePoint> _line;

  /// The second of the dive under [dx] in a box [width] wide, clamped to the
  /// time axis.
  int secondsAtX(double dx, double width) {
    if (width <= 0) return minX.round();
    final fraction = (dx / width).clamp(0.0, 1.0);
    return (minX + fraction * (maxX - minX)).round();
  }

  /// Where the depth line sits at [seconds] in a box of [size], clamped to
  /// the ends of the line.
  Offset dotOffset(int seconds, Size size) {
    if (_line.isEmpty) return Offset.zero;
    final t = seconds
        .clamp(_line.first.timestamp, _line.last.timestamp)
        .toDouble();
    final span = maxX - minX;
    final x = span <= 0 ? 0.0 : (t - minX) / span * size.width;
    final depth = _depthAt(t);
    final y = depthScale <= 0 ? 0.0 : depth / depthScale * size.height;
    return Offset(x, y);
  }

  double _depthAt(double t) {
    for (var i = 1; i < _line.length; i++) {
      final b = _line[i];
      if (t > b.timestamp) continue;
      final a = _line[i - 1];
      final gap = b.timestamp - a.timestamp;
      if (gap <= 0) return b.depth;
      return a.depth + (b.depth - a.depth) * (t - a.timestamp) / gap;
    }
    return _line.last.depth;
  }
}
