import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_scene/scene.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math.dart' as vm;

import 'package:submersion/features/lake_map/presentation/render/lake_camera_controller.dart';

void main() {
  // The controller asks the keyboard for held modifiers.
  TestWidgetsFlutterBinding.ensureInitialized();

  LakeCameraController camera({vm.Vector3? at}) {
    final c = LakeCameraController(
      position: at ?? vm.Vector3(0, 100, 0),
      yaw: math.pi, // north (+Z)
      lookSensitivity: 0.004,
    );
    Node(name: 'camera').addComponent(c);
    return c;
  }

  group('clampToBounds', () {
    const bounds = (
      minX: -100.0,
      maxX: 100.0,
      minZ: -50.0,
      maxZ: 50.0,
      maxY: 500.0,
    );

    test('keeps the camera over the lake and below the ceiling', () {
      final c = camera(at: vm.Vector3(300, 900, -80))..bounds = bounds;
      c.clampToBounds();
      expect(c.position, vm.Vector3(100, 500, -50));
    });

    test('leaves a camera inside alone', () {
      final c = camera(at: vm.Vector3(10, 20, 30))..bounds = bounds;
      c.clampToBounds();
      expect(c.position, vm.Vector3(10, 20, 30));
    });

    test('puts a camera that lost its numbers back home', () {
      final c = camera(at: vm.Vector3(double.nan, 0, 0))
        ..bounds = bounds
        ..home = vm.Vector3(1, 2, 3);
      c.clampToBounds();
      expect(c.position, vm.Vector3(1, 2, 3));
    });

    test('without bounds nothing is clamped', () {
      final c = camera(at: vm.Vector3(1e6, 1e6, 1e6));
      c.clampToBounds();
      expect(c.position, vm.Vector3(1e6, 1e6, 1e6));
    });
  });

  group('a fly key', () {
    KeyDownEvent down(LogicalKeyboardKey key) => KeyDownEvent(
      physicalKey: PhysicalKeyboardKey.keyW,
      logicalKey: key,
      timeStamp: Duration.zero,
    );
    const up = KeyUpEvent(
      physicalKey: PhysicalKeyboardKey.keyW,
      logicalKey: LogicalKeyboardKey.keyW,
      timeStamp: Duration.zero,
    );

    double flown(LakeCameraController c) {
      final from = c.position.clone();
      for (var i = 0; i < 60; i++) {
        c.update(1 / 60);
      }
      return (c.position - from).length;
    }

    testWidgets('flies on its own', (tester) async {
      final c = camera(at: vm.Vector3(0, 100, 0));
      expect(c.handleKeyEvent(down(LogicalKeyboardKey.keyW)), isTrue);
      expect(flown(c), greaterThan(0));
    });

    for (final modifier in [
      LogicalKeyboardKey.metaLeft,
      LogicalKeyboardKey.controlLeft,
      LogicalKeyboardKey.altLeft,
    ]) {
      testWidgets('with ${modifier.keyLabel} held is a shortcut, left to the '
          'app', (tester) async {
        final c = camera(at: vm.Vector3(0, 100, 0));
        await tester.sendKeyDownEvent(modifier);
        expect(c.handleKeyEvent(down(LogicalKeyboardKey.keyW)), isFalse);
        await tester.sendKeyUpEvent(modifier);
        expect(flown(c), 0);
      });
    }

    testWidgets('held before Cmd goes down stops: macOS reports no release '
        'of it', (tester) async {
      final c = camera(at: vm.Vector3(0, 100, 0))
        ..handleKeyEvent(down(LogicalKeyboardKey.keyW));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      expect(c.handleKeyEvent(down(LogicalKeyboardKey.metaLeft)), isFalse);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      expect(flown(c), 0);
    });

    testWidgets('released with Ctrl held still ends its movement', (
      tester,
    ) async {
      final c = camera(at: vm.Vector3(0, 100, 0))
        ..handleKeyEvent(down(LogicalKeyboardKey.keyW));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      expect(c.handleKeyEvent(up), isTrue);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(flown(c), 0);
    });
  });

  group('above the ground', () {
    KeyEvent down(LogicalKeyboardKey key, PhysicalKeyboardKey physical) =>
        KeyDownEvent(
          physicalKey: physical,
          logicalKey: key,
          timeStamp: Duration.zero,
        );

    test('flying down stops above it, in the drawn frame too', () {
      final c = camera(at: vm.Vector3(0, -66, 0))
        ..speed = 400
        ..groundAt = (x, z) => -70;
      c.handleKeyEvent(down(LogicalKeyboardKey.keyQ, PhysicalKeyboardKey.keyQ));
      for (var i = 0; i < 10; i++) {
        c.update(1 / 60);
        // What the frame is drawn from, not only what the controller holds.
        expect(c.node.localTransform.getTranslation().y, closeTo(-67, 1e-3));
        expect(c.position.y, closeTo(-67, 1e-3));
      }
    });

    test('ground that rises under a resting camera lifts it', () {
      var bed = -70.0;
      final c = camera(at: vm.Vector3(0, -60, 0))..groundAt = (x, z) => bed;
      c.update(1 / 60);
      expect(c.position.y, closeTo(-60, 1e-3));
      bed = -50; // a finer tile replaced its stand-in
      c.constrain();
      expect(c.position.y, closeTo(-47, 1e-3));
      expect(c.node.localTransform.getTranslation().y, closeTo(-47, 1e-3));
    });

    test('without terrain only the bounds hold', () {
      final c = camera(at: vm.Vector3(0, -900, 0))..groundAt = (x, z) => null;
      c.update(1 / 60);
      expect(c.position.y, closeTo(-900, 1e-3));
    });

    test('beside the survey it stops above the water level', () {
      // Nothing is drawn there, so nothing would show the way back up.
      final c = camera(at: vm.Vector3(0, 100, 0))
        ..speed = 400
        ..groundAt = (x, z) => null;
      c.handleKeyEvent(down(LogicalKeyboardKey.keyQ, PhysicalKeyboardKey.keyQ));
      for (var i = 0; i < 120; i++) {
        c.update(1 / 60);
      }
      expect(c.position.y, closeTo(3, 1e-3));
      expect(c.node.localTransform.getTranslation().y, closeTo(3, 1e-3));
    });

    test('a gap in the bed neither lifts it nor lets it sink', () {
      double? bed = -70;
      final c = camera(at: vm.Vector3(0, -60, 0))
        ..speed = 400
        ..groundAt = (x, z) => bed;
      c.update(1 / 60);
      bed = null;
      c.constrain();
      expect(c.position.y, closeTo(-60, 1e-3));
      c.handleKeyEvent(down(LogicalKeyboardKey.keyQ, PhysicalKeyboardKey.keyQ));
      for (var i = 0; i < 60; i++) {
        c.update(1 / 60);
      }
      expect(c.position.y, closeTo(-60, 1e-3));
    });
  });

  test('turning the map holds a spot tens of kilometres away', () {
    // The start view of a lake 65 km long looks at ground about 45 km off.
    final c =
        LakeCameraController(
            position: vm.Vector3(0, 20000, 0),
            pitch: -0.45,
            lookSensitivity: 0.004,
          )
          ..viewportSize = const Size(800, 600)
          ..zoomFocus = const Offset(400, 300)
          ..groundAt = (x, z) => 0;
    Node(name: 'camera').addComponent(c);
    c.update(1);
    vm.Vector3 spot() {
      final ray = c.rayThrough(c.zoomFocus);
      return c.position + ray * (-c.position.y / ray.y);
    }

    final before = spot();
    expect(before.length, greaterThan(40000));
    c.rotateMap(0.4);
    c.update(1);
    expect((spot() - before).length, lessThan(100));
  });

  test('the Home key takes the camera back home', () {
    final c = camera(at: vm.Vector3(50, 60, 70))..home = vm.Vector3(0, 100, 0);
    final handled = c.handleKeyEvent(
      const KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.home,
        logicalKey: LogicalKeyboardKey.home,
        timeStamp: Duration.zero,
      ),
    );
    expect(handled, isTrue);
    // The Home key flies back to the start view.
    for (var i = 0; i < 300; i++) {
      c.advanceFlight(1 / 60);
      c.update(1 / 60);
    }
    expect(c.position.x, closeTo(0, 1e-3));
    expect(c.position.y, closeTo(100, 1e-3));
    expect(c.position.z, closeTo(0, 1e-3));
  });

  test('inside a scrolling page the wheel alone does not zoom', () {
    final c = camera()..scrollZooms = false;
    c.handleScroll(-100);
    expect(c.position, vm.Vector3(0, 100, 0));
    c.scrollZooms = true;
    c.handleScroll(-100);
    expect(c.position.z, greaterThan(0), reason: 'zooms ahead, northwards');
  });

  test('going home also turns the view back to its start direction', () {
    final c = camera()
      ..home = vm.Vector3(0, 100, 0)
      ..homeYaw = math.pi
      ..homePitch = 0;
    c.update(1);
    final start = c.forward;
    // More than a full turn to the side, and a look up.
    c.look(const Offset(2000, -200));
    c.update(1);
    expect((c.forward - start).length, greaterThan(0.1));

    c.goHome();
    c.update(1);
    expect((c.forward - start).length, lessThan(1e-6));
    expect(c.position.y, closeTo(100, 1e-3));
  });

  test('the Home key restores the view direction as well', () {
    final c = camera()
      ..home = vm.Vector3(0, 100, 0)
      ..homeYaw = math.pi
      ..homePitch = -0.45;
    c.look(const Offset(300, 100));
    c.update(1);
    c.handleKeyEvent(
      const KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.home,
        logicalKey: LogicalKeyboardKey.home,
        timeStamp: Duration.zero,
      ),
    );
    for (var i = 0; i < 600 && c.flying; i++) {
      c.advanceFlight(1 / 60);
    }
    expect(c.flying, isFalse);
    c.update(1);
    // forward is a float32 vector.
    expect(c.forward.y, closeTo(math.sin(-0.45), 1e-6));
    expect(
      math.atan2(-c.forward.x, -c.forward.z).abs(),
      closeTo(math.pi, 1e-6),
    );
  });

  group('a fly key', () {
    KeyDownEvent down(LogicalKeyboardKey key) => KeyDownEvent(
      physicalKey: PhysicalKeyboardKey.keyW,
      logicalKey: key,
      timeStamp: Duration.zero,
    );
    const up = KeyUpEvent(
      physicalKey: PhysicalKeyboardKey.keyW,
      logicalKey: LogicalKeyboardKey.keyW,
      timeStamp: Duration.zero,
    );

    double flown(LakeCameraController c) {
      final from = c.position.clone();
      for (var i = 0; i < 60; i++) {
        c.update(1 / 60);
      }
      return (c.position - from).length;
    }

    testWidgets('flies on its own', (tester) async {
      final c = camera(at: vm.Vector3(0, 100, 0));
      expect(c.handleKeyEvent(down(LogicalKeyboardKey.keyW)), isTrue);
      expect(flown(c), greaterThan(0));
    });

    for (final modifier in [
      LogicalKeyboardKey.metaLeft,
      LogicalKeyboardKey.controlLeft,
      LogicalKeyboardKey.altLeft,
    ]) {
      testWidgets('with ${modifier.keyLabel} held is a shortcut, left to the '
          'app', (tester) async {
        final c = camera(at: vm.Vector3(0, 100, 0));
        await tester.sendKeyDownEvent(modifier);
        expect(c.handleKeyEvent(down(LogicalKeyboardKey.keyW)), isFalse);
        await tester.sendKeyUpEvent(modifier);
        expect(flown(c), 0);
      });
    }

    testWidgets('held before Cmd goes down stops: macOS reports no release '
        'of it', (tester) async {
      final c = camera(at: vm.Vector3(0, 100, 0))
        ..handleKeyEvent(down(LogicalKeyboardKey.keyW));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      expect(c.handleKeyEvent(down(LogicalKeyboardKey.metaLeft)), isFalse);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      expect(flown(c), 0);
    });

    testWidgets('released with Ctrl held still ends its movement', (
      tester,
    ) async {
      final c = camera(at: vm.Vector3(0, 100, 0))
        ..handleKeyEvent(down(LogicalKeyboardKey.keyW));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      expect(c.handleKeyEvent(up), isTrue);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      expect(flown(c), 0);
    });

    testWidgets('repeating under Cmd neither flies nor becomes a shortcut', (
      tester,
    ) async {
      final c = camera(at: vm.Vector3(0, 100, 0))
        ..handleKeyEvent(down(LogicalKeyboardKey.keyW));
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      c.handleKeyEvent(down(LogicalKeyboardKey.metaLeft));
      const repeat = KeyRepeatEvent(
        physicalKey: PhysicalKeyboardKey.keyW,
        logicalKey: LogicalKeyboardKey.keyW,
        timeStamp: Duration.zero,
      );
      expect(c.handleKeyEvent(repeat), isTrue);
      expect(flown(c), 0);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    });
  });

  test('inside a scrolling page the wheel alone does not zoom', () {
    final c = camera()..scrollZooms = false;
    c.handleScroll(-100);
    expect(c.position, vm.Vector3(0, 100, 0));
    c.scrollZooms = true;
    c.handleScroll(-100);
    expect(c.position.z, greaterThan(0), reason: 'zooms ahead, northwards');
  });

  group('project', () {
    test('a point straight ahead lands in the middle of the view', () {
      final c = camera()..update(1 / 60);
      c.viewportSize = const Size(800, 600);
      final p = c.project(vm.Vector3(0, 100, 500))!;
      expect(p.dx, closeTo(400, 1e-6));
      expect(p.dy, closeTo(300, 1e-6));
    });

    test('a point behind the eye has no position', () {
      final c = camera()..update(1 / 60);
      c.viewportSize = const Size(800, 600);
      expect(c.project(vm.Vector3(0, 100, -500)), isNull);
    });

    test('project and rayThrough agree', () {
      final c = camera()..update(1 / 60);
      c.viewportSize = const Size(800, 600);
      final point = vm.Vector3(120, 40, 600);
      final screen = c.project(point)!;
      final ray = c.rayThrough(screen);
      final toPoint = (point - c.position)..normalize();
      expect(ray.dot(toPoint), closeTo(1, 1e-6));
    });
  });
}
