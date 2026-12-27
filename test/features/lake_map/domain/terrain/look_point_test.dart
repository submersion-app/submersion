import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/lake_map/domain/terrain/look_point.dart';
import 'package:submersion/features/lake_map/domain/terrain/terrain_lod_selector.dart';

void main() {
  test('looking down, the point is where the view axis meets the water', () {
    final (x, z) = waterLookPoint(
      const Vec3(10, 100, 20),
      const Vec3(0, -1, 1),
    );
    expect(x, closeTo(10, 1e-9));
    expect(z, closeTo(120, 1e-9));
  });

  test('a look towards the horizon reaches no further than the reach', () {
    final (x, z) = waterLookPoint(
      const Vec3(0, 100, 0),
      const Vec3(1, -0.001, 0),
    );
    expect(x, closeTo(kLookReachMeters, 1e-6));
    expect(z, 0);
    final (nearX, _) = waterLookPoint(
      const Vec3(0, 100, 0),
      const Vec3(1, -0.001, 0),
      reach: 250,
    );
    expect(nearX, closeTo(250, 1e-6));
  });

  test('looking up, or from under water, it is the point below the '
      'camera', () {
    expect(waterLookPoint(const Vec3(5, 100, 7), const Vec3(0, 0.2, 1)), (
      5.0,
      7.0,
    ));
    expect(waterLookPoint(const Vec3(5, -12, 7), const Vec3(0, -1, 1)), (
      5.0,
      7.0,
    ));
  });
}
