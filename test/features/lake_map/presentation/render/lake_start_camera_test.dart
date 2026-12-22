import 'package:flutter/widgets.dart';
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
}
