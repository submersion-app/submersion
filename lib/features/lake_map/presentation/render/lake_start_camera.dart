import 'dart:math' as math;

import 'package:vector_math/vector_math.dart' as vm;

import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_camera_controller.dart';

/// The camera a lake with bounds [b] opens with.
///
/// South of the lake, high enough to see all of it, looking north; the
/// camera stays over the lake's extent plus a margin, so it cannot drift
/// off into empty space.
LakeCameraController lakeStartCamera(LocalFrame frame, LakeBbox b) {
  final (westX, southZ) = frame.toLocal(b.west, b.south);
  final (eastX, northZ) = frame.toLocal(b.east, b.north);
  final halfX = (eastX - westX).abs() / 2;
  final halfZ = (northZ - southZ).abs() / 2;
  final reach = math.max(halfX, halfZ);
  const startYaw = math.pi; // north (+Z)
  const startPitch = -0.45;
  final start = vm.Vector3(
    0,
    math.max(2000.0, reach * 0.6),
    -(halfZ + reach * 0.6),
  );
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
      minZ: -halfZ - margin - reach * 0.6,
      maxZ: halfZ + margin,
      maxY: math.max(15000.0, start.y * 1.5),
    );
}
