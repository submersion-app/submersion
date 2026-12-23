import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_scene/scene.dart';
import 'package:vector_math/vector_math.dart' as vm;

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

  @override
  void handleDragUpdate(Offset delta) {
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

  /// Where the Home key or button puts the camera back; [setHome] also
  /// records the view's direction there, which [goHome] restores with it.
  vm.Vector3? home;
  double? _homeYaw;
  double? _homePitch;

  /// The yaw and pitch the view is turning to. [FlyCameraController] keeps
  /// its own private, so they are mirrored here from [look], starting from
  /// the view's direction before the first turn (the two agree until then).
  double? _yawGoal;
  double? _pitchGoal;

  void _seedGoals() {
    if (_yawGoal != null) return;
    final f = forward;
    _yawGoal = math.atan2(-f.x, -f.z);
    _pitchGoal = math.asin(f.y.clamp(-1.0, 1.0));
  }

  @override
  void look(Offset delta) {
    _seedGoals();
    _yawGoal = _yawGoal! + delta.dx * lookSensitivity;
    _pitchGoal = (_pitchGoal! - delta.dy * lookSensitivity).clamp(
      -pitchLimit,
      pitchLimit,
    );
    super.look(delta);
  }

  /// Makes the camera's current position and direction its [home].
  void setHome() {
    home = position;
    _seedGoals();
    _homeYaw = _yawGoal;
    _homePitch = _pitchGoal;
  }

  /// Puts the camera back at [home], facing the way it did there (the
  /// shorter way round): a diver lost in the lake comes back to the view
  /// the map opened with, not to its spot facing elsewhere.
  void goHome() {
    final h = home;
    if (h == null) return;
    position = h;
    final yaw = _homeYaw, pitch = _homePitch;
    if (yaw == null || pitch == null || lookSensitivity == 0) return;
    _seedGoals();
    var turn = (yaw - _yawGoal!) % (2 * math.pi);
    if (turn > math.pi) turn -= 2 * math.pi;
    look(
      Offset(turn / lookSensitivity, (_pitchGoal! - pitch) / lookSensitivity),
    );
  }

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

  /// Height kept above the terrain, and above the water surface where no
  /// terrain is known, metres.
  static const double clearance = 3;

  /// The camera's height when [keepAboveGround] last let it be.
  double? _heldHeight;

  /// Keeps the camera above the terrain. Where none is known (beside the
  /// surveyed area, or its tile is still loading) nothing else would hold it
  /// up, and a pinch, the wheel or a key could take it hundreds of metres
  /// below the lake: there it stays above the water surface, or, already
  /// under water, no lower than it was.
  void keepAboveGround() {
    final p = position;
    final ground = groundAt?.call(p.x, p.z);
    final floor = ground != null
        ? ground + clearance
        : math.min(_heldHeight ?? clearance, clearance);
    if (p.y < floor) position = vm.Vector3(p.x, floor, p.z);
    _heldHeight = math.max(p.y, floor);
  }

  /// Whether a key pressed now belongs to a shortcut of the app or the
  /// system rather than to the flight.
  static bool _shortcutHeld() =>
      zoomModifierHeld() || HardwareKeyboard.instance.isAltPressed;

  @override
  bool handleKeyEvent(KeyEvent event) {
    if (event is! KeyUpEvent && _shortcutHeld()) {
      // While Cmd is held macOS reports no key's release: a key held before
      // it would keep the camera flying.
      if (HardwareKeyboard.instance.isMetaPressed) releaseInput();
      return false;
    }
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.home &&
        home != null) {
      goHome();
      return true;
    }
    return super.handleKeyEvent(event);
  }

  @override
  void handleScroll(double scrollDelta) {
    if (!scrollZooms && !zoomModifierHeld()) return;
    position =
        position +
        rayThrough(zoomFocus) * (-scrollDelta / 100 * _grabDistance() * 0.3);
  }
}
