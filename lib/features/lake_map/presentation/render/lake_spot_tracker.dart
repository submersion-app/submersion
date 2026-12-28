import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:vector_math/vector_math.dart' as vm;

import 'package:submersion/features/lake_map/domain/entities/lake_spot.dart';
import 'package:submersion/features/lake_map/domain/terrain/ground_height.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_camera_controller.dart';

/// A spot of the terrain and where it shows on the screen.
typedef LakeSpotOnScreen = ({LakeSpot spot, Offset at});

/// Reads the terrain a lake view draws where the diver taps it or holds the
/// mouse pointer (issue #6220), and keeps the tapped [spot] on the screen as
/// the camera moves. [exaggeration] is the one the terrain is drawn with: a
/// spot has its true height.
class LakeSpotTracker {
  LakeSpotTracker({
    required this.frame,
    required this.exaggeration,
    required this.groundOf,
    required this.spot,
  });

  final LocalFrame frame;
  final double exaggeration;

  /// The terrain drawn at a local point.
  final DrawnGround? Function(double x, double z) groundOf;

  /// The tapped spot. The host's: it is not disposed here.
  final ValueNotifier<LakeSpot?> spot;

  /// [spot] on the screen; null without one and while it is out of view.
  final ValueNotifier<LakeSpotOnScreen?> pinned = ValueNotifier(null);

  /// The spot under the mouse pointer.
  final ValueNotifier<LakeSpotOnScreen?> hovered = ValueNotifier(null);

  Offset? _pointer;

  /// The zoom [spot] was last read at, and the spot that reading gave.
  int _readZoom = -1;
  LakeSpot? _read;

  /// What the last press touched; null for the sky.
  ({LakeSpot spot, int zoom})? _pressed;

  LakeSpot? get pressed => _pressed?.spot;

  /// Looks up the terrain at screen point [at].
  void press(LakeCameraController camera, Offset at) =>
      _pressed = _spotAt(camera, at);

  /// Moves [spot] to where the last press was. A tap on the sky leaves it
  /// where it is.
  void tap() {
    final tapped = _pressed;
    if (tapped == null) return;
    _read = tapped.spot;
    _readZoom = tapped.zoom;
    spot.value = tapped.spot;
  }

  /// The spot of the terrain at screen point [at], null where none is drawn.
  LakeSpot? spotAt(LakeCameraController camera, Offset at) =>
      _spotAt(camera, at)?.spot;

  /// The spot of the terrain at a place of the lake, at the water where none
  /// is drawn there.
  LakeSpot spotOver(double longitude, double latitude) {
    final (x, z) = frame.toLocal(longitude, latitude);
    return LakeSpot(
      longitude: longitude,
      latitude: latitude,
      elevationMeters: (groundOf(x, z)?.height ?? 0) / exaggeration,
    );
  }

  /// The mouse pointer is at [at], or gone.
  void hover(LakeCameraController camera, Offset? at) {
    _pointer = at;
    _updateHover(camera);
  }

  /// Follows the camera and the terrain; once per drawn frame.
  void update(LakeCameraController camera) {
    _updateHover(camera);
    var pin = spot.value;
    if (pin == null) {
      pinned.value = null;
      return;
    }
    final (x, z) = frame.toLocal(pin.longitude, pin.latitude);
    final ground = groundOf(x, z);
    if (_read != pin) {
      _read = pin;
      _readZoom = -1;
    }
    // Tapped from afar, the height is a coarse tile's: it sharpens as finer
    // ones come in, and stays when the camera moves away again. A tile
    // built again at the zoom it was read at is followed too: at sea its
    // depths change when a neighbouring grid arrives.
    if (ground != null &&
        (ground.zoom > _readZoom ||
            (ground.zoom == _readZoom &&
                ground.height / exaggeration != pin.elevationMeters))) {
      _readZoom = ground.zoom;
      pin = _read = _spot(x, ground.height, z, at: pin);
      spot.value = pin;
    }
    // On the terrain as it is drawn now, or the dot would float over it.
    final height = ground?.height ?? pin.elevationMeters * exaggeration;
    final at = camera.project(vm.Vector3(x, height, z));
    pinned.value =
        at != null && (Offset.zero & camera.viewportSize).contains(at)
        ? (spot: pin, at: at)
        : null;
  }

  void _updateHover(LakeCameraController camera) {
    final at = _pointer;
    final under = at == null ? null : _spotAt(camera, at);
    hovered.value = at == null || under == null
        ? null
        : (spot: under.spot, at: at);
  }

  ({LakeSpot spot, int zoom})? _spotAt(LakeCameraController camera, Offset at) {
    final hit = camera.groundUnder(at);
    if (hit == null) return null;
    final ground = groundOf(hit.x, hit.z);
    if (ground == null) return null;
    return (spot: _spot(hit.x, ground.height, hit.z), zoom: ground.zoom);
  }

  /// The spot at a local point; one read again keeps the position it has.
  LakeSpot _spot(double x, double y, double z, {LakeSpot? at}) {
    final (longitude, latitude) = at == null
        ? frame.toGeo(x, z)
        : (at.longitude, at.latitude);
    return LakeSpot(
      longitude: longitude,
      latitude: latitude,
      elevationMeters: y / exaggeration,
    );
  }

  void dispose() {
    pinned.dispose();
    hovered.dispose();
  }
}
