import 'package:flutter/widgets.dart';
import 'package:flutter_scene/scene.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math.dart' as vm;

import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_camera_controller.dart';
import 'package:submersion/features/lake_map/presentation/render/lake_start_camera.dart';

void main() {
  for (final (name, half) in [('small', 0.001), ('large', 0.4)]) {
    test('a $name lake opens from the south, above it, looking north', () {
      final box = LakeBbox(
        west: 9 - half,
        south: 47 - half,
        east: 9 + half,
        north: 47 + half,
      );
      final frame = LocalFrame(9, 47);
      final camera = lakeStartCamera(frame, box, aspect: 1.6);
      final (_, southZ) = frame.toLocal(9, box.south);
      final start = camera.position.clone();
      expect(start.z, lessThan(southZ));
      expect(start.y, greaterThanOrEqualTo(2000));
      expect(camera.forward.z, greaterThan(0));
      expect(camera.forward.y, lessThan(0));
      expect(camera.home, start);
      // The start itself is inside the allowed area.
      camera.clampToBounds();
      expect(camera.position, start);
    });
  }

  for (final (name, size) in [
    ('an upright phone', const Size(390, 700)),
    ('a phone on its side', const Size(800, 330)),
    ('a desktop', const Size(1440, 900)),
  ]) {
    test('both ends of a lake wider than tall are in view on $name', () {
      // About 28 km from west to east, 7 km from south to north.
      const box = LakeBbox(west: 8.8, south: 47, east: 9.168, north: 47.063);
      final frame = LocalFrame(8.984, 47.0315);
      final camera = lakeStartCamera(frame, box, aspect: size.aspectRatio)
        ..viewportSize = size;
      final screen = Offset.zero & size;
      for (final lon in [box.west, box.east]) {
        final (x, z) = frame.toLocal(lon, 47.0315);
        final at = camera.project(vm.Vector3(x, 0, z))!;
        expect(screen.contains(at), isTrue, reason: '$lon at $at');
      }
      final start = camera.position;
      camera.clampToBounds();
      expect(camera.position, start);
    });
  }

  group('a view that changed its shape', () {
    // About 28 km from west to east, 7 km from south to north.
    const box = LakeBbox(west: 8.8, south: 47, east: 9.168, north: 47.063);
    const wide = Size(800, 330), upright = Size(390, 700);
    final frame = LocalFrame(8.984, 47.0315);

    LakeCameraController opened(Size size) {
      final camera = lakeStartCamera(frame, box, aspect: size.aspectRatio);
      Node(name: 'camera').addComponent(camera);
      return camera
        ..viewportSize = size
        ..update(1 / 60);
    }

    void turnTo(LakeCameraController camera, Size size) {
      camera.viewportSize = size;
      refitLakeStart(camera, frame, box, aspect: size.aspectRatio);
      camera.update(1 / 60);
    }

    void expectWholeLake(LakeCameraController camera, Size size) {
      final screen = Offset.zero & size;
      for (final lon in [box.west, box.east]) {
        final (x, z) = frame.toLocal(lon, 47.0315);
        final at = camera.project(vm.Vector3(x, 0, z))!;
        expect(screen.contains(at), isTrue, reason: '$lon at $at');
      }
    }

    test('moves a camera still on its start pose', () {
      final camera = opened(wide);
      turnTo(camera, upright);
      expectWholeLake(camera, upright);
    });

    test('leaves a camera the diver moved, and goes home to the new pose', () {
      final camera = opened(wide)..position = vm.Vector3(500, 900, 0);
      turnTo(camera, upright);
      expect(camera.position.x, closeTo(500, 1e-3));
      expect(camera.position.y, closeTo(900, 1e-3));
      camera
        ..goHome()
        ..update(1 / 60);
      expectWholeLake(camera, upright);
    });

    test('leaves a camera the diver only turned', () {
      final camera = opened(wide)..look(const Offset(200, 0));
      final before = camera.position;
      turnTo(camera, upright);
      expect((camera.position - before).length, lessThan(1e-3));
    });

    test('does not pull a camera in that stood farther out', () {
      final camera = opened(upright);
      final far = camera.position + vm.Vector3(0, 100, -200);
      camera.position = far;
      turnTo(camera, wide);
      expect((camera.position - far).length, lessThan(1e-2));
    });
  });

  test('a lake too long to fit stays within the drawing distance', () {
    const box = LakeBbox(west: 6.1, south: 46.2, east: 7, north: 46.6);
    final frame = LocalFrame(6.55, 46.4);
    final camera = lakeStartCamera(frame, box, aspect: 0.5);
    final (x, z) = frame.toLocal(6.55, box.north);
    final toShore = vm.Vector3(x, 0, z) - camera.position;
    expect(
      toShore.dot(camera.forward),
      lessThan(LakeCameraController.viewDistance),
    );
  });

  test('a small lake lies in the picture, end to end', () {
    // A Finnish pond: 300 m by 750 m, no shore around it.
    const box = LakeBbox(
      west: 24.9973,
      south: 61,
      east: 25.0027,
      north: 61.0067,
    );
    final frame = LocalFrame(25, 61.00335);
    const size = Size(1440, 900);
    final camera = lakeStartCamera(frame, box, aspect: size.aspectRatio)
      ..viewportSize = size;
    for (final lat in [box.south, 61.00335, box.north]) {
      final (x, z) = frame.toLocal(25, lat);
      final at = camera.project(vm.Vector3(x, 0, z))!;
      expect((Offset.zero & size).contains(at), isTrue, reason: '$lat at $at');
    }
    expect(camera.homePitch, lessThan(-0.45), reason: 'looks further down');
  });

  test('a large lake keeps the usual pitch', () {
    const box = LakeBbox(west: 8.8, south: 47, east: 9.168, north: 47.063);
    final camera = lakeStartCamera(
      LocalFrame(8.984, 47.0315),
      box,
      aspect: 1.6,
    );
    expect(camera.homePitch, closeTo(-0.45, 1e-9));
  });

  test('a camera opened on a spot starts there and stays in a new shape', () {
    const box = LakeBbox(west: 8.8, south: 47, east: 9.168, north: 47.063);
    final frame = LocalFrame(8.984, 47.0315);
    final spot = vm.Vector3(1200, 160, -500);
    final camera = lakeStartCamera(
      frame,
      box,
      aspect: 2.4,
      focus: (at: spot, pitch: -0.5),
    );
    Node(name: 'camera').addComponent(camera);
    camera.update(1 / 60);
    refitLakeStart(camera, frame, box, aspect: 0.55, focused: true);
    camera.update(1 / 60);
    expect((camera.position - spot).length, lessThan(1e-3));
    expect(camera.home, spot);
    expect(camera.homePitch, -0.5);
    expect(camera.bounds, isNotNull);
  });
}
