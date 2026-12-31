import 'dart:math' as math;

import 'package:flutter_scene/scene.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math.dart' as vm;

import 'package:submersion/features/lake_map/presentation/render/lake_camera_controller.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_flight.dart';

void main() {
  group('LakeFlight', () {
    LakeFlight flight({double fromYaw = 0, double toYaw = 0}) => LakeFlight(
      from: (position: vm.Vector3(0, 100, 0), yaw: fromYaw, pitch: -0.2),
      to: (position: vm.Vector3(3000, 200, 0), yaw: toYaw, pitch: -0.6),
      seconds: 2,
    );

    test('starts where the camera is and ends on the target pose', () {
      final f = flight();
      final first = f.step(0);
      expect(first.position.x, closeTo(0, 1e-9));
      expect(first.pitch, closeTo(-0.2, 1e-9));
      expect(f.done, isFalse);
      final last = f.step(5);
      expect(f.done, isTrue);
      expect(last.position.x, closeTo(3000, 1e-9));
      expect(last.position.y, closeTo(200, 1e-9));
      expect(last.pitch, closeTo(-0.6, 1e-9));
    });

    test('eases in and out and rises on the way over a long distance', () {
      final f = flight();
      final early = f.step(0.2); // 10 % of the time
      expect(early.position.x, lessThan(300), reason: 'eases in');
      final middle = f.step(0.8); // half way
      expect(middle.position.x, closeTo(1500, 1e-6));
      expect(
        middle.position.y,
        greaterThan(150 + 100),
        reason: 'arcs above the straight line between 100 and 200 m',
      );
    });

    test('turns the short way round', () {
      final f = flight(fromYaw: 3.0, toYaw: -3.0);
      final middle = f.step(1);
      // From 3.0 to -3.0 rad the short way passes pi, not 0.
      expect(middle.yaw.abs(), greaterThan(3.0));
      final end = f.step(5);
      expect(math.cos(end.yaw), closeTo(math.cos(-3.0), 1e-9));
      expect(math.sin(end.yaw), closeTo(math.sin(-3.0), 1e-9));
    });
  });

  group('LakeCameraController.flyTo', () {
    LakeCameraController camera() {
      final c = LakeCameraController(
        position: vm.Vector3(0, 500, 0),
        yaw: math.pi, // north (+Z)
        pitch: -0.3,
        lookSensitivity: 0.004,
      );
      Node(name: 'camera').addComponent(c);
      return c;
    }

    void run(LakeCameraController c, double seconds) {
      for (var t = 0.0; t < seconds; t += 1 / 60) {
        c.advanceFlight(1 / 60);
        c.update(1 / 60);
      }
    }

    test('ends south of the target, looking at it', () {
      final c = camera();
      final target = vm.Vector3(2000, 0, 4000);
      c.flyTo(target, height: 160, distance: 320);
      expect(c.flying, isTrue);
      run(c, 3);
      expect(c.flying, isFalse);
      final p = c.position;
      expect(p.x, closeTo(2000, 1e-3));
      expect(p.y, closeTo(160, 1e-3));
      expect(p.z, closeTo(4000 - 320, 1e-3));
      final toTarget = (target - p)..normalize();
      expect(c.forward.dot(toTarget), closeTo(1, 1e-3));
    });

    test('a drag takes the camera back from the flight', () {
      final c = camera();
      c.flyTo(vm.Vector3(2000, 0, 4000));
      run(c, 0.2);
      c.handleDragUpdate(const Offset(5, 0));
      expect(c.flying, isFalse);
      final stopped = c.position;
      run(c, 1);
      expect(c.position, stopped);
    });

    test('home flies back to the start pose, heading included', () {
      final c = camera()
        ..home = vm.Vector3(0, 500, 0)
        ..homeYaw = math.pi
        ..homePitch = -0.3;
      c.rotateMap(1.2); // no ground known: turns the view only
      c.update(1 / 60);
      c.position = vm.Vector3(800, 300, -400);
      c.flyHome();
      run(c, 3);
      expect(c.position.x, closeTo(0, 1e-3));
      expect(c.position.y, closeTo(500, 1e-3));
      expect(c.position.z, closeTo(0, 1e-3));
      final f = c.forward;
      expect(math.atan2(-f.x, -f.z).abs(), closeTo(math.pi, 1e-3));
      expect(math.asin(f.y), closeTo(-0.3, 1e-3));
    });

    test('a wheel turn and a pinch take it back too', () {
      final c = camera()..flyTo(vm.Vector3(2000, 0, 4000));
      c.handleScroll(-100);
      expect(c.flying, isFalse);
      c
        ..flyTo(vm.Vector3(2000, 0, 4000))
        ..handleScaleUpdate(1.1, Offset.zero);
      expect(c.flying, isFalse);
    });
  });
}
