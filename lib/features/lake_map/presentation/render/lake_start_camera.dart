import 'dart:math' as math;

import 'package:vector_math/vector_math.dart' as vm;

import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_camera_controller.dart';

/// How much wider than the lake the start view is.
const double _sideMargin = 1.05;

/// The camera a lake with bounds [b] opens with, in a view [aspect] times
/// as wide as it is tall.
///
/// South of the lake, high enough to see all of it, looking north; the
/// camera stays over the lake's extent plus a margin, so it cannot drift
/// off into empty space. A narrow view (an upright phone) starts farther
/// back, so both ends of the lake are in it, but never so far that the far
/// shore is no longer drawn: the ends of a lake too long for that are cut.
LakeCameraController lakeStartCamera(
  LocalFrame frame,
  LakeBbox b, {
  required double aspect,
}) {
  final (westX, southZ) = frame.toLocal(b.west, b.south);
  final (eastX, northZ) = frame.toLocal(b.east, b.north);
  final halfX = (eastX - westX).abs() / 2;
  final halfZ = (northZ - southZ).abs() / 2;
  final reach = math.max(halfX, halfZ);
  const startYaw = math.pi; // north (+Z)
  const startPitch = -0.45;
  final height = math.max(2000.0, reach * 0.6);
  final south = halfZ + reach * 0.6;
  final down = math.sin(-startPitch), north = math.cos(startPitch);
  // Distance along the view to the lake's middle, and to its far shore.
  final middle = south * north + height * down;
  final farShore = middle + halfZ * north;
  // Half the width the view shows, per metre of that distance.
  final shown = math.tan(LakeCameraController.lakeFovY / 2) * aspect;
  final needed = shown > 0 ? halfX * _sideMargin / shown : middle;
  final room = LakeCameraController.viewDistance * 0.9 - farShore;
  // Straight back along the view, so the lake stays where it is on screen.
  final back = math.max(0.0, math.min(needed - middle, room));
  final start = vm.Vector3(0, height + back * down, -(south + back * north));
  const margin = 1500.0;
  return LakeCameraController(
      position: start,
      yaw: startYaw,
      pitch: startPitch,
      speed: 400,
      boostMultiplier: 8,
      lookSensitivity: 0.004,
      movementSmoothing: 0.1,
    )
    ..home = start.clone()
    ..homeYaw = startYaw
    ..homePitch = startPitch
    ..bounds = (
      minX: -halfX - margin,
      maxX: halfX + margin,
      minZ: start.z - margin,
      maxZ: halfZ + margin,
      maxY: math.max(15000.0, start.y * 1.5),
    );
}
