import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_scene/scene.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math.dart' as vm;

import 'package:submersion/features/lake_map/presentation/render/lake_camera_controller.dart';

void main() {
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

  test('the Home key puts the camera back', () {
    final c = camera(at: vm.Vector3(50, 60, 70))..home = vm.Vector3(0, 100, 0);
    final handled = c.handleKeyEvent(
      const KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.home,
        logicalKey: LogicalKeyboardKey.home,
        timeStamp: Duration.zero,
      ),
    );
    expect(handled, isTrue);
    expect(c.position.x, closeTo(0, 1e-3));
    expect(c.position.y, closeTo(100, 1e-3));
    expect(c.position.z, closeTo(0, 1e-3));
  });

  group('home', () {
    vm.Vector3 facing(LakeCameraController c) {
      c.update(1 / 60); // applies the turn
      return c.forward;
    }

    test('puts the view back the way it faced there, not just the spot', () {
      final c = camera(at: vm.Vector3(0, 100, 0));
      c.look(const Offset(0, 75)); // tilted down, as the map opens
      c.setHome();
      final start = facing(c);
      // Turned away and tilted up, somewhere else.
      c.look(const Offset(400, -150));
      c.position = vm.Vector3(50, 60, 70);
      expect(facing(c).distanceTo(start), greaterThan(0.5));

      c.goHome();
      expect(c.position, vm.Vector3(0, 100, 0));
      expect(facing(c).distanceTo(start), lessThan(1e-6));
    });

    test('the Home key restores the direction too', () {
      final c = camera()..setHome();
      final start = facing(c);
      c.look(const Offset(-300, 120));
      c.handleKeyEvent(
        const KeyDownEvent(
          physicalKey: PhysicalKeyboardKey.home,
          logicalKey: LogicalKeyboardKey.home,
          timeStamp: Duration.zero,
        ),
      );
      expect(facing(c).distanceTo(start), lessThan(1e-6));
    });

    test('after several whole turns it still faces the start', () {
      final c = camera()..setHome();
      final start = facing(c);
      // Three and a quarter turns to the right.
      c.look(const Offset((3.25 * 2 * math.pi) / 0.004, 0));
      c.goHome();
      expect(facing(c).distanceTo(start), lessThan(1e-6));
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
