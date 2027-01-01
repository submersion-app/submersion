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

  /// Vertical field of view of the lake map, radians.
  static const double lakeFovY = 60 * math.pi / 180;

  /// How far the view draws, metres; the ground is searched for as far.
  static const double viewDistance = 80000;

  /// Closest the camera comes to the terrain below it, metres.
  static const double _groundClearance = 3;

  /// Told of every input and flight that may move the camera, before the
  /// next [update] does: a view that stopped drawing starts again.
  VoidCallback? onInput;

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

  /// Whether a flight ([flyTo] or [flyHome]) is under way.
  bool get flying => _flight != null;

  /// Whether the flight under way goes [home]. It ends on the pose [home]
  /// had when it started: call [flyHome] again after changing that.
  bool get flyingHome => _flyingHome;
  bool _flyingHome = false;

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
    _flyingHome = true;
  }

  /// The yaw that looks north (+Z).
  static const double northYaw = math.pi;

  /// Turns the view to the north around the spot it looks at, which stays in
  /// the middle, keeping its tilt. Where that would take the camera out of
  /// its [bounds], it comes nearer to the spot and looks down on it more; it
  /// turns on the spot where the bounds or the reach of the view leave none.
  void turnNorth() {
    final now = _pose();
    final off = (northYaw - now.yaw) % (2 * math.pi);
    if (math.min(off, 2 * math.pi - off) < 1e-3) return;
    var pivot = lookedAt;
    final position = LakeFlight.circled(now.position, pivot, off);
    if (!_inBounds(position) && !(_inBounds(pivot) && _inTheMiddle(pivot))) {
      pivot = now.position.clone();
    }
    _fly(
      (
        position: LakeFlight.circled(now.position, pivot, off),
        yaw: northYaw,
        pitch: now.pitch,
      ),
      seconds: 0.8,
      pivot: pivot,
    );
  }

  /// Whether the view is centred on [spot]: [lookedAt] is not where it looks
  /// at the sky, or at water too far away.
  bool _inTheMiddle(vm.Vector3 spot) {
    final to = spot - position;
    return to.length > 0 && to.normalized().dot(forward) > 1 - 1e-6;
  }

  /// [pose] on its way around [pivot], brought nearer to it at the same
  /// height where it would leave the [bounds], and tilted by as much as the
  /// spot moves down in the view.
  LakePose _keptAround(vm.Vector3 pivot, LakePose pose) {
    final b = bounds, p = pose.position;
    if (b == null || _inBounds(p) || !_inBounds(pivot)) return pose;
    double room(double from, double to, double min, double max) =>
        to > max || to < min
        ? ((to > max ? max : min) - from) / (to - from)
        : 1;
    final share = math.min(
      room(pivot.x, p.x, b.minX, b.maxX),
      room(pivot.z, p.z, b.minZ, b.maxZ),
    );
    final away = vm.Vector3(p.x - pivot.x, 0, p.z - pivot.z);
    final near = away * share, up = p.y - pivot.y;
    return (
      position: vm.Vector3(pivot.x + near.x, p.y, pivot.z + near.z),
      yaw: pose.yaw,
      // No farther than [look] goes, or the way back would not add up.
      pitch:
          (pose.pitch +
                  math.atan2(up, away.length) -
                  math.atan2(up, near.length))
              .clamp(-pitchLimit, pitchLimit),
    );
  }

  /// The camera's pose, with the direction [look] steers towards: a flight
  /// turns by differences from there.
  LakePose _pose() => (position: position, yaw: _turnYaw, pitch: _turnPitch);

  void _fly(
    LakePose to, {
    double seconds = LakeFlight.usualSeconds,
    vm.Vector3? pivot,
  }) {
    final from = _pose();
    _flyingHome = false;
    _flightPose = from;
    _flight = LakeFlight(from: from, to: to, seconds: seconds, pivot: pivot);
    onInput?.call();
  }

  /// Where the terrain's detail is measured from.
  vm.Vector3 get detailEye => position;

  /// How far ahead [lookedAt] may be on the water, in heights of the camera
  /// above it: an almost level view meets the water far behind the lake.
  static const double _waterReach = 10;

  /// The ground in the middle of the view, or the water there where no ground
  /// is drawn, no farther than [_waterReach]; the spot below the camera when
  /// it looks at the sky.
  vm.Vector3 get lookedAt {
    final hit = _hit(forward);
    if (hit != null) return hit;
    final p = position, f = forward;
    if (p.y > 0 && f.y < -0.01) {
      final ahead = vm.Vector3(f.x, 0, f.z) * (p.y / -f.y);
      final reach = p.y * _waterReach;
      if (ahead.length > reach) ahead.scale(reach / ahead.length);
      return vm.Vector3(p.x + ahead.x, 0, p.z + ahead.z);
    }
    return vm.Vector3(p.x, groundAt?.call(p.x, p.z) ?? 0, p.z);
  }

  /// The spot of the drawn terrain under screen point [p]; null over the sky
  /// and where no terrain is drawn.
  vm.Vector3? groundUnder(Offset p) => _hit(rayThrough(p));

  /// The spot at height [y] under screen point [p]; null where the view goes
  /// the other way, or meets it only near the horizon.
  vm.Vector3? meetsLevel(Offset p, double y) {
    final eye = position, ray = rayThrough(p);
    if (ray.y.abs() < 1e-4) return null;
    final t = (y - eye.y) / ray.y;
    return t <= 0 || t > viewDistance ? null : eye + ray * t;
  }

  /// Moves the camera [distance] metres back from [target], or as far as
  /// [bounds] allow, looking at it along the current heading, at least a
  /// little from above.
  void lookAtFrom(vm.Vector3 target, double distance) {
    stopFlight();
    final pitch = math.min(_turnPitch, -0.3);
    look(Offset(0, (_turnPitch - pitch) / lookSensitivity));
    final flat = math.cos(pitch);
    final back = vm.Vector3(
      math.sin(_turnYaw) * flat,
      -math.sin(pitch),
      math.cos(_turnYaw) * flat,
    );
    // Shortened rather than clamped afterwards, which would aim it past the
    // target.
    var length = distance;
    void limit(double from, double step, double min, double max) {
      if (step.abs() < 1e-9) return;
      final room = ((step > 0 ? max : min) - from) / step;
      length = math.min(length, math.max(0, room));
    }

    if (bounds case final b?) {
      limit(target.x, back.x, b.minX, b.maxX);
      limit(target.y, back.y, double.negativeInfinity, b.maxY);
      limit(target.z, back.z, b.minZ, b.maxZ);
    }
    position = target + back * length;
  }

  /// Moves the camera along the flight by [dt] seconds; call once per frame
  /// before [update]. False when no flight is under way.
  bool advanceFlight(double dt) {
    final flight = _flight;
    final last = _flightPose;
    if (flight == null || last == null) return false;
    var pose = flight.step(dt);
    if (flight.pivot case final pivot?) pose = _keptAround(pivot, pose);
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
    _flyingHome = false;
  }

  @override
  void handleDragUpdate(Offset delta) {
    onInput?.call();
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

  /// First terrain point along [dir] from the eye, no farther than [reach]:
  /// steps outwards, then halves the last step a dozen times, so the point
  /// lies on the ground (a plain 10 % step could land a hundred metres past
  /// it, which shifted the spot a rotation turns around).
  vm.Vector3? _hit(vm.Vector3 dir, {double reach = viewDistance}) {
    final query = groundAt;
    if (query == null) return null;
    bool below(double t) {
      final p = position + dir * t;
      final g = query(p.x, p.z);
      return g != null && p.y <= g;
    }

    var lo = 0.0;
    var t = 2.0;
    while (lo < reach) {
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
  double fovY = lakeFovY;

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

  /// The most of the way to the spot under the fingers one zoom step covers.
  static const double _zoomShare = 0.5;

  /// Moves the camera [step] metres towards the spot at [zoomFocus], or away
  /// from it when negative. The step follows the height at the start of the
  /// gesture, so on the way down it soon outgrows what is left: it stops
  /// short of the spot, or a quick zoom would run past it by kilometres.
  void _zoomBy(double step) {
    final ray = rayThrough(zoomFocus);
    var length = step;
    if (step > 0) {
      final spot = _spotAlong(ray, step / _zoomShare);
      if (spot != null) length = math.min(step, spot * _zoomShare);
    }
    position = position + ray * length;
  }

  /// Distance along [ray] to the ground, or to the water level where no
  /// ground is drawn; null when there is none within [reach].
  double? _spotAlong(vm.Vector3 ray, double reach) {
    final query = groundAt;
    if (query == null) return null;
    final eye = position;
    final hit = _hit(ray, reach: reach);
    if (hit != null) return (hit - eye).length;
    if (eye.y <= 0 || ray.y >= 0) return null;
    final toWater = eye.y / -ray.y;
    if (toWater > reach) return null;
    final at = eye + ray * toWater;
    // Over drawn ground the ray goes on through the water to the bed.
    return query(at.x, at.z) == null ? toWater : null;
  }

  /// Set while a two-finger rotation has snapped in: zoom and grab pause
  /// for that gesture, since turning fingers also change their spread and
  /// their centre a little, and all three at once made the map jittery.
  bool rotating = false;

  @override
  void handleScaleUpdate(double scaleFactor, Offset focalDelta) {
    onInput?.call();
    stopFlight();
    if (rotating) return;
    if (scaleFactor > 0 && scaleFactor != 1.0) {
      // Spread (factor > 1) moves towards the point between the fingers,
      // pinch moves away from it.
      _zoomBy(math.log(scaleFactor) * _grabDistance() * 2.5);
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
    onInput?.call();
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

  /// Where the Home key and the start view button put the camera back:
  /// this position, facing [homeYaw] and [homePitch].
  vm.Vector3? home;
  double homeYaw = 0;
  double homePitch = 0;

  /// The view direction [look] steers towards. The base class keeps it to
  /// itself, so it is mirrored here; every turn goes through [look], which
  /// keeps the mirror exact. Read from [forward] on first use, before any
  /// turn, when it still shows the start direction.
  late double _turnYaw = math.atan2(-forward.x, -forward.z);
  late double _turnPitch = math.asin(forward.y.clamp(-1.0, 1.0));

  @override
  void look(Offset delta) {
    _turnYaw += delta.dx * lookSensitivity;
    _turnPitch = (_turnPitch - delta.dy * lookSensitivity).clamp(
      -pitchLimit,
      pitchLimit,
    );
    super.look(delta);
  }

  /// Whether the camera stands on its start pose, view direction included.
  bool get atHome {
    final h = home;
    if (h == null) return false;
    final turn = (homeYaw - _turnYaw) % (2 * math.pi);
    return (position - h).length < 1 &&
        math.min(turn, 2 * math.pi - turn) < 1e-3 &&
        (homePitch - _turnPitch).abs() < 1e-3;
  }

  /// Puts the camera back on its start pose at once, view direction
  /// included; [flyHome] flies there.
  void goHome() {
    final h = home;
    if (h == null) return;
    stopFlight();
    position = h.clone();
    // The short way round: the yaw goal keeps every full turn made.
    var turn = (homeYaw - _turnYaw) % (2 * math.pi);
    if (turn > math.pi) turn -= 2 * math.pi;
    look(
      Offset(
        turn / lookSensitivity,
        (_turnPitch - homePitch) / lookSensitivity,
      ),
    );
  }

  /// Allowed camera area (local x/z, metres) and ceiling; null = unbounded.
  ({double minX, double maxX, double minZ, double maxZ, double maxY})? bounds;

  bool _inBounds(vm.Vector3 p) {
    final b = bounds;
    return b == null ||
        p.x >= b.minX && p.x <= b.maxX && p.z >= b.minZ && p.z <= b.maxZ;
  }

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

  /// Moves the camera, then keeps it where it may be: a held key would
  /// otherwise carry it into the lake bed between two frames.
  @override
  void update(double deltaSeconds) {
    super.update(deltaSeconds);
    constrain();
  }

  /// Height the last [constrain] left the camera at.
  double? _keptY;

  /// Keeps the camera inside [bounds] and above the terrain, the scene node
  /// it drives included. Call it again when other terrain is drawn.
  void constrain() {
    final before = position;
    clampToBounds();
    final p = position;
    final lowest = _lowestAt(p);
    if (p.y < lowest) position = vm.Vector3(p.x, lowest, p.z);
    final after = position;
    _keptY = after.y;
    if (after != before && isAttached) {
      node.lookAtFrom(after, after + forward);
    }
  }

  /// The lowest the camera may be at [p]. Where no terrain is drawn (beside
  /// the survey, or not loaded yet) that is just above the water level:
  /// below it nothing would show the way back up. A camera that is lower
  /// already, under water over a gap in the bed, is not lifted out of the
  /// lake, but sinks no further.
  double _lowestAt(vm.Vector3 p) {
    final query = groundAt;
    if (query == null) return double.negativeInfinity;
    final ground = query(p.x, p.z);
    if (ground != null) return ground + _groundClearance;
    return math.min(_groundClearance, _keptY ?? p.y);
  }

  /// The held keys that fly the camera.
  final Set<LogicalKeyboardKey> _flying = {};

  @override
  void releaseInput() {
    _flying.clear();
    super.releaseInput();
  }

  /// A key pressed with one of these is a shortcut of the app or the system
  /// (Ctrl+W goes back), not a flying key.
  static bool get _shortcutModifierHeld =>
      zoomModifierHeld() || HardwareKeyboard.instance.isAltPressed;

  @override
  bool handleKeyEvent(KeyEvent event) {
    final key = event.logicalKey;
    // Releases still go through, so no key stays held. Neither do the
    // repeats of a key that flies already become a shortcut: a modifier
    // touched while flying forward would close the page (Ctrl+W).
    final flies = event is KeyRepeatEvent && _flying.contains(key);
    if (event is! KeyUpEvent && _shortcutModifierHeld) {
      if (HardwareKeyboard.instance.isMetaPressed) {
        // macOS reports no release of a letter while Cmd is held: a key held
        // from before would keep the camera flying. Its repeats stay ours.
        super.releaseInput();
        return flies;
      }
      if (!flies) return false;
    }
    if (event is KeyDownEvent) stopFlight();
    if (event is KeyDownEvent &&
        key == LogicalKeyboardKey.home &&
        home != null) {
      flyHome();
      return true;
    }
    final handled = super.handleKeyEvent(event);
    if (handled) onInput?.call();
    if (event is KeyUpEvent) {
      _flying.remove(key);
    } else if (handled) {
      _flying.add(key);
    }
    return handled;
  }

  @override
  void handleScroll(double scrollDelta) {
    if (!scrollZooms && !zoomModifierHeld()) return;
    onInput?.call();
    stopFlight();
    _zoomBy(-scrollDelta / 100 * _grabDistance() * 0.3);
  }
}
