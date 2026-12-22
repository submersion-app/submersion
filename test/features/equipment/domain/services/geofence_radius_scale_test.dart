import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/equipment/domain/services/geofence_radius_scale.dart';

void main() {
  group('GeofenceRadiusScale', () {
    test('reaches 500 km, starts at 500 m and defaults to 15 km', () {
      expect(GeofenceRadiusScale.minMeters, 500);
      expect(GeofenceRadiusScale.maxMeters, 500000);
      expect(GeofenceRadiusScale.defaultMeters, 15000);
    });

    test('the ends of the slider are the ends of the range', () {
      expect(GeofenceRadiusScale.toPosition(500), 0);
      expect(GeofenceRadiusScale.toPosition(500000), 1);
      expect(GeofenceRadiusScale.fromPosition(0), 500);
      expect(GeofenceRadiusScale.fromPosition(1), 500000);
    });

    test('is logarithmic: the middle of the slider is the geometric mean', () {
      // sqrt(500 * 500000) is about 15.8 km, snapped to the km.
      expect(GeofenceRadiusScale.fromPosition(0.5), 16000);
      // A third of the way along is 5 km: small radii keep room to set.
      expect(GeofenceRadiusScale.fromPosition(1 / 3), 5000);
    });

    test('positions outside 0..1 and radii outside the range clamp', () {
      expect(GeofenceRadiusScale.toPosition(10), 0);
      expect(GeofenceRadiusScale.toPosition(9e9), 1);
      expect(GeofenceRadiusScale.fromPosition(-1), 500);
      expect(GeofenceRadiusScale.fromPosition(2), 500000);
    });

    test('snaps to a step that grows with the radius', () {
      expect(GeofenceRadiusScale.snap(733), 750);
      expect(GeofenceRadiusScale.snap(4321), 4300);
      expect(GeofenceRadiusScale.snap(43210), 43000);
      expect(GeofenceRadiusScale.snap(432100), 430000);
    });

    test('snap clamps to the range', () {
      expect(GeofenceRadiusScale.snap(1), 500);
      expect(GeofenceRadiusScale.snap(1e7), 500000);
    });

    test('a nudge moves one slider step, snapped, within the range', () {
      final up = GeofenceRadiusScale.nudge(30000, up: true);
      expect(
        up,
        GeofenceRadiusScale.fromPosition(
          GeofenceRadiusScale.toPosition(30000) + GeofenceRadiusScale.step,
        ),
      );
      expect(up, greaterThan(30000));
      expect(GeofenceRadiusScale.nudge(30000, up: false), lessThan(30000));
      expect(GeofenceRadiusScale.nudge(500000, up: true), 500000);
      expect(GeofenceRadiusScale.nudge(500, up: false), 500);
    });

    test('a position round-trips through a radius', () {
      for (final meters in [500.0, 15000.0, 100000.0, 500000.0]) {
        expect(
          GeofenceRadiusScale.fromPosition(
            GeofenceRadiusScale.toPosition(meters),
          ),
          meters,
        );
      }
    });
  });
}
