import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/features/equipment/presentation/widgets/geofence_map_layers.dart';

void main() {
  group('geofenceExtentPoints', () {
    test('reaches the radius north, east, south and west', () {
      const center = LatLng(0, 0);
      final [north, east, south, west] = geofenceExtentPoints(center, 111320);

      expect(north.latitude, closeTo(1, 1e-9));
      expect(south.latitude, closeTo(-1, 1e-9));
      expect(east.longitude, closeTo(1, 1e-9));
      expect(west.longitude, closeTo(-1, 1e-9));
      // On the equator a degree each way is about the radius.
      expect(
        const Distance().as(LengthUnit.Kilometer, center, east),
        closeTo(111, 1),
      );
    });

    test('widens in longitude away from the equator', () {
      final [_, east, _, _] = geofenceExtentPoints(const LatLng(60, 0), 111320);
      expect(east.longitude, closeTo(2, 1e-6));
    });

    test('wraps across the date line', () {
      final [_, east, _, west] = geofenceExtentPoints(
        const LatLng(-17, 179.5),
        500000,
      );
      expect(east.longitude, lessThan(-170));
      expect(west.longitude, greaterThan(170));
    });

    test('stops short of the poles', () {
      final [north, east, _, _] = geofenceExtentPoints(
        const LatLng(84, 10),
        500000,
      );
      expect(north.latitude, 85);
      expect(east.longitude, inInclusiveRange(-180, 180));
    });
  });

  test('the edge handle sits due east of the centre', () {
    const center = LatLng(36.6, -121.9);
    final edge = geofenceEdgePoint(center, 20000);
    expect(edge.latitude, center.latitude);
    expect(edge.longitude, greaterThan(center.longitude));
  });

  test('near the date line the handle stays beside its centre', () {
    const center = LatLng(-17, 179.9);
    final edge = geofenceEdgePoint(center, 50000);
    // Past 180 rather than wrapped to about -179.6, a world away on screen.
    expect(edge.longitude, greaterThan(180));
    expect(
      const Distance().as(LengthUnit.Kilometer, center, edge),
      closeTo(50, 1),
    );
  });

  test('the fences key tells swapped coordinates apart', () {
    // LatLng's own hash adds latitude and longitude, so these two collide.
    expect(
      geofencesKey([(const LatLng(10, 20), 1000)]),
      isNot(geofencesKey([(const LatLng(20, 10), 1000)])),
    );
    expect(
      geofencesKey([(const LatLng(10, 20), 1000)]),
      geofencesKey([(const LatLng(10, 20), 1000)]),
    );
    expect(
      geofencesKey([(const LatLng(10, 20), 1000)]),
      isNot(geofencesKey([(const LatLng(10, 20), 2000)])),
    );
  });

  test('a fit frames nothing without fences', () {
    expect(geofencesCameraFit(const []), isNull);
    expect(geofencesCameraFit([(const LatLng(1, 2), 1000)]), isNotNull);
  });
}
