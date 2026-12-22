import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/terrain/tile_geometry.dart';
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
      final camera = lakeStartCamera(frame, box);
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
}
