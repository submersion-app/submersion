import 'dart:math' as math;

import 'package:submersion/features/lake_map/domain/terrain/terrain_lod_selector.dart';

/// The furthest a looked-at point counts from the point below the camera.
/// A look towards the horizon meets the water many kilometres away, where
/// the diver sees next to nothing of it.
const double kLookReachMeters = 6000;

/// Where a camera at [eye] looking along [forward] looks on the water
/// (y = 0), as local (x, z): the point where its view axis meets the
/// surface, no further than [reach] from the point below it. Looking level
/// or up, or from under the water, it is the point below the camera.
(double, double) waterLookPoint(
  Vec3 eye,
  Vec3 forward, {
  double reach = kLookReachMeters,
}) {
  if (eye.y <= 0 || forward.y >= 0) return (eye.x, eye.z);
  final t = eye.y / -forward.y;
  var dx = forward.x * t, dz = forward.z * t;
  final far = math.sqrt(dx * dx + dz * dz);
  if (far > reach) {
    dx *= reach / far;
    dz *= reach / far;
  }
  return (eye.x + dx, eye.z + dz);
}
