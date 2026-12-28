import 'dart:math' as math;

import 'package:vector_math/vector_math.dart' as vm;

import 'package:submersion/features/lake_map/domain/entities/lake_overlay.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_camera_controller.dart';

/// How much wider than the lake the start view is.
const double _sideMargin = 1.05;

const double _startYaw = math.pi; // north (+Z)

/// The usual downward look, in radians below the horizon.
const double _startDown = 0.45;

/// How far below the middle of the picture the lake's middle may sit before
/// the camera looks further down, in radians.
const double _maxMiddleBelow = 15 * math.pi / 180;

/// Camera height above the water and distance south of a focus point,
/// metres: close enough to see the surroundings of a site, far enough to
/// see the lake bed around it.
const double _focusHeight = 160;
const double _focusDistance = 320;

/// The camera a lake with bounds [b] opens with, in a view [aspect] times
/// as wide as it is tall.
///
/// With a [focus] it starts just south of that point, looking at it, in
/// terrain drawn [exaggeration] times as deep. A [ceiling] keeps it lower
/// than the box alone would.
LakeCameraController lakeStartCamera(
  LocalFrame frame,
  LakeBbox b, {
  required double aspect,
  LakeOverlayPoint? focus,
  double exaggeration = 1,
  double? ceiling,
}) {
  final lake = _startPose(frame, b, aspect);
  final start = focus == null ? lake : _focusPose(frame, focus, exaggeration);
  return LakeCameraController(
      position: start.at,
      yaw: _startYaw,
      pitch: start.pitch,
      speed: 400,
      boostMultiplier: 8,
      lookSensitivity: 0.004,
      movementSmoothing: 0.1,
    )
    ..home = start.at
    ..homeYaw = _startYaw
    ..homePitch = start.pitch
    ..bounds = _under(lake.bounds, ceiling);
}

/// [bounds] no higher than [ceiling], for a terrain with a ceiling of its
/// own (see `TerrainWorld.ceilingM`).
_Bounds _under(_Bounds bounds, double? ceiling) =>
    ceiling == null || bounds.maxY <= ceiling
    ? bounds
    : (
        minX: bounds.minX,
        maxX: bounds.maxX,
        minZ: bounds.minZ,
        maxZ: bounds.maxZ,
        maxY: ceiling,
      );

({vm.Vector3 at, double pitch, _Bounds? bounds}) _focusPose(
  LocalFrame frame,
  LakeOverlayPoint focus,
  double exaggeration,
) {
  final (x, z) = frame.toLocal(focus.longitude, focus.latitude);
  return (
    at: vm.Vector3(x, _focusHeight, z - _focusDistance),
    pitch: -math.atan2(
      _focusHeight + focus.depthMeters * exaggeration,
      _focusDistance,
    ),
    bounds: null,
  );
}

typedef _Bounds = ({
  double minX,
  double maxX,
  double minZ,
  double maxZ,
  double maxY,
});

/// Gives [camera], from [lakeStartCamera], the start pose for a view that is
/// now [aspect] times as wide as it is tall (a turned phone, a resized
/// window). A camera still on its start pose moves along; one the diver
/// moved stays, and keeps the room it had. One that started at a point of
/// the lake ([atFocus]) has the same start pose in every view.
void refitLakeStart(
  LakeCameraController camera,
  LocalFrame frame,
  LakeBbox b, {
  required double aspect,
  bool atFocus = false,
  double? ceiling,
}) {
  final start = _startPose(frame, b, aspect);
  final moves = camera.atHome;
  final old = camera.bounds ?? start.bounds;
  camera.bounds = _under((
    minX: start.bounds.minX,
    maxX: start.bounds.maxX,
    minZ: math.min(old.minZ, start.bounds.minZ),
    maxZ: start.bounds.maxZ,
    maxY: math.max(old.maxY, start.bounds.maxY),
  ), ceiling);
  if (atFocus) return;
  camera
    ..home = start.at
    ..homePitch = start.pitch;
  if (moves) {
    camera.goHome();
  } else if (camera.flyingHome) {
    // On its way there: on to the new pose instead of the old one.
    camera.flyHome();
  }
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
/// lake below the picture at the usual look, so the camera then looks
/// further down, just enough to keep the lake's middle in the picture.
({vm.Vector3 at, double pitch, _Bounds bounds}) _startPose(
  LocalFrame frame,
  LakeBbox b,
  double aspect,
) {
  final (westX, southZ) = frame.toLocal(b.west, b.south);
  final (eastX, northZ) = frame.toLocal(b.east, b.north);
  final halfX = (eastX - westX).abs() / 2;
  final halfZ = (northZ - southZ).abs() / 2;
  final reach = math.max(halfX, halfZ);
  final height = math.max(2000.0, reach * 0.6);
  final south = halfZ + reach * 0.6;
  final pitch = -math.max(
    _startDown,
    math.atan2(height, south) - _maxMiddleBelow,
  );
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
