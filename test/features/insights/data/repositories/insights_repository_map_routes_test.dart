import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';

import '../../../../helpers/test_database.dart';
import 'map_test_seed.dart';

void main() {
  late InsightsRepository repository;
  late MapTestSeed seed;

  setUp(() async {
    final db = await setUpTestDatabase();
    repository = InsightsRepository();
    seed = MapTestSeed(db);
  });

  tearDown(tearDownTestDatabase);

  DateTime day(int d, [int hour = 9, int minute = 0]) =>
      DateTime.utc(2025, 3, d, hour, minute);

  /// A filter that keeps only March 10th.
  DiveFilterState on10th() =>
      DiveFilterState(startDate: day(10, 0), endDate: day(10, 0));

  group('getMapTracks', () {
    test('with no filter every finished track is returned, newest '
        'first', () async {
      final older = await seed.gpsTrack(start: day(1), end: day(1, 12));
      final newer = await seed.gpsTrack(
        start: day(5),
        end: day(5, 12),
        name: ' Klein Bonaire ',
      );

      final result = await repository.getMapTracks();
      expect([for (final t in result.tracks) t.id], [newer, older]);
      expect(result.total, 2);
      expect(result.tracks.first.name, 'Klein Bonaire');
      expect(result.tracks.first.start, day(5));
      expect(result.tracks.first.end, day(5, 12));
      expect(result.tracks.last.name, isNull);
    });

    test('a track still recording is left out', () async {
      await seed.gpsTrack(start: day(1), end: null);
      final result = await repository.getMapTracks();
      expect(result.tracks, isEmpty);
      expect(result.total, 0);
    });

    test('with a filter, a track is kept when an in-scope dive starts '
        'inside its window', () async {
      final matched = await seed.gpsTrack(start: day(10, 8), end: day(10, 12));
      await seed.gpsTrack(start: day(11, 8), end: day(11, 12));
      await seed.dive(siteId: null, at: day(10, 9));
      await seed.dive(siteId: null, at: day(11, 9));

      final result = await repository.getMapTracks(filter: on10th());
      expect([for (final t in result.tracks) t.id], [matched]);
      expect(result.total, 1);
    });

    test('a dive 30 minutes before the start matches and 31 does '
        'not', () async {
      final track = await seed.gpsTrack(start: day(10, 10), end: day(10, 12));
      await seed.dive(siteId: null, at: day(10, 9, 30));
      expect(
        (await repository.getMapTracks(filter: on10th())).tracks.single.id,
        track,
      );
    });

    test('a dive 31 minutes before the start does not match', () async {
      await seed.gpsTrack(start: day(10, 10), end: day(10, 12));
      await seed.dive(siteId: null, at: day(10, 9, 29));
      expect((await repository.getMapTracks(filter: on10th())).tracks, isEmpty);
    });

    test('a dive 30 minutes after the end matches and 31 does not', () async {
      final track = await seed.gpsTrack(start: day(10, 8), end: day(10, 10));
      await seed.dive(siteId: null, at: day(10, 10, 30));
      expect(
        (await repository.getMapTracks(filter: on10th())).tracks.single.id,
        track,
      );

      final late = await seed.gpsTrack(start: day(10, 14), end: day(10, 15));
      await seed.dive(siteId: null, at: day(10, 15, 31));
      final ids = [
        for (final t in (await repository.getMapTracks(
          filter: on10th(),
        )).tracks)
          t.id,
      ];
      expect(ids, isNot(contains(late)));
    });

    test('a dive is matched by its entry time before its date', () async {
      final track = await seed.gpsTrack(start: day(10, 14), end: day(10, 16));
      // Logged at 09:00 but the computer says it started at 15:00.
      await seed.dive(siteId: null, at: day(10, 9), entryTime: day(10, 15));
      expect(
        (await repository.getMapTracks(filter: on10th())).tracks.single.id,
        track,
      );
    });

    test('a trimmed track matches on its trimmed window', () async {
      // Recorded 06:00 to 18:00, trimmed to 13:00 to 15:00: the morning
      // dive no longer belongs to it.
      await seed.gpsTrack(
        start: day(10, 6),
        end: day(10, 18),
        trimStart: day(10, 13),
        trimEnd: day(10, 15),
      );
      await seed.dive(siteId: null, at: day(10, 9));
      expect((await repository.getMapTracks(filter: on10th())).tracks, isEmpty);

      await seed.dive(siteId: null, at: day(10, 14));
      final kept = (await repository.getMapTracks(filter: on10th())).tracks;
      expect(kept.single.start, day(10, 13));
      expect(kept.single.end, day(10, 15));
    });

    test("under a filter, a track matching only another diver's, a planned "
        'or an excluded dive is left out', () async {
      final me = await seed.diver();
      final other = await seed.diver(name: 'Other');
      await seed.gpsTrack(start: day(10, 8), end: day(10, 12));
      await seed.dive(siteId: null, diverId: other, at: day(10, 9));
      await seed.dive(siteId: null, diverId: me, at: day(10, 9), planned: true);
      await seed.dive(
        siteId: null,
        diverId: me,
        at: day(10, 10),
        excluded: true,
      );

      final filtered = await repository.getMapTracks(
        diverId: me,
        filter: on10th(),
      );
      expect(filtered.tracks, isEmpty);
      // With no filter it is the diver's record all the same.
      expect((await repository.getMapTracks(diverId: me)).tracks, hasLength(1));
    });

    test('the cap keeps the newest and reports the total', () async {
      for (var d = 1; d <= 5; d++) {
        await seed.gpsTrack(start: day(d), end: day(d, 12));
      }
      final result = await repository.getMapTracks(limit: 2);
      expect([for (final t in result.tracks) t.start], [day(5), day(4)]);
      expect(result.total, 5);
      expect(result.dropped, 3);
    });
  });

  group('getMapRoutes', () {
    test('an anchored track linked to an in-scope dive is returned with '
        'what its card says', () async {
      final dive = await seed.dive(siteId: null, at: day(10));
      final route = await seed.navTrack(
        diveId: dive,
        anchor: (12.08, -68.28),
        name: ' Wall run ',
        start: day(10, 9),
        distance: 412,
        maxDepth: 31.5,
      );

      final result = await repository.getMapRoutes(filter: on10th());
      final ref = result.routes.single;
      expect(ref.id, route);
      expect(ref.name, 'Wall run');
      expect(ref.start, day(10, 9));
      expect(ref.distanceMeters, 412);
      expect(ref.maxDepthMeters, 31.5);
      expect(ref.anchor, const LatLng(12.08, -68.28));
      expect(result.total, 1);
      expect(result.unanchored, 0);
    });

    test('a track with no label is named by its file', () async {
      await seed.navTrack(anchor: (12, -68), sourceRef: 'dive42.enc');
      expect(
        (await repository.getMapRoutes()).routes.single.name,
        'dive42.enc',
      );
    });

    test('a track with no anchor, or one out of range, is counted and not '
        'returned', () async {
      await seed.navTrack();
      await seed.navTrack(anchor: (95, 10));
      await seed.navTrack(anchor: (12, -68));

      final result = await repository.getMapRoutes();
      expect(result.routes, hasLength(1));
      expect(result.total, 1);
      expect(result.unanchored, 2);
    });

    test('an unlinked track shows with no filter and not with one', () async {
      await seed.dive(siteId: null, at: day(10));
      await seed.navTrack(anchor: (12, -68));

      expect((await repository.getMapRoutes()).routes, hasLength(1));
      final filtered = await repository.getMapRoutes(filter: on10th());
      expect(filtered.routes, isEmpty);
      expect(filtered.unanchored, 0);
    });

    test('under a filter, a track on a dive the filter drops, or on an '
        'excluded dive, is left out', () async {
      final kept = await seed.dive(siteId: null, at: day(10));
      final dropped = await seed.dive(siteId: null, at: day(11));
      final excluded = await seed.dive(
        siteId: null,
        at: day(10),
        excluded: true,
      );
      final on = await seed.navTrack(diveId: kept, anchor: (12, -68));
      await seed.navTrack(diveId: dropped, anchor: (12, -68));
      await seed.navTrack(diveId: excluded, anchor: (12, -68));

      final filtered = await repository.getMapRoutes(filter: on10th());
      expect([for (final r in filtered.routes) r.id], [on]);
      // With no filter all three are the diver's records.
      expect((await repository.getMapRoutes()).routes, hasLength(3));
    });

    test("another diver's track is left out and an ownerless one is "
        'kept', () async {
      final me = await seed.diver();
      final other = await seed.diver(name: 'Other');
      final mine = await seed.navTrack(diverId: me, anchor: (12, -68));
      final ownerless = await seed.navTrack(anchor: (12.1, -68));
      await seed.navTrack(diverId: other, anchor: (12.2, -68));

      final result = await repository.getMapRoutes(diverId: me);
      expect({for (final r in result.routes) r.id}, {mine, ownerless});
    });

    test('the cap keeps the newest anchored tracks and reports the '
        'total', () async {
      for (var d = 1; d <= 4; d++) {
        await seed.navTrack(anchor: (12, -68), start: day(d));
      }
      await seed.navTrack(start: day(9));

      final result = await repository.getMapRoutes(limit: 2);
      expect([for (final r in result.routes) r.start], [day(4), day(3)]);
      expect(result.total, 4);
      expect(result.dropped, 2);
      expect(result.unanchored, 1);
    });
  });

  group('getMapTrips', () {
    test('a trip with in-scope dives carries their site positions once '
        'each', () async {
      final trip = await seed.trip(
        name: 'Bonaire',
        start: day(1),
        end: day(8),
        type: 'resort',
      );
      final a = await seed.site(lat: 12.08, lon: -68.28);
      final b = await seed.site(lat: 12.2, lon: -68.35);
      await seed.dive(siteId: a, tripId: trip);
      await seed.dive(siteId: a, tripId: trip);
      await seed.dive(siteId: b, tripId: trip);
      // A dive with no site still counts as a dive.
      await seed.dive(siteId: null, tripId: trip);

      final result = await repository.getMapTrips();
      final mapped = result.trips.single;
      expect(mapped.id, trip);
      expect(mapped.name, 'Bonaire');
      // A trip's days are the device's own midnights, as its page reads
      // them.
      expect(mapped.start, day(1).toLocal());
      expect(mapped.end, day(8).toLocal());
      expect(mapped.type, TripType.resort);
      expect(mapped.divesInScope, 4);
      expect(mapped.sitePoints.toSet(), {
        const LatLng(12.08, -68.28),
        const LatLng(12.2, -68.35),
      });
      expect(mapped.sitePoints, hasLength(2));
      expect(mapped.routeStops, isEmpty);
      expect(result.unplaced, 0);
    });

    test("a side trip's dives count for its larger trip, and the side "
        'trip is not drawn on its own', () async {
      final parent = await seed.trip(name: 'Egypt');
      final side = await seed.trip(name: 'Dahab days', parentTripId: parent);
      final a = await seed.site(lat: 27.9, lon: 34.3);
      final b = await seed.site(lat: 28.5, lon: 34.5);
      await seed.dive(siteId: a, tripId: parent);
      await seed.dive(siteId: b, tripId: side);

      final result = await repository.getMapTrips();
      expect([for (final t in result.trips) t.id], [parent]);
      expect(result.trips.single.divesInScope, 2);
      expect(result.trips.single.sitePoints, hasLength(2));
    });

    test('with a filter, a trip with no in-scope dive is dropped', () async {
      final kept = await seed.trip(name: 'March 10');
      final dropped = await seed.trip(name: 'March 20');
      final site = await seed.site();
      await seed.dive(siteId: site, tripId: kept, at: day(10));
      await seed.dive(siteId: site, tripId: dropped, at: day(20));

      final result = await repository.getMapTrips(filter: on10th());
      expect([for (final t in result.trips) t.id], [kept]);
      expect(result.unplaced, 0);
    });

    test('with no filter, a trip with only planned dives is kept and '
        'placed by its itinerary', () async {
      final upcoming = await seed.trip(
        name: 'Maldives 2027',
        start: day(20),
        type: 'liveaboard',
      );
      await seed.dive(
        siteId: await seed.site(lat: 4.2, lon: 73.5),
        tripId: upcoming,
        planned: true,
      );
      await seed.itineraryDay(upcoming, 1, date: day(20), at: (4.17, 73.51));

      final unfiltered = await repository.getMapTrips();
      final trip = unfiltered.trips.single;
      expect(trip.divesInScope, 0);
      expect(trip.sitePoints, isEmpty);
      expect(trip.labelPoint, const LatLng(4.17, 73.51));
      // No filter can select it: it has no logged dive.
      expect((await repository.getMapTrips(filter: on10th())).trips, isEmpty);
    });

    test('route stops run embark, days in order, disembark, and a day '
        'without a position is skipped', () async {
      final trip = await seed.trip(
        start: day(1),
        end: day(4),
        type: 'liveaboard',
        liveaboardName: 'Old name',
      );
      await seed.liveaboard(
        trip,
        vessel: 'Blue Horizon',
        embark: (27.25, 33.83),
        disembark: (26.1, 34.28),
      );
      // Inserted out of order.
      await seed.itineraryDay(trip, 3, date: day(3), at: (25.3, 34.86));
      await seed.itineraryDay(trip, 1, date: day(1), at: (27.0, 33.9));
      await seed.itineraryDay(trip, 2, date: day(2));

      final mapped = (await repository.getMapTrips()).trips.single;
      expect(mapped.routeStops, const [
        LatLng(27.25, 33.83),
        LatLng(27.0, 33.9),
        LatLng(25.3, 34.86),
        LatLng(26.1, 34.28),
      ]);
      expect(mapped.type, TripType.liveaboard);
      expect(mapped.vesselName, 'Blue Horizon');
    });

    test('the vessel falls back to the name older versions kept', () async {
      final trip = await seed.trip(
        type: 'liveaboard',
        liveaboardName: ' Emperor Elite ',
      );
      await seed.dive(siteId: await seed.site(), tripId: trip);
      expect(
        (await repository.getMapTrips()).trips.single.vesselName,
        'Emperor Elite',
      );
    });

    test('a trip with no dive site and no stop is kept as unplaced', () async {
      await seed.trip(name: 'Booked, nothing else yet');
      final result = await repository.getMapTrips();
      expect(result.trips, isEmpty);
      expect(result.unplaced, 1);
    });

    test('a trip with no dates has no itinerary stops', () async {
      final trip = await seed.trip();
      await seed.itineraryDay(trip, 1, date: day(1), at: (27.0, 33.9));
      final result = await repository.getMapTrips();
      expect(result.trips, isEmpty);
      expect(result.unplaced, 1);
    });

    test("a trip the diver cannot see is left out, and another diver's "
        'dives on a visible trip add nothing', () async {
      final me = await seed.diver();
      final other = await seed.diver(name: 'Other');
      final mine = await seed.trip(name: 'Mine', diverId: me);
      final theirs = await seed.trip(name: 'Theirs', diverId: other);
      final site = await seed.site();
      await seed.dive(siteId: site, tripId: mine, diverId: me);
      await seed.dive(siteId: site, tripId: mine, diverId: other);
      await seed.dive(siteId: site, tripId: theirs, diverId: other);

      final result = await repository.getMapTrips(diverId: me);
      expect([for (final t in result.trips) t.id], [mine]);
      expect(result.trips.single.divesInScope, 1);
    });

    test('a dive at a site the map cannot draw counts and adds no '
        'position', () async {
      final trip = await seed.trip();
      await seed.dive(siteId: await seed.site(lat: 95, lon: 10), tripId: trip);
      final result = await repository.getMapTrips();
      expect(result.trips, isEmpty);
      expect(result.unplaced, 1);
    });

    test('getMapTripDiveIds returns the counted dives, newest first, side '
        'trips included', () async {
      final parent = await seed.trip();
      final side = await seed.trip(parentTripId: parent);
      final other = await seed.trip();
      final site = await seed.site();
      final first = await seed.dive(siteId: site, tripId: parent, at: day(10));
      final second = await seed.dive(
        siteId: site,
        tripId: side,
        at: day(10, 14),
      );
      await seed.dive(siteId: site, tripId: parent, at: day(11));
      await seed.dive(siteId: site, tripId: other, at: day(10));
      await seed.dive(siteId: site, tripId: parent, at: day(10), planned: true);

      expect(
        await repository.getMapTripDiveIds(tripId: parent, filter: on10th()),
        [second, first],
      );
    });
  });
}
