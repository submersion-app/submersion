import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/data/visibility/shared_item_policy.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/divers/data/repositories/profile_hides_repository.dart';
import 'package:submersion/features/trips/data/repositories/trip_map_point_queries.dart';
import 'package:submersion/features/trips/domain/entities/trip_map_point.dart';

import '../../../../helpers/shared_items_fixture.dart';
import '../../../../helpers/test_database.dart';

/// Every trip's map points come from one read (issue #5886): the sites of
/// the dives its Dives tab lists, its wished sites and its itinerary days
/// that carry a position, a larger trip counting its side trips'.
void main() {
  late AppDatabase db;
  late TripMapPointQueries queries;

  Future<void> trip(
    String id, {
    String? parent,
    String? owner,
    bool dated = true,
  }) => db.customStatement(
    'INSERT INTO trips (id, diver_id, name, start_date, end_date, '
    'parent_trip_id, created_at, updated_at) '
    'VALUES (?, ?, ?, ?, ?, ?, 0, 0)',
    [id, owner, id, dated ? 0 : null, dated ? 0 : null, parent],
  );

  Future<void> site(String id, {double? lat = 12.0, double? lon = -68.0}) =>
      db.customStatement(
        'INSERT INTO dive_sites (id, name, latitude, longitude, created_at, '
        'updated_at) VALUES (?, ?, ?, ?, 0, 0)',
        [id, 'Site $id', lat, lon],
      );

  Future<void> dive(
    String id,
    String tripId,
    String siteId, {
    String? diver,
    bool planned = false,
    bool draft = false,
  }) => db.customStatement(
    'INSERT INTO dives (id, diver_id, dive_date_time, trip_id, site_id, '
    'is_planned, is_draft, created_at, updated_at) '
    'VALUES (?, ?, 0, ?, ?, ?, ?, 0, 0)',
    [id, diver, tripId, siteId, planned ? 1 : 0, draft ? 1 : 0],
  );

  Future<void> wish(String id, String tripId, String siteId) =>
      db.customStatement(
        'INSERT INTO trip_site_wishes (id, trip_id, site_id, created_at, '
        'updated_at) VALUES (?, ?, ?, 0, 0)',
        [id, tripId, siteId],
      );

  Future<void> stop(
    String id,
    String tripId, {
    required DateTime date,
    String? port = 'Sorong',
    double? lat = -0.88,
    double? lon = 131.26,
  }) => db.customStatement(
    'INSERT INTO trip_itinerary_days (id, trip_id, day_number, date, '
    'port_name, latitude, longitude, created_at, updated_at) '
    'VALUES (?, ?, 1, ?, ?, ?, ?, 0, 0)',
    [id, tripId, date.millisecondsSinceEpoch, port, lat, lon],
  );

  List<(TripMapPointKind, String)> shape(List<TripMapPoint>? points) => [
    for (final p in points ?? const <TripMapPoint>[]) (p.kind, p.label),
  ];

  setUp(() async {
    db = await setUpTestDatabase();
    queries = TripMapPointQueries();
    await site('a');
    await site('b', lat: 13.0, lon: -69.0);
  });
  tearDown(tearDownTestDatabase);

  test("a trip gets its dives' sites, planned dives included", () async {
    await trip('T');
    await dive('d1', 'T', 'a');
    await dive('d2', 'T', 'b', planned: true);

    final points = (await queries.getTripMapPoints())['T']!;
    expect(
      shape(points),
      unorderedEquals([
        (TripMapPointKind.diveSite, 'Site a'),
        (TripMapPointKind.diveSite, 'Site b'),
      ]),
    );
    final a = points.firstWhere((p) => p.siteId == 'a');
    expect(a.latitude, 12.0);
    expect(a.longitude, -68.0);
    expect(a.tripId, 'T');
  });

  test('a wished site is a point', () async {
    await trip('T');
    await wish('w1', 'T', 'a');

    expect(shape((await queries.getTripMapPoints())['T']), [
      (TripMapPointKind.wishedSite, 'Site a'),
    ]);
  });

  test(
    'an itinerary day with a position is a stop carrying its date',
    () async {
      await trip('T');
      final date = DateTime(2027, 3, 3);
      await stop('s1', 'T', date: date);

      final points = (await queries.getTripMapPoints())['T']!;
      expect(shape(points), [(TripMapPointKind.itineraryStop, 'Sorong')]);
      expect(points.single.date, date);
      expect(points.single.siteId, isNull);
    },
  );

  test('an itinerary day without a position is not a point', () async {
    await trip('T');
    await stop('s1', 'T', date: DateTime(2027, 3, 3), lat: null, lon: null);

    expect((await queries.getTripMapPoints())['T'], isNull);
  });

  test(
    "a larger trip counts its side trip's dives, wishes and stops",
    () async {
      await trip('P');
      await trip('C', parent: 'P');
      await dive('d1', 'C', 'a');
      await wish('w1', 'C', 'b');
      await stop('s1', 'C', date: DateTime(2027, 3, 3));

      final all = await queries.getTripMapPoints();
      expect(
        shape(all['P']),
        unorderedEquals([
          (TripMapPointKind.diveSite, 'Site a'),
          (TripMapPointKind.wishedSite, 'Site b'),
          (TripMapPointKind.itineraryStop, 'Sorong'),
        ]),
      );
      expect(all['P']!.every((p) => p.tripId == 'P'), isTrue);
    },
  );

  test('a side trip counts only its own', () async {
    await trip('P');
    await trip('C', parent: 'P');
    await dive('d1', 'P', 'a');
    await wish('w1', 'C', 'b');

    expect(shape((await queries.getTripMapPoints())['C']), [
      (TripMapPointKind.wishedSite, 'Site b'),
    ]);
  });

  test('a draft dive is not a point', () async {
    await trip('T');
    await dive('d1', 'T', 'a', draft: true);

    expect((await queries.getTripMapPoints())['T'], isNull);
  });

  test("another diver's dive is not a point", () async {
    await seedDivers(db, ['d1', 'd2']);
    await trip('T', owner: 'd1');
    await dive('x', 'T', 'a', diver: 'd2');
    await dive('y', 'T', 'b', diver: 'd1');

    expect(shape((await queries.getTripMapPoints(diverId: 'd1'))['T']), [
      (TripMapPointKind.diveSite, 'Site b'),
    ]);
  });

  test('a site without a position is not a point', () async {
    await site('nowhere', lat: null, lon: null);
    await trip('T');
    await dive('d1', 'T', 'nowhere');
    await wish('w1', 'T', 'nowhere');

    expect((await queries.getTripMapPoints())['T'], isNull);
  });

  test("an undated trip's itinerary stops are not points", () async {
    await trip('T', dated: false);
    await stop('s1', 'T', date: DateTime(2027, 3, 3));
    await wish('w1', 'T', 'a');

    expect(shape((await queries.getTripMapPoints())['T']), [
      (TripMapPointKind.wishedSite, 'Site a'),
    ]);
  });

  test('a trip hidden from the profile has no entry', () async {
    await seedDivers(db, ['b', 'c']);
    await seedTrip(db, 'shared', owner: 'c', shared: true, name: 'Cozumel');
    await wish('w1', 'shared', 'a');
    await ProfileHidesRepository().hide(SharedItemKind.trip, 'shared', 'b');

    expect((await queries.getTripMapPoints(diverId: 'b'))['shared'], isNull);
    expect((await queries.getTripMapPoints(diverId: 'c'))['shared'], isNotNull);
  });

  // A side trip hidden from the profile adds its wishes and stops to nothing;
  // the profile's own dives there still count, as the larger trip's Dives
  // tab lists them.
  test("a hidden side trip adds only the profile's own dives to its larger "
      'trip', () async {
    // A profile hides another diver's shared trip, never its own.
    await seedDivers(db, ['b', 'c']);
    await trip('P', owner: 'b');
    await seedTrip(db, 'C', owner: 'c', shared: true, name: 'Side');
    await db.customStatement(
      "UPDATE trips SET parent_trip_id = 'P' WHERE id = 'C'",
    );
    await wish('w1', 'C', 'a');
    await stop('s1', 'C', date: DateTime(2027, 3, 3));
    await dive('own', 'C', 'b', diver: 'b');
    await ProfileHidesRepository().hide(SharedItemKind.trip, 'C', 'b');

    expect(shape((await queries.getTripMapPoints(diverId: 'b'))['P']), [
      (TripMapPointKind.diveSite, 'Site b'),
    ]);
  });

  test('a trip with no points has no entry', () async {
    await trip('T');
    expect((await queries.getTripMapPoints())['T'], isNull);
  });

  test('a failing read is reported to the caller, not swallowed', () async {
    await db.customStatement('DROP TABLE trip_site_wishes');
    await expectLater(queries.getTripMapPoints(), throwsA(anything));
  });

  // Review round 1 (#5894): a bad import can leave a position outside the
  // map's range; such a place is not drawn.
  test('a position outside the map is not a point', () async {
    await site('swapped', lat: 123.4, lon: 12.0);
    await site('wrapped', lat: 10.0, lon: 200.0);
    await trip('T');
    await dive('d1', 'T', 'swapped');
    await wish('w1', 'T', 'wrapped');
    await stop('s1', 'T', date: DateTime(2027, 3, 3), lat: -91.0, lon: 10.0);
    await dive('d2', 'T', 'a');

    expect(shape((await queries.getTripMapPoints())['T']), [
      (TripMapPointKind.diveSite, 'Site a'),
    ]);
  });
}
