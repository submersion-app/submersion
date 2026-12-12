import 'dart:math' as math;

import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/nav_track/domain/entities/nav_track_point.dart';
import 'package:submersion/features/nav_track/domain/nav_track_corrector.dart';
import 'package:submersion/features/nav_track/domain/nav_track_georef.dart';

/// The rotation and scale that put a dead-reckoned route's end on the
/// dive's exit GPS fix (issue #4235).
///
/// A route reckoned from IMU data afterwards (a Suunto Nautic's
/// `DiveRoute`) picks up heading drift and a wrong speed estimate, which
/// turn and shrink or stretch the whole track by a different amount on
/// every dive. Two known places pin both down: the route's origin, which
/// is the entry fix, and the surface fix taken after the ascent. The
/// result is stored as the route's own [NavTrackCorrection.headingOffsetDeg]
/// and [NavTrackCorrection.scaleFactor], so the alignment page shows it and
/// the diver can still adjust it.
class NavTrackExitFixFit {
  const NavTrackExitFixFit._({
    required this.headingOffsetDeg,
    required this.scaleFactor,
  });

  /// Clockwise rotation in degrees, -180 to 180 like the alignment page's
  /// rotation control.
  final double headingOffsetDeg;

  /// Within [NavTrackCorrection.minScaleFactor] to
  /// [NavTrackCorrection.maxScaleFactor].
  final double scaleFactor;

  /// How far, in metres, the exit fix must be from the entry and the
  /// recorded end from the recorded start before a fit is trusted. A
  /// surface fix can be 5 to 10 m out; over 40 m that turns the route by
  /// at most about 15 degrees, while a dive that ends back near its entry
  /// would let the same scatter spin it any way at all.
  static const double minBaselineMetres = 40;

  /// The correction that ends [points] at [exitFix], with the route's local
  /// (0, 0) at [origin], or null when the two cannot pin it down: either
  /// end too close to its start (see [minBaselineMetres]), a route that
  /// starts at least as far from [origin] as [exitFix] is (two sizes would
  /// fit), or a scale outside the range a diver can set, which means a bad
  /// fix rather than drift.
  ///
  /// Solved in [NavTrackCorrector.apply]'s own frame: the rotation turns
  /// every raw point about (0, 0), then the scale grows the active range
  /// about its first sample, so the fit lands the active range's last
  /// sample, not a trailing GPS-fix run, on the exit fix.
  static NavTrackExitFixFit? fit(
    List<NavTrackPoint> points, {
    required GeoPoint origin,
    required GeoPoint exitFix,
  }) {
    if (points.length < 2) return null;
    final range = NavTrackCorrector.activeRange(points);
    final start = points[range.start];
    final end = points[range.end];
    final target = offsetFromAnchor(origin, exitFix);

    final dEast = end.east - start.east;
    final dNorth = end.north - start.north;
    final recordedSpan = math.sqrt(dEast * dEast + dNorth * dNorth);
    final targetDistance = math.sqrt(
      target.east * target.east + target.north * target.north,
    );
    if (recordedSpan < minBaselineMetres ||
        targetDistance < minBaselineMetres) {
      return null;
    }

    // The corrected end is R(start + k * d), so its distance from (0, 0)
    // fixes the scale k on its own: |start + k * d| = |target|, a quadratic
    // in k. While the start sits nearer the origin than the exit fix does,
    // its constant term is negative and exactly one root is positive. A
    // start at or beyond the exit fix's distance gives two positive roots
    // (or none) and nothing to choose between them, so no fit.
    final a = dEast * dEast + dNorth * dNorth;
    final b = 2 * (start.east * dEast + start.north * dNorth);
    final c =
        start.east * start.east +
        start.north * start.north -
        targetDistance * targetDistance;
    if (c >= 0) return null;
    final discriminant = b * b - 4 * a * c;
    final scale = (-b + math.sqrt(discriminant)) / (2 * a);
    if (!scale.isFinite ||
        scale < NavTrackCorrection.minScaleFactor ||
        scale > NavTrackCorrection.maxScaleFactor) {
      return null;
    }

    // The rotation then turns that scaled end onto the target's bearing.
    final scaledEast = start.east + scale * dEast;
    final scaledNorth = start.north + scale * dNorth;
    final rotation =
        _bearingDegrees(target.east, target.north) -
        _bearingDegrees(scaledEast, scaledNorth);
    return NavTrackExitFixFit._(
      headingOffsetDeg: _normalize(rotation),
      scaleFactor: scale,
    );
  }

  /// Compass bearing of (east, north), 0 = north, clockwise.
  static double _bearingDegrees(double east, double north) =>
      math.atan2(east, north) * 180 / math.pi;

  /// [degrees] folded into -180 to 180.
  static double _normalize(double degrees) {
    var d = degrees % 360;
    if (d > 180) d -= 360;
    return d;
  }
}
