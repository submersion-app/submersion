import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/insights/domain/map/map_route_records.dart';
import 'package:submersion/features/tracks/domain/tracks_query.dart';

void main() {
  MapTrip trip({
    List<LatLng> sites = const [],
    List<LatLng> stops = const [],
  }) => MapTrip(
    id: 't',
    name: 'Trip',
    type: TripType.liveaboard,
    divesInScope: sites.length,
    sitePoints: sites,
    routeStops: stops,
  );

  group('mapCentre', () {
    test('one point is its own middle', () {
      expect(mapCentre(const [LatLng(12, -68)]), const LatLng(12, -68));
    });

    test('two points on the equator average to the point between', () {
      final centre = mapCentre(const [LatLng(0, 10), LatLng(0, 30)])!;
      expect(centre.latitude, closeTo(0, 1e-9));
      expect(centre.longitude, closeTo(20, 1e-9));
    });

    test('points either side of the date line average to the date line, '
        'not to Greenwich', () {
      final centre = mapCentre(const [LatLng(-17, 179), LatLng(-17, -179)])!;
      expect(centre.longitude.abs(), closeTo(180, 1e-6));
      expect(centre.latitude, closeTo(-17, 0.1));
    });

    test('no points, or two antipodes, have no middle', () {
      expect(mapCentre(const []), isNull);
      expect(mapCentre(const [LatLng(0, 0), LatLng(0, 180)]), isNull);
    });
  });

  group('MapTrip.labelPoint', () {
    test('sits at the middle of the dive sites', () {
      final point = trip(
        sites: const [LatLng(0, 10), LatLng(0, 30)],
        stops: const [LatLng(50, 50)],
      ).labelPoint!;
      expect(point.longitude, closeTo(20, 1e-9));
    });

    test('with no dive sites it uses the route stops', () {
      expect(
        trip(stops: const [LatLng(4.17, 73.51)]).labelPoint,
        const LatLng(4.17, 73.51),
      );
    });

    test('with neither it has no label point', () {
      expect(trip().labelPoint, isNull);
    });
  });

  test('a capped list reports how many it dropped', () {
    final start = DateTime.utc(2025);
    final tracks = MapTracks([
      MapTrackRef(id: 'a', start: start, end: start),
    ], 5);
    expect(tracks.dropped, 4);
    expect(MapTracks.empty.dropped, 0);
  });

  test('the map draws no more tracks of a kind than the Tracks overview '
      'draws in all', () {
    expect(kMapTrackLimit, kTracksOverviewLimit);
    expect(kMapRouteLimit, kTracksOverviewLimit);
  });
}
