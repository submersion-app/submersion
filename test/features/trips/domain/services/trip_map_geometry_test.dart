import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

import 'package:submersion/features/trips/domain/entities/trip_map_point.dart';
import 'package:submersion/features/trips/domain/services/trip_map_geometry.dart';

TripMapPoint _site(
  String id,
  double lat,
  double lon, {
  TripMapPointKind kind = TripMapPointKind.diveSite,
}) => TripMapPoint(
  tripId: 'T',
  latitude: lat,
  longitude: lon,
  kind: kind,
  label: id,
  siteId: id,
);

TripMapPoint _stop(String port, double lat, double lon, DateTime date) =>
    TripMapPoint(
      tripId: 'T',
      latitude: lat,
      longitude: lon,
      kind: TripMapPointKind.itineraryStop,
      label: port,
      date: date,
    );

/// Where a trip is pinned and how its stops are joined (issue #5886).
void main() {
  group('tripMapAnchor', () {
    test('one point is its own anchor', () {
      final anchor = tripMapAnchor([_site('a', 12.1, -68.2)])!;
      expect(anchor.latitude, closeTo(12.1, 1e-9));
      expect(anchor.longitude, closeTo(-68.2, 1e-9));
    });

    test('no points has no anchor', () {
      expect(tripMapAnchor(const []), isNull);
    });

    test('an anchor sits between its points', () {
      final anchor = tripMapAnchor([_site('a', 10, 20), _site('b', 12, 22)])!;
      expect(anchor.latitude, closeTo(11, 0.01));
      expect(anchor.longitude, closeTo(21, 0.01));
    });

    test('an anchor across the date line sits in the Pacific', () {
      final anchor = tripMapAnchor([
        _site('fiji', -17.7, 178.0),
        _site('samoa', -13.8, -172.0),
      ])!;
      expect(anchor.longitude.abs(), greaterThan(170));
    });

    test('points on opposite sides of the globe fall back to the first', () {
      final anchor = tripMapAnchor([_site('a', 0, 0), _site('b', 0, 180)])!;
      expect(anchor, const LatLng(0, 0));
    });
  });

  group('tripRouteStops', () {
    test(
      'the route is the stops in date order, repeats of a port collapsed',
      () {
        final route = tripRouteStops([
          _stop('Misool', -1.95, 130.35, DateTime(2027, 3, 9)),
          _stop('Sorong', -0.88, 131.26, DateTime(2027, 3, 3)),
          _stop('Wayag', -0.17, 130.03, DateTime(2027, 3, 6)),
          _stop('Wayag', -0.17, 130.03, DateTime(2027, 3, 7)),
          _site('blue-magic', -0.5, 130.6),
        ]);
        expect(route.map((p) => p.label), ['Sorong', 'Wayag', 'Misool']);
      },
    );

    test('a port visited again later stays on the route', () {
      final route = tripRouteStops([
        _stop('Sorong', -0.88, 131.26, DateTime(2027, 3, 3)),
        _stop('Wayag', -0.17, 130.03, DateTime(2027, 3, 6)),
        _stop('Sorong', -0.88, 131.26, DateTime(2027, 3, 14)),
      ]);
      expect(route.map((p) => p.label), ['Sorong', 'Wayag', 'Sorong']);
    });
  });

  group('tripMapPinPoints', () {
    test('pins keep one point per site and one per stop place', () {
      final pins = tripMapPinPoints([
        _site('a', 1, 1, kind: TripMapPointKind.wishedSite),
        _site('a', 1, 1),
        _stop('Sorong', -0.88, 131.26, DateTime(2027, 3, 3)),
        _stop('Sorong', -0.88, 131.26, DateTime(2027, 3, 14)),
      ]);
      expect(pins, hasLength(2));
      // A dive at the site outranks the wish for it.
      expect(pins.first.kind, TripMapPointKind.diveSite);
      expect(pins.last.kind, TripMapPointKind.itineraryStop);
    });

    test('sites come before stops', () {
      final pins = tripMapPinPoints([
        _stop('Sorong', -0.88, 131.26, DateTime(2027, 3, 3)),
        _site('b', 2, 2, kind: TripMapPointKind.wishedSite),
      ]);
      expect(pins.map((p) => p.label), ['b', 'Sorong']);
    });
  });
}
