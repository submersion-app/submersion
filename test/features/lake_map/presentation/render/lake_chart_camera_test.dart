import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_scene/scene.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math.dart' as vm;

import 'package:submersion/features/lake_map/domain/entities/lake_overlay.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_camera_controller.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_chart_camera.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  LakeChartCameraController chart({double height = 500}) =>
      LakeChartCameraController(position: vm.Vector3(100, height, 200))
        ..viewportSize = const Size(400, 600);

  /// The ground spot under a screen point.
  (double, double) spot(LakeChartCameraController c, Offset at) {
    final p = c.position;
    return (
      p.x + (at.dx - 200) * c.metersPerPixel,
      p.z - (at.dy - 300) * c.metersPerPixel,
    );
  }

  test('draws east to the right and north up, whatever the depth', () {
    final c = chart();
    final m = c.metersPerPixel;
    expect(c.project(vm.Vector3(100, -80, 200)), const Offset(200, 300));
    final p = c.project(vm.Vector3(100 + 10 * m, 5, 200 + 20 * m))!;
    expect(p.dx, closeTo(210, 1e-3));
    expect(p.dy, closeTo(280, 1e-3));
  });

  group('taking over from the flying camera', () {
    LakeCameraController flight() =>
        LakeCameraController(
            position: vm.Vector3(100, 160, -120),
            yaw: math.pi,
            pitch: -math.atan2(160, 320),
          )
          ..home = vm.Vector3(100, 160, -120)
          ..homeYaw = math.pi
          ..homePitch = -math.atan2(160, 320)
          ..groundAt = (_, _) => -140;

    test('starts on the site the view opened on, not on the bed behind', () {
      final c = chart()..home = vm.Vector3(100, 360, 200);
      c.takeOver(flight());
      expect(c.position, vm.Vector3(100, 360, 200));
    });

    test('shows the ground looked at once the view was moved', () {
      final f = flight()..position = vm.Vector3(500, 160, -120);
      final c = chart()..home = vm.Vector3(100, 360, 200);
      final spot = f.lookedAt;
      c.takeOver(f);
      expect(c.position.x, closeTo(500, 1));
      expect(c.position.z, closeTo(spot.z, 1e-3));
      expect(c.position.y, closeTo((spot - f.position).length, 1e-3));
    });
  });

  test('taking over from an almost level view, the chart stays near', () {
    final f = LakeCameraController(
      position: vm.Vector3(0, 500, 0),
      yaw: math.pi,
      pitch: -math.pi / 180,
    );
    final c = chart()..takeOver(f);
    expect(c.position.x, closeTo(0, 1));
    expect(c.position.z, greaterThan(0));
    expect(c.position.z, lessThanOrEqualTo(5001));
    expect(c.position.y, lessThan(5100));
  });

  test('a drag moves the map with the finger, the reversed grab against', () {
    final c = chart();
    final before = spot(c, const Offset(200, 300));
    c.handleDragUpdate(const Offset(30, -40));
    final after = spot(c, const Offset(230, 260));
    expect(after.$1, closeTo(before.$1, 1e-3));
    expect(after.$2, closeTo(before.$2, 1e-3));
    c
      ..invertGrab = true
      ..handleDragUpdate(const Offset(30, -40));
    expect(c.position.x, closeTo(100, 1e-3));
    expect(c.position.z, closeTo(200, 1e-3));
  });

  test('pinch and wheel keep the spot under the fingers', () {
    const at = Offset(320, 90);
    final c = chart()..zoomFocus = at;
    final before = spot(c, at);
    final wide = c.visibleHeight;
    c.handleScaleUpdate(2, Offset.zero);
    expect(c.visibleHeight, closeTo(wide / 2, 1e-3));
    expect(spot(c, at).$1, closeTo(before.$1, 1e-3));
    expect(spot(c, at).$2, closeTo(before.$2, 1e-3));
    c.handleScroll(100);
    expect(c.visibleHeight, greaterThan(wide / 2));
    expect(spot(c, at).$1, closeTo(before.$1, 1e-3));
  });

  test('a pinch that moves keeps the spot under the fingers', () {
    const from = Offset(320, 90), moved = Offset(-35, 60);
    final c = chart();
    final before = spot(c, from);
    // The focus is already where the fingers went when the update arrives.
    c
      ..zoomFocus = from + moved
      ..handleScaleUpdate(2, moved);
    final after = spot(c, from + moved);
    expect(after.$1, closeTo(before.$1, 1e-3));
    expect(after.$2, closeTo(before.$2, 1e-3));
  });

  test('zooms no closer than its limit and no farther than the bounds', () {
    final c = chart()
      ..bounds = (minX: -1e4, maxX: 1e4, minZ: -1e4, maxZ: 1e4, maxY: 3000);
    c.handleScaleUpdate(1e6, Offset.zero);
    expect(c.position.y, LakeChartCameraController.minHeight);
    c.handleScaleUpdate(1e-6, Offset.zero);
    expect(c.position.y, 3000);
    c.handleScaleUpdate(0, Offset.zero);
    c.handleScaleUpdate(double.nan, Offset.zero);
    expect(c.position.y, 3000);
  });

  test('neither turns nor tilts', () {
    final c = chart()
      ..rotating = true
      ..rotateMap(1)
      ..look(const Offset(100, 100));
    expect(c.position, vm.Vector3(100, 500, 200));
    expect(c.forward, vm.Vector3(0, -1, 0));
    // A turn of the fingers does not keep them from zooming.
    c.handleScaleUpdate(2, Offset.zero);
    expect(c.position.y, closeTo(250, 1e-3));
  });

  test('W, D and E move north, east and out while they are held', () {
    final c = chart();
    void key(LogicalKeyboardKey key, PhysicalKeyboardKey at) =>
        c.handleKeyEvent(
          KeyDownEvent(
            logicalKey: key,
            physicalKey: at,
            timeStamp: Duration.zero,
          ),
        );
    key(LogicalKeyboardKey.keyW, PhysicalKeyboardKey.keyW);
    key(LogicalKeyboardKey.keyD, PhysicalKeyboardKey.keyD);
    key(LogicalKeyboardKey.keyE, PhysicalKeyboardKey.keyE);
    c.update(0.05);
    final p = c.position;
    expect(p.x, greaterThan(100));
    expect(p.z, greaterThan(200));
    expect(p.y, greaterThan(500));
    c
      ..releaseInput()
      ..update(0.05);
    expect(c.position, p);
  });

  testWidgets('a key held as Cmd goes down does not keep moving the map', (
    tester,
  ) async {
    final c = chart();
    KeyEvent w({bool repeat = false}) => repeat
        ? const KeyRepeatEvent(
            logicalKey: LogicalKeyboardKey.keyW,
            physicalKey: PhysicalKeyboardKey.keyW,
            timeStamp: Duration.zero,
          )
        : const KeyDownEvent(
            logicalKey: LogicalKeyboardKey.keyW,
            physicalKey: PhysicalKeyboardKey.keyW,
            timeStamp: Duration.zero,
          );
    c.handleKeyEvent(w());
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    c.handleKeyEvent(w(repeat: true));
    // macOS never reports the release of W.
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    c.update(0.05);
    expect(c.position, vm.Vector3(100, 500, 200));
  });

  test('looks straight down with north up, as wide as it says', () {
    final c = chart();
    final node = Node()..addComponent(c);
    c.update(0.016);
    expect(node.forward.y, closeTo(-1, 1e-3));
    expect(node.up.z, closeTo(1, 1e-3));
    expect(node.right.x, closeTo(1, 1e-3));
    expect(
      c.projection.visibleSize(c.viewportSize).y,
      closeTo(c.visibleHeight, 1e-3),
    );
  });

  test('asks for detail by its height above the ground', () {
    final c = chart(height: 50)..groundAt = (_, _) => -140;
    expect(c.detailEye.y, -90);
  });

  test('Home flies back to the start', () {
    final c = chart()..home = vm.Vector3(0, 300, 0);
    c.flyHome();
    for (var i = 0; i < 200 && c.flying; i++) {
      c.advanceFlight(0.05);
    }
    expect(c.atHome, isTrue);
  });

  group('the chart of a lake', () {
    final frame = LocalFrame(9.05, 47.05);
    const box = LakeBbox(west: 9, south: 47, east: 9.1, north: 47.1);

    test('a ceiling of its own limits how far the chart zooms out', () {
      final free = lakeChartCamera(frame, box, aspect: 1);
      final capped = lakeChartCamera(frame, box, aspect: 1, ceiling: 3000);
      expect(free.bounds!.maxY, greaterThan(3000));
      expect(capped.bounds!.maxY, 3000);
      // A start that would lie above it is brought down to it.
      expect(capped.position.y, lessThanOrEqualTo(3000));
    });

    test('starts over the site, or shows all of the lake', () {
      final site = lakeChartCamera(
        frame,
        box,
        aspect: 1,
        focus: const LakeOverlayPoint(longitude: 9.05, latitude: 47.05),
      );
      expect(site.position.x, closeTo(0, 1));
      expect(site.position.z, closeTo(0, 1));
      expect(site.atHome, isTrue);
      final lake = lakeChartCamera(frame, box, aspect: 0.5);
      final (east, _) = frame.toLocal(9.1, 47.05);
      expect(lake.visibleHeight * 0.5, greaterThan(2 * east));
    });
  });

  group('the way back to 3D', () {
    LakeCameraController flight({double pitch = -0.5}) => LakeCameraController(
      position: vm.Vector3(0, 100, 0),
      yaw: math.pi,
      pitch: pitch,
      lookSensitivity: 0.004,
    )..groundAt = (_, _) => -20;

    test('looks at the chart\'s spot from its distance, heading kept', () {
      final c = flight()..lookAtFrom(vm.Vector3(300, -20, 900), 250);
      Node().addComponent(c);
      c.update(0.016);
      final to = vm.Vector3(300, -20, 900) - c.position;
      expect(to.length, closeTo(250, 1e-3));
      expect((to.normalized() - c.forward).length, lessThan(1e-3));
      expect(c.forward.z, greaterThan(0));
    });

    test('stays within its bounds and still looks at the spot', () {
      final c = flight()
        ..bounds = (
          minX: -1500,
          maxX: 1500,
          minZ: -1500,
          maxZ: 1500,
          maxY: 15000,
        )
        ..lookAtFrom(vm.Vector3(0, -20, -1000), 8000);
      Node().addComponent(c);
      c.update(0.016);
      expect(c.position.z, greaterThanOrEqualTo(-1500));
      final to = (vm.Vector3(0, -20, -1000) - c.position).normalized();
      expect((to - c.forward).length, lessThan(1e-3));
    });

    test('a view towards the sky comes back looking down', () {
      final c = flight(pitch: 0.4)..lookAtFrom(vm.Vector3(0, -20, 0), 250);
      Node().addComponent(c);
      c.update(0.016);
      expect(c.forward.y, lessThan(-0.2));
      expect(c.position.y, greaterThan(0));
    });

    test('the spot looked at is on the ground, on the water, or below', () {
      expect(flight().lookedAt.y, closeTo(-20, 0.1));
      final water = (flight()..groundAt = (_, _) => null).lookedAt;
      expect(water.y, closeTo(0, 1e-3));
      expect(water.z, greaterThan(100));
      final sky = flight(pitch: 0.4).lookedAt;
      expect((sky.x, sky.y, sky.z), (0, -20, 0));
    });
  });
}
