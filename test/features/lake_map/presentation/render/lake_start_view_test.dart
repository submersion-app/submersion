import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/lake_map/presentation/render/lake_start_view.dart';

void main() {
  const fovY = 60 * math.pi / 180;

  /// Angle below the horizon at which the camera sees the point [z] ahead
  /// of it on the water surface (y = 0).
  double below(LakeStartView view, double z) =>
      math.atan2(view.position.y, z - view.position.z);

  /// Whether the water surface at [z] lies inside the vertical field of view.
  bool inView(LakeStartView view, double z) {
    final a = below(view, z);
    return a >= -view.pitch - fovY / 2 && a <= -view.pitch + fovY / 2;
  }

  test('a large lake keeps the usual view', () {
    // Walensee: some 20 km long east to west, 2 km wide.
    final view = lakeStartView(halfX: 10000, halfZ: 1000);
    expect(view.pitch, closeTo(-0.45, 1e-9));
    expect(view.position.y, 6000);
    expect(inView(view, 0), isTrue);
  });

  test('a small lake lies in the picture, end to end', () {
    // A Finnish pond: 300 m by 750 m, no shore around it.
    final view = lakeStartView(halfX: 150, halfZ: 375);
    expect(view.position.y, 2000, reason: 'high above any shore');
    for (final z in [-375.0, 0.0, 375.0]) {
      expect(inView(view, z), isTrue, reason: 'z $z');
    }
    expect(view.pitch, lessThan(-0.45), reason: 'looks further down');
  });

  test('the view tilts smoothly as lakes get smaller', () {
    var last = 0.0;
    for (var half = 4000.0; half >= 50; half /= 1.25) {
      final pitch = lakeStartView(halfX: half, halfZ: half).pitch;
      expect(pitch, lessThanOrEqualTo(last + 1e-12));
      last = pitch;
      final view = lakeStartView(halfX: half, halfZ: half);
      expect(inView(view, 0), isTrue, reason: 'half $half');
    }
  });

  test('the camera starts south of the lake, looking north', () {
    final view = lakeStartView(halfX: 500, halfZ: 800);
    expect(view.position.x, 0);
    expect(view.position.z, lessThan(-800));
  });
}
