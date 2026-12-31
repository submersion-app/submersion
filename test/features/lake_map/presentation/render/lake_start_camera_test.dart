import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_scene/scene.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math.dart' as vm;

import 'package:submersion/features/lake_map/domain/entities/lake_overlay.dart';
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

    test('a ceiling of its own holds, also after the view is turned', () {
      // A terrain that follows the camera has no extent to see whole: the
      // box is the camera's room, and would lift the ceiling with it.
      final free = lakeStartCamera(frame, box, aspect: wide.aspectRatio);
      expect(free.bounds!.maxY, greaterThanOrEqualTo(15000));
      final camera = lakeStartCamera(
        frame,
        box,
        aspect: wide.aspectRatio,
        ceiling: 9000,
      );
      expect(camera.bounds!.maxY, 9000);
      expect(camera.bounds!.minX, free.bounds!.minX);
      refitLakeStart(
        camera,
        frame,
        box,
        aspect: upright.aspectRatio,
        ceiling: 9000,
      );
      expect(camera.bounds!.maxY, 9000);
    });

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

    /// Runs the flight under way to its end.
    void land(LakeCameraController camera) {
      for (var i = 0; i < 300 && camera.advanceFlight(1 / 60); i++) {
        camera.update(1 / 60);
      }
      camera.update(1 / 60);
      expect(camera.flying, isFalse);
    }

    test('sends a camera on its way home to the new pose', () {
      final camera = opened(wide)..position = vm.Vector3(500, 900, 0);
      camera.flyHome();
      for (var i = 0; i < 30; i++) {
        camera
          ..advanceFlight(1 / 60)
          ..update(1 / 60);
      }
      turnTo(camera, upright);
      expect(camera.flying, isTrue, reason: 'it flies on, without a jump');
      land(camera);
      expect(camera.atHome, isTrue);
      expectWholeLake(camera, upright);
      // At home again, so the next change of shape moves it along.
      turnTo(camera, wide);
      expect(camera.atHome, isTrue);
    });

    test('lets a flight to a site go on', () {
      final camera = opened(wide)..flyTo(vm.Vector3(2000, 0, 500));
      camera
        ..advanceFlight(1 / 60)
        ..update(1 / 60);
      turnTo(camera, upright);
      expect(camera.flying, isTrue);
      land(camera);
      expect(camera.atHome, isFalse);
      expect(camera.position.y, closeTo(160, 1));
    });

    test('leaves a camera whose flight home the diver stopped', () {
      final camera = opened(wide)..position = vm.Vector3(500, 900, 0);
      camera
        ..flyHome()
        ..advanceFlight(1 / 60)
        ..update(1 / 60)
        ..stopFlight();
      final before = camera.position;
      turnTo(camera, upright);
      expect(camera.flying, isFalse);
      expect((camera.position - before).length, lessThan(1e-3));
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

  group('a small lake', () {
    /// A box [halfX] by [halfZ] metres around (9, 47).
    (LocalFrame, LakeBbox) lake(double halfX, double halfZ) {
      final frame = LocalFrame(9, 47);
      final (x, _) = frame.toLocal(9.01, 47);
      final (_, z) = frame.toLocal(9, 47.01);
      final lon = halfX / x.abs() * 0.01, lat = halfZ / z.abs() * 0.01;
      return (
        frame,
        LakeBbox(
          west: 9 - lon,
          south: 47 - lat,
          east: 9 + lon,
          north: 47 + lat,
        ),
      );
    }

    for (final (name, size) in [
      ('an upright phone', const Size(390, 700)),
      ('a desktop', const Size(1440, 900)),
    ]) {
      test('lies in the picture end to end on $name', () {
        // A Finnish pond: 300 m by 750 m, no shore around it.
        final (frame, box) = lake(150, 375);
        final camera = lakeStartCamera(frame, box, aspect: size.aspectRatio)
          ..viewportSize = size;
        expect(camera.position.y, greaterThanOrEqualTo(2000 - 1e-3));
        final screen = Offset.zero & size;
        for (final z in [-375.0, 0.0, 375.0]) {
          final at = camera.project(vm.Vector3(0, 0, z))!;
          expect(screen.contains(at), isTrue, reason: 'z $z at $at');
        }
        expect(camera.homePitch, lessThan(-0.45));
      });
    }

    test('is seen steeper the smaller it is, a large one as usual', () {
      double pitch(double half) {
        final (frame, box) = lake(half, half);
        return lakeStartCamera(frame, box, aspect: 1.6).homePitch;
      }

      expect(pitch(10000), closeTo(-0.45, 1e-9));
      var last = pitch(10000);
      for (var half = 4000.0; half >= 50; half /= 1.25) {
        final next = pitch(half);
        expect(next, lessThanOrEqualTo(last + 1e-9), reason: 'half $half');
        last = next;
      }
    });

    test('is found again by going home', () {
      final (frame, box) = lake(150, 375);
      final camera = lakeStartCamera(frame, box, aspect: 1.6);
      Node(name: 'camera').addComponent(camera);
      camera.update(1);
      expect(camera.atHome, isTrue);
      final start = camera.forward;
      camera
        ..look(const Offset(300, -200))
        ..update(1)
        ..goHome()
        ..update(1);
      expect((camera.forward - start).length, lessThan(1e-5));
    });
  });

  group('opened at a dive site', () {
    const box = LakeBbox(west: 8.8, south: 47, east: 9.168, north: 47.063);
    const site = LakeOverlayPoint(
      longitude: 8.9,
      latitude: 47.02,
      depthMeters: 40,
    );
    const size = Size(800, 600);
    final frame = LocalFrame(8.984, 47.0315);

    LakeCameraController opened({double exaggeration = 1}) => lakeStartCamera(
      frame,
      box,
      aspect: size.aspectRatio,
      focus: site,
      exaggeration: exaggeration,
    )..viewportSize = size;

    test('it looks at the site from close by, in deeper terrain too', () {
      final (x, z) = frame.toLocal(site.longitude, site.latitude);
      for (final exaggeration in [1.0, 3.0]) {
        final camera = opened(exaggeration: exaggeration);
        final spot = vm.Vector3(x, -40 * exaggeration, z);
        final at = camera.project(spot)!;
        expect((at - size.center(Offset.zero)).distance, lessThan(1));
        expect((spot - camera.position).length, lessThan(600));
      }
    });

    test('a turned phone leaves its start pose at the site', () {
      final camera = opened();
      Node(name: 'camera').addComponent(camera);
      camera.update(1 / 60);
      final start = camera.position;
      refitLakeStart(camera, frame, box, aspect: 0.5, atFocus: true);
      camera.update(1 / 60);
      expect((camera.position - start).length, lessThan(1e-3));
      expect((camera.home! - start).length, lessThan(1e-3));
      expect(camera.homePitch, closeTo(-math.atan2(200, 320), 1e-9));
    });
  });
}
