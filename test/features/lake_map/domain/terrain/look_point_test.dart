import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/lake_map/domain/terrain/look_point.dart';
import 'package:submersion/features/lake_map/domain/terrain/terrain_lod_selector.dart';

void main() {
  test('looking down, the point is where the view axis meets the water', () {
    final at = waterLookPoint(const Vec3(10, 100, 20), const Vec3(0, -1, 1));
    expect(at.x, closeTo(10, 1e-9));
    expect(at.z, closeTo(120, 1e-9));
  });

  test('a look towards the horizon reaches no further than the reach', () {
    final at = waterLookPoint(const Vec3(0, 100, 0), const Vec3(1, -0.001, 0));
    expect(at.x, closeTo(kLookReachMeters, 1e-6));
    expect(at.z, 0);
    final near = waterLookPoint(
      const Vec3(0, 100, 0),
      const Vec3(1, -0.001, 0),
      reach: 250,
    );
    expect(near.x, closeTo(250, 1e-6));
  });

  test('looking up, or from under water, it is the point below the '
      'camera', () {
    final up = waterLookPoint(const Vec3(5, 100, 7), const Vec3(0, 0.2, 1));
    expect((up.x, up.z), (5.0, 7.0));
    final under = waterLookPoint(const Vec3(5, -12, 7), const Vec3(0, -1, 1));
    expect((under.x, under.z), (5.0, 7.0));
  });

  test('the range is how far the camera is from the point it looks at', () {
    expect(
      waterLookPoint(const Vec3(10, 300, 20), const Vec3(0, -3, 4)).range,
      closeTo(500, 1e-9),
    );
    expect(
      waterLookPoint(const Vec3(0, 100, 0), const Vec3(1, -0.001, 0)).range,
      closeTo(sqrt(6000 * 6000 + 100 * 100), 1e-6),
    );
    expect(
      waterLookPoint(const Vec3(5, 100, 7), const Vec3(0, 0.2, 1)).range,
      100,
    );
    expect(
      waterLookPoint(const Vec3(5, -12, 7), const Vec3(0, -1, 1)).range,
      12,
    );
  });
}
