import 'dart:math' as math;

import 'package:vector_math/vector_math.dart' as vm;

import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_camera_controller.dart';

/// How much wider than the lake the start view is.
const double _sideMargin = 1.05;

const double _startYaw = math.pi; // north (+Z)

/// The usual downward look, in radians below the horizon.
const double _basePitch = 0.45;

/// How far below the middle of the picture the lake's centre may sit before
/// the camera tilts further down, in radians.
const double _maxCentreBelowMiddle = 15 * math.pi / 180;

/// Where the camera opens when the view is about one spot of the lake: its
/// position and pitch, looking north.
typedef LakeFocusPose = ({vm.Vector3 at, double pitch});

/// The camera a lake with bounds [b] opens with, in a view [aspect] times
/// as wide as it is tall: over the whole lake, or on [focus].
LakeCameraController lakeStartCamera(
  LocalFrame frame,
  LakeBbox b, {
  required double aspect,
  LakeFocusPose? focus,
}) {
  final start = _startPose(frame, b, aspect);
  final at = focus?.at ?? start.at;
  final pitch = focus?.pitch ?? start.pitch;
  return LakeCameraController(
      position: at,
      yaw: _startYaw,
      pitch: pitch,
      speed: 400,
      boostMultiplier: 8,
      lookSensitivity: 0.004,
      movementSmoothing: 0.1,
    )
    ..home = at.clone()
    ..homeYaw = _startYaw
    ..homePitch = pitch
    ..bounds = start.bounds;
}

/// Gives [camera], from [lakeStartCamera], the start pose for a view that is
/// now [aspect] times as wide as it is tall (a turned phone, a resized
/// window). A camera still on its start pose moves along; one the diver
/// moved stays, and keeps the room it had. One that opened on a spot
/// ([focused]) has the same start pose in any shape of the view.
void refitLakeStart(
  LakeCameraController camera,
  LocalFrame frame,
  LakeBbox b, {
  required double aspect,
  bool focused = false,
}) {
  final start = _startPose(frame, b, aspect);
  final moves = camera.atHome;
  final old = camera.bounds ?? start.bounds;
  if (!focused) {
    camera
      ..home = start.at
      ..homePitch = start.pitch;
  }
  camera.bounds = (
    minX: start.bounds.minX,
    maxX: start.bounds.maxX,
    minZ: math.min(old.minZ, start.bounds.minZ),
    maxZ: start.bounds.maxZ,
    maxY: math.max(old.maxY, start.bounds.maxY),
  );
  if (moves && !focused) camera.goHome();
}

/// Where a lake opens and the room the camera has.
///
/// South of the lake, high enough to see all of it, looking north; the
/// camera stays over the lake's extent plus a margin, so it cannot drift
/// off into empty space. A narrow view (an upright phone) starts farther
/// back, so both ends of the lake are in it, but never so far that the far
/// shore is no longer drawn: the ends of a lake too long for that are cut.
///
/// The camera stays at least 2'000 m up, clear of steep shores whose tiles
/// are not loaded yet. Over a small lake that height would put the whole
/// lake below the picture at the usual pitch, so the camera then looks
/// further down, just enough to keep the lake's centre in the picture.
({
  vm.Vector3 at,
  double pitch,
  ({double minX, double maxX, double minZ, double maxZ, double maxY}) bounds,
})
_startPose(LocalFrame frame, LakeBbox b, double aspect) {
  final (westX, southZ) = frame.toLocal(b.west, b.south);
  final (eastX, northZ) = frame.toLocal(b.east, b.north);
  final halfX = (eastX - westX).abs() / 2;
  final halfZ = (northZ - southZ).abs() / 2;
  final reach = math.max(halfX, halfZ);
  final height = math.max(2000.0, reach * 0.6);
  final south = halfZ + reach * 0.6;
  final centreBelow = math.atan2(height, south);
  final pitch = -math.max(_basePitch, centreBelow - _maxCentreBelowMiddle);
  final down = math.sin(-pitch), north = math.cos(pitch);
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
  return (
    at: start,
    pitch: pitch,
    bounds: (
      minX: -halfX - margin,
      maxX: halfX + margin,
      minZ: start.z - margin,
      maxZ: halfZ + margin,
      maxY: math.max(15000.0, start.y * 1.5),
    ),
  );
}
