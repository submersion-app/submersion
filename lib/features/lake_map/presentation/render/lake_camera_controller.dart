import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_scene/scene.dart';
import 'package:vector_math/vector_math.dart' as vm;

import 'package:submersion/features/lake_map/presentation/render/lake_flight.dart';

/// The 3D lake map's camera: a [FlyCameraController] with map-like touch and
/// wheel input on top of the keyboard. One finger (left mouse button) looks
/// around, a pinch (mouse wheel) moves towards the point between the fingers
/// (under the pointer), a two-finger drag (middle mouse button) grabs the map
/// and moves the camera horizontally, and turning two fingers turns the map.
/// Step sizes follow the clearance above the terrain, so the camera crosses a
/// lake quickly from high up and moves finely near the lake bed.
class LakeCameraController extends FlyCameraController {
  LakeCameraController({
    super.position,
    super.yaw,
    super.pitch,
    super.speed,
    super.boostMultiplier,
    super.lookSensitivity,
    super.movementSmoothing,
  });

  /// Set while the middle mouse button is held: a drag then grabs the map
  /// and moves the camera horizontally instead of turning the view.
  bool grabPan = false;

  /// User preference: reverse horizontal / vertical drag directions for
  /// looking. Reversed is the default: testers found
  /// it more natural (content follows the finger).
  bool invertX = true;
  bool invertY = true;

  /// User preference for the map grab (two fingers, middle mouse button),
  /// separate from [invertX] and [invertY]: by default the map follows the
  /// fingers like a grabbed sheet; set to move it the other way.
  bool invertGrab = false;

  Offset _oriented(Offset d) =>
      Offset(invertX ? -d.dx : d.dx, invertY ? -d.dy : d.dy);

  LakeFlight? _flight;

  /// The pose the last flight step set, to turn by the difference only.
  LakePose? _flightPose;

  /// Whether a [flyTo] flight is under way.
  bool get flying => _flight != null;

  /// Flies to look at local point [target] from [distance] metres back along
  /// the current heading and [height] metres above the water surface. Any
  /// input takes the camera back from the flight.
  void flyTo(vm.Vector3 target, {double height = 160, double distance = 320}) {
    final now = _pose();
    final heading = vm.Vector3(-math.sin(now.yaw), 0, -math.cos(now.yaw));
    final end = target - heading * distance
      ..y = height;
    _fly((
      position: end,
      yaw: now.yaw,
      pitch: -math.atan2(height - target.y, distance),
    ));
  }

  /// Flies back to [home], looking along [homeYaw] and [homePitch]: after
  /// turning the map, putting back the position alone could leave the view
  /// facing away from the lake.
  void flyHome() {
    final h = home;
    if (h == null) return;
    _fly((position: h.clone(), yaw: homeYaw, pitch: homePitch));
  }

  /// The camera's current pose, read from its view direction.
  LakePose _pose() {
    final f = forward;
    return (
      position: position,
      yaw: math.atan2(-f.x, -f.z),
      pitch: math.asin(f.y.clamp(-1.0, 1.0)),
    );
  }

  void _fly(LakePose to) {
    final from = _pose();
    _flightPose = from;
    _flight = LakeFlight(from: from, to: to);
  }

  /// Moves the camera along the flight by [dt] seconds; call once per frame
  /// before [update]. False when no flight is under way.
  bool advanceFlight(double dt) {
    final flight = _flight;
    final last = _flightPose;
    if (flight == null || last == null) return false;
    final pose = flight.step(dt);
    position = pose.position;
    look(
      Offset(
        (pose.yaw - last.yaw) / lookSensitivity,
        -(pose.pitch - last.pitch) / lookSensitivity,
      ),
    );
    _flightPose = pose;
    if (flight.done) stopFlight();
    return true;
  }

  /// Ends a flight where it is, for input or another camera move.
  void stopFlight() {
    _flight = null;
    _flightPose = null;
  }

  @override
  void handleDragUpdate(Offset delta) {
    stopFlight();
    if (!grabPan) {
      super.handleDragUpdate(_oriented(delta));
      return;
    }
    _grab(delta);
  }

  /// Terrain height (local y) under a local point, null where nothing is
  /// loaded; set by the view so the grab can measure what it is pulling.
  double? Function(double x, double z)? groundAt;

  /// Reference distance for the grab: the height above the terrain right
  /// below the camera (lake bed under water, bed seen through the water from
  /// above), at least 15 m. It changes slowly while gliding, unlike the
  /// distance along the view ray, which in a cross-section view jumps
  /// between a near slope, a far one and nothing as the view tilts (screen
  /// recording: up to 20 times the speed for the same finger travel).
  double _clearance() {
    final p = position;
    final g = groundAt?.call(p.x, p.z);
    final h = g == null ? p.y.abs() : p.y - g;
    return math.max(h, 15.0);
  }

  /// Reference of the gesture in progress (grab, pinch, wheel), fixed when
  /// it starts and eased towards the current clearance, so equal swipes and
  /// pinches carry equally far. Zoom used the depth below the surface before:
  /// 14 m deep it crawled, 67 m deep it raced, wherever the bed was.
  double? _grabRef;
  final Stopwatch _sinceGrab = Stopwatch();

  double _grabDistance() {
    final target = _clearance();
    final ref = _grabRef;
    final newGesture =
        ref == null ||
        !_sinceGrab.isRunning ||
        _sinceGrab.elapsedMilliseconds > 200;
    _sinceGrab
      ..reset()
      ..start();
    _grabRef = newGesture ? target : ref + (target - ref) * 0.05;
    if (newGesture) _grabPlaneY = null;
    return _grabRef!;
  }

  /// Height (local y) of the ground spot under the fingers, fixed for the
  /// gesture: the grab keeps that spot under the fingers.
  double? _grabPlaneY;

  /// First terrain point along [dir] from the eye: steps outwards, then
  /// halves the last step a dozen times, so the point lies on the ground
  /// (a plain 10 % step could land a hundred metres past it, which shifted
  /// the spot a rotation turns around).
  vm.Vector3? _hit(vm.Vector3 dir) {
    final query = groundAt;
    if (query == null) return null;
    bool below(double t) {
      final p = position + dir * t;
      final g = query(p.x, p.z);
      return g != null && p.y <= g;
    }

    var lo = 0.0;
    var t = 2.0;
    while (t < 20000) {
      if (below(t)) {
        var hi = t;
        for (var i = 0; i < 12; i++) {
          final mid = (lo + hi) / 2;
          if (below(mid)) {
            hi = mid;
          } else {
            lo = mid;
          }
        }
        return position + dir * hi;
      }
      lo = t;
      t *= 1.1;
    }
    return null;
  }

  /// Horizontal camera move that keeps the ground under the screen point
  /// [p1] (moved by [d] since the last event) under it: both rays meet the
  /// grab plane, and the camera moves by the difference. Null when a ray
  /// misses the plane (towards the sky, parallel to it) or nothing is known.
  vm.Vector3? _planeGrab(Offset? p1, Offset d) {
    if (p1 == null) return null;
    final planeY = _grabPlaneY ??= (() {
      final hit = _hit(rayThrough(p1));
      if (hit != null) return hit.y;
      final below = groundAt?.call(position.x, position.z);
      return below;
    })();
    if (planeY == null) return null;
    vm.Vector3? onPlane(Offset p) {
      final r = rayThrough(p);
      if (r.y.abs() < 1e-4) return null;
      final t = (planeY - position.y) / r.y;
      if (t <= 0) return null;
      return position + r * t;
    }

    final g0 = onPlane(p1 - d);
    final g1 = onPlane(p1);
    if (g0 == null || g1 == null) return null;
    final move = g0 - g1;
    return vm.Vector3(move.x, 0, move.z);
  }

  /// Moves the camera horizontally so the ground follows a drag of [delta]
  /// screen pixels.
  void _grab(Offset delta) {
    final d = invertGrab ? -delta : delta;
    final flatForward = vm.Vector3(forward.x, 0, forward.z);
    final flatRight = vm.Vector3(right.x, 0, right.z);
    if (flatForward.length2 < 1e-6 || flatRight.length2 < 1e-6) return;
    flatForward.normalize();
    flatRight.normalize();
    // Ground metres per screen pixel for a 60 degree field of view, so the
    // point under the cursor roughly follows the mouse.
    final perPixel = _grabDistance() / math.max(viewportSize.height, 1.0) * 1.2;
    // Dragging down pulls the ground towards the viewer (moves forward),
    // dragging right pulls it to the right (moves left).
    var move = flatForward * (d.dy * perPixel) + flatRight * (-d.dx * perPixel);
    // Exact map grab where the spot under the fingers is known: in an
    // oblique view from high above, that spot is kilometres away and the
    // clearance-based step above crawled. Kept between that step and eight
    // times it, so it is never slower than before and does not race off
    // near the horizon.
    final exact = _planeGrab(zoomFocus, d);
    final base = move.length;
    if (exact != null && exact.length > 1e-9 && base > 0) {
      move = exact.normalized() * exact.length.clamp(base, base * 8);
    }
    position = position + move;
  }

  /// Screen point (viewport pixels) a zoom heads for: the middle between
  /// the fingers, or the mouse pointer for the wheel; null = straight ahead.
  /// Zooming towards it keeps that spot under the fingers and steers the
  /// glide, the way map apps zoom.
  Offset? zoomFocus;

  /// Vertical field of view of the camera, radians.
  double fovY = 60 * math.pi / 180;

  /// Screen point (viewport pixels) of the local point [p], or null when it
  /// lies behind the eye or the viewport has no size. The inverse of
  /// [rayThrough], used to place dive site markers over the scene.
  Offset? project(vm.Vector3 p) {
    final size = viewportSize;
    if (size.width <= 0 || size.height <= 0) return null;
    final f = forward;
    final worldUp = vm.Vector3(0, 1, 0);
    final up = worldUp - f * f.dot(worldUp);
    if (up.length2 < 1e-9) return null;
    up.normalize();
    final v = p - position;
    final depth = v.dot(f);
    if (depth <= 1e-6) return null;
    final t = math.tan(fovY / 2);
    final nx = v.dot(right) / (depth * t * size.width / size.height);
    final ny = v.dot(up) / (depth * t);
    return Offset((nx + 1) / 2 * size.width, (1 - ny) / 2 * size.height);
  }

  /// Unit direction from the eye through screen point [p].
  vm.Vector3 rayThrough(Offset? p) {
    final size = viewportSize;
    final f = forward;
    if (p == null || size.width <= 0 || size.height <= 0) return f;
    final nx = 2 * p.dx / size.width - 1;
    final ny = 1 - 2 * p.dy / size.height;
    final t = math.tan(fovY / 2);
    // Screen up: world up made perpendicular to the view, independent of the
    // frame's handedness. `right` is screen right (the grab relies on it).
    final worldUp = vm.Vector3(0, 1, 0);
    final up = worldUp - f * f.dot(worldUp);
    if (up.length2 < 1e-9) return f;
    up.normalize();
    final dir = f + right * (nx * t * size.width / size.height) + up * (ny * t);
    return dir.normalized();
  }

  /// Set while a two-finger rotation has snapped in: zoom and grab pause
  /// for that gesture, since turning fingers also change their spread and
  /// their centre a little, and all three at once made the map jittery.
  bool rotating = false;

  @override
  void handleScaleUpdate(double scaleFactor, Offset focalDelta) {
    stopFlight();
    if (rotating) return;
    if (scaleFactor > 0 && scaleFactor != 1.0) {
      // Spread (factor > 1) moves towards the point between the fingers,
      // pinch moves away from it.
      final step = math.log(scaleFactor) * _grabDistance() * 2.5;
      position = position + rayThrough(zoomFocus) * step;
    }
    // Moving both fingers together grabs the map, like the middle button.
    if (focalDelta != Offset.zero) _grab(focalDelta);
  }

  /// Ground spot the map turns around, fixed for one rotation gesture.
  vm.Vector3? _rotationPivot;

  /// Ends a rotation gesture (fingers lifted or a third one added).
  void endRotation() => _rotationPivot = null;

  /// Turns the map by [screenAngle] radians (the angle the two fingers
  /// turned on screen, clockwise positive) around the ground spot between
  /// the fingers, the way map apps rotate: the camera circles that spot and
  /// its view turns with it, so the spot stays under the fingers.
  void rotateMap(double screenAngle) {
    if (screenAngle == 0 || !screenAngle.isFinite) return;
    stopFlight();
    // Content follows the fingers: a clockwise turn on screen turns the
    // view to the left.
    final d = -screenAngle;
    final pivot = _rotationPivot ??= _hit(rayThrough(zoomFocus));
    if (pivot != null) {
      final off = position - pivot;
      final c = math.cos(d), s = math.sin(d);
      // Same rotation the view direction makes when its yaw grows by d.
      position =
          pivot +
          vm.Vector3(off.x * c + off.z * s, off.y, -off.x * s + off.z * c);
    }
    look(Offset(d / lookSensitivity, 0));
  }

  /// Whether the wheel zooms on its own. Off inside a scrolling page, where
  /// the wheel scrolls the page and zooms only with Ctrl or Cmd held.
  bool scrollZooms = true;

  /// Ctrl or Cmd held right now.
  static bool zoomModifierHeld() {
    final keyboard = HardwareKeyboard.instance;
    return keyboard.isControlPressed || keyboard.isMetaPressed;
  }

  /// Where the Home key puts the camera back.
  vm.Vector3? home;

  /// The view direction at [home].
  double homeYaw = 0;
  double homePitch = 0;

  /// Allowed camera area (local x/z, metres) and ceiling; null = unbounded.
  ({double minX, double maxX, double minZ, double maxZ, double maxY})? bounds;

  /// Keeps the camera inside [bounds], so it never drifts off the data.
  void clampToBounds() {
    final b = bounds;
    if (b == null) return;
    final p = position;
    if (!p.x.isFinite || !p.y.isFinite || !p.z.isFinite) {
      if (home != null) position = home!;
      return;
    }
    final c = vm.Vector3(
      p.x.clamp(b.minX, b.maxX),
      math.min(p.y, b.maxY),
      p.z.clamp(b.minZ, b.maxZ),
    );
    if (c != p) position = c;
  }

  /// Whether a key pressed now belongs to a shortcut of the app or the
  /// system (Cmd+W, Ctrl+Shift+D) and not to the camera.
  static bool _shortcutHeld() =>
      zoomModifierHeld() || HardwareKeyboard.instance.isAltPressed;

  @override
  bool handleKeyEvent(KeyEvent event) {
    // A key released still ends its movement, whatever is held with it.
    if (event is! KeyUpEvent && _shortcutHeld()) {
      // macOS reports no release of a letter while Cmd is held: a key held
      // from before would keep the camera flying.
      if (HardwareKeyboard.instance.isMetaPressed) releaseInput();
      return false;
    }
    if (event is KeyDownEvent) stopFlight();
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.home &&
        home != null) {
      flyHome();
      return true;
    }
    return super.handleKeyEvent(event);
  }

  @override
  void handleScroll(double scrollDelta) {
    if (!scrollZooms && !zoomModifierHeld()) return;
    stopFlight();
    position =
        position +
        rayThrough(zoomFocus) * (-scrollDelta / 100 * _grabDistance() * 0.3);
  }
}
