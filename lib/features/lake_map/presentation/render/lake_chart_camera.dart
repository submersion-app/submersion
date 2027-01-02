import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_scene/scene.dart';
import 'package:vector_math/vector_math.dart' as vm;

import 'package:submersion/features/lake_map/domain/entities/lake_overlay.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_camera_controller.dart';

/// The chart view's camera (issue #6205): straight down on the lake, north
/// up, without perspective. A drag moves the map and a pinch or the wheel
/// zooms it around the point under the fingers; it neither turns nor tilts.
///
/// The height of [position] stands for the zoom: a camera of the 3D view
/// that high above the ground would show the same stretch of it. So a switch
/// between the two views keeps the scale, and the terrain its detail.
class LakeChartCameraController extends LakeCameraController {
  LakeChartCameraController({required super.position});

  /// How far above the lake the scene is drawn from: over the highest
  /// mountain, however much exaggerated, and over the lifted [pathLift].
  static const double _eyeHeight = 60000;

  /// How far the paths are lifted in the chart: a dive recorded a little
  /// deeper than the survey's bed would otherwise vanish in the ground.
  static const double pathLift = 40000;

  /// Closest and, without [bounds], farthest zoom, as a height.
  static const double minHeight = 15;
  static const double _maxHeight = 40000;

  /// A key moves the map by this much of the view per second.
  static const double _keyViewsPerSecond = 0.6;
  static const double _keyZoomPerSecond = 2.5;

  static final double _heightFactor =
      2 * math.tan(LakeCameraController.lakeFovY / 2);

  /// The lens, sized to the zoom on every frame.
  final OrthographicProjection projection = OrthographicProjection(
    size: const OrthographicSize.height(1000),
    near: 1,
    far: _eyeHeight + 30000,
  );

  final Set<LogicalKeyboardKey> _held = {};

  /// Metres of ground from the top to the bottom of the view.
  double get visibleHeight => position.y * _heightFactor;

  double get metersPerPixel => visibleHeight / math.max(viewportSize.height, 1);

  @override
  vm.Vector3 get forward => vm.Vector3(0, -1, 0);

  @override
  vm.Vector3 get right => vm.Vector3(1, 0, 0);

  /// Above the ground, not above the water: over a deep bed the height alone
  /// would ask for far too little detail.
  @override
  vm.Vector3 get detailEye {
    final p = position;
    return vm.Vector3(p.x, p.y + (groundAt?.call(p.x, p.z) ?? 0), p.z);
  }

  @override
  Offset? project(vm.Vector3 p) {
    final size = viewportSize;
    if (size.width <= 0 || size.height <= 0) return null;
    final at = position;
    final scale = metersPerPixel;
    return Offset(
      size.width / 2 + (p.x - at.x) / scale,
      size.height / 2 - (p.z - at.z) / scale,
    );
  }

  @override
  vm.Vector3? groundUnder(Offset p) {
    final off = p - viewportSize.center(Offset.zero);
    final at = position;
    final x = at.x + off.dx * metersPerPixel;
    final z = at.z - off.dy * metersPerPixel;
    final y = groundAt?.call(x, z);
    return y == null ? null : vm.Vector3(x, y, z);
  }

  void _pan(Offset delta) {
    final d = invertGrab ? -delta : delta;
    final scale = metersPerPixel;
    position = position + vm.Vector3(-d.dx * scale, 0, d.dy * scale);
  }

  /// Zooms in by [factor], the spot at [zoomFocus] staying where it is.
  void _zoom(double factor) {
    if (!factor.isFinite || factor <= 0) return;
    final p = position;
    final height = (p.y / factor).clamp(minHeight, _ceiling);
    final focus = zoomFocus;
    if (focus == null) {
      position = vm.Vector3(p.x, height, p.z);
      return;
    }
    final off = focus - viewportSize.center(Offset.zero);
    final change =
        (p.y - height) * _heightFactor / math.max(viewportSize.height, 1);
    position = vm.Vector3(p.x + off.dx * change, height, p.z - off.dy * change);
  }

  double get _ceiling => math.max(minHeight, bounds?.maxY ?? _maxHeight);

  @override
  void handleDragUpdate(Offset delta) {
    onInput?.call();
    stopFlight();
    _pan(delta);
  }

  @override
  void handleScaleUpdate(double scaleFactor, Offset focalDelta) {
    onInput?.call();
    stopFlight();
    // The pan first: it brings the spot under the fingers to [zoomFocus],
    // where they are by now, and the zoom then holds it there.
    _pan(focalDelta);
    _zoom(scaleFactor);
  }

  @override
  void handleScroll(double scrollDelta) {
    if (!scrollZooms && !LakeCameraController.zoomModifierHeld()) return;
    onInput?.call();
    stopFlight();
    _zoom(math.exp(-scrollDelta / 100 * 0.3));
  }

  /// North is up already.
  @override
  void turnNorth() {}

  /// North stays up.
  @override
  void rotateMap(double screenAngle) {}

  @override
  void look(Offset delta) {}

  /// Centres the map on [target], [height] high.
  @override
  void flyTo(vm.Vector3 target, {double height = 360, double distance = 0}) =>
      super.flyTo(target, height: height, distance: 0);

  @override
  bool get atHome {
    final h = home;
    return h != null && (position - h).length < 1;
  }

  @override
  void goHome() {
    final h = home;
    if (h == null) return;
    stopFlight();
    position = h.clone();
  }

  /// Shows the spot [flight] looks at, at its scale. From its start pose
  /// that is the chart's own start: the view opened on a site or a path near
  /// the surface, and the ground in the middle of the picture lies well
  /// behind it.
  void takeOver(LakeCameraController flight) {
    stopFlight();
    if (flight.atHome && home != null) {
      goHome();
    } else {
      final spot = flight.lookedAt;
      position = vm.Vector3(spot.x, (spot - flight.position).length, spot.z);
    }
    constrain();
  }

  @override
  bool handleKeyEvent(KeyEvent event) {
    final handled = super.handleKeyEvent(event);
    if (HardwareKeyboard.instance.isMetaPressed) {
      // macOS reports no release of a key while Cmd is held, as in the
      // flying camera.
      _held.clear();
    } else if (event is KeyUpEvent) {
      _held.remove(event.logicalKey);
    } else if (event is KeyDownEvent && handled) {
      _held.add(event.logicalKey);
    }
    return handled;
  }

  @override
  void releaseInput() {
    _held.clear();
    super.releaseInput();
  }

  void _moveByKeys(double dt) {
    double axis(LogicalKeyboardKey plus, LogicalKeyboardKey minus) =>
        (_held.contains(plus) ? 1.0 : 0.0) -
        (_held.contains(minus) ? 1.0 : 0.0);
    final east = axis(LogicalKeyboardKey.keyD, LogicalKeyboardKey.keyA);
    final north = axis(LogicalKeyboardKey.keyW, LogicalKeyboardKey.keyS);
    final up = axis(LogicalKeyboardKey.keyE, LogicalKeyboardKey.keyQ);
    if (east == 0 && north == 0 && up == 0) return;
    // A held key repeats no event on every platform: keep drawing.
    onInput?.call();
    final boost =
        _held.contains(LogicalKeyboardKey.shiftLeft) ||
        _held.contains(LogicalKeyboardKey.shiftRight);
    final step = visibleHeight * _keyViewsPerSecond * dt * (boost ? 3 : 1);
    final p = position;
    position = vm.Vector3(
      p.x + east * step,
      p.y * math.pow(_keyZoomPerSecond, up * dt),
      p.z + north * step,
    );
  }

  // Without the base class's step, which flies along the view direction.
  // ignore: must_call_super
  @override
  void update(double deltaSeconds) {
    _moveByKeys(clampDeltaSeconds(deltaSeconds));
    constrain();
  }

  @override
  void constrain() {
    clampToBounds();
    final p = position;
    final height = p.y.clamp(minHeight, _ceiling);
    if (height != p.y) position = vm.Vector3(p.x, height, p.z);
    projection.size = OrthographicSize.height(visibleHeight);
    if (!isAttached) return;
    node.lookAtFrom(
      vm.Vector3(p.x, _eyeHeight, p.z),
      vm.Vector3(p.x, 0, p.z),
      up: vm.Vector3(0, 0, 1),
    );
  }
}

/// The chart camera a lake with bounds [b] opens with, in a view [aspect]
/// times as wide as it is tall: around [focus], or over the whole lake.
LakeChartCameraController lakeChartCamera(
  LocalFrame frame,
  LakeBbox b, {
  required double aspect,
  LakeOverlayPoint? focus,
  double? ceiling,
}) {
  final (westX, southZ) = frame.toLocal(b.west, b.south);
  final (eastX, northZ) = frame.toLocal(b.east, b.north);
  final wide = (eastX - westX).abs(), high = (northZ - southZ).abs();
  // The height that shows the whole lake with a little room around it.
  // No higher than a [ceiling] of the terrain's own, whose box is not a
  // whole to show.
  final whole = math.min(
    math.max(high, wide / math.max(aspect, 0.1)) *
        1.1 /
        LakeChartCameraController._heightFactor,
    ceiling == null ? double.infinity : ceiling / 1.5,
  );
  final vm.Vector3 start;
  if (focus == null) {
    start = vm.Vector3((westX + eastX) / 2, whole, (southZ + northZ) / 2);
  } else {
    final (x, z) = frame.toLocal(focus.longitude, focus.latitude);
    start = vm.Vector3(x, math.min(360, whole), z);
  }
  const margin = 1500.0;
  return LakeChartCameraController(position: start)
    ..home = start
    ..bounds = (
      minX: math.min(westX, eastX) - margin,
      maxX: math.max(westX, eastX) + margin,
      minZ: math.min(southZ, northZ) - margin,
      maxZ: math.max(southZ, northZ) + margin,
      maxY: whole * 1.5,
    );
}
