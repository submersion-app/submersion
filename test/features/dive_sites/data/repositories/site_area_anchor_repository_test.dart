import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart' show TripsCompanion;
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_area_anchor_repository.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_repository_impl.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/domain/models/site_area_anchor.dart';
import 'package:submersion/features/divers/data/repositories/diver_repository.dart';
import 'package:submersion/features/divers/domain/entities/diver.dart';
import 'package:submersion/features/trips/data/repositories/trip_repository.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';

import '../../../../helpers/test_database.dart';

/// Where a dive with no GPS probably was: the sites of its trip (#5191).
/// A dive in no trip has no inferred area; the picker asks the device.
///
/// Dive instants are built with DateTime.utc: dive times are stored as wall
/// clock stamped UTC, and CI runs under a non-UTC time zone. Trip dates are
/// local calendar days, so they are built with the local DateTime.
void main() {
  late SiteRepository sites;
  late DiveRepository dives;
  late SiteAreaAnchorRepository anchors;

  // The dive being named: noon on 10 November.
  final at = DateTime.utc(2026, 11, 10, 12);

  setUp(() async {
    await setUpTestDatabase();
    sites = SiteRepository();
    dives = DiveRepository();
    anchors = SiteAreaAnchorRepository();
  });

  tearDown(tearDownTestDatabase);

  Future<DiveSite> site(
    String id, {
    GeoPoint? location = const GeoPoint(12.08, -68.28),
    String? island,
    String? region,
    String? country,
    String? diverId,
  }) => sites.createSite(
    DiveSite(
      id: id,
      name: id,
      location: location,
      island: island,
      region: region,
      country: country,
      diverId: diverId,
    ),
  );

  Future<void> dive(
    String id, {
    required DateTime when,
    DateTime? entryTime,
    DiveSite? at,
    String? tripId,
    String? diverId,
  }) => dives.createDive(
    Dive(
      id: id,
      diveNumber: 1,
      dateTime: when,
      entryTime: entryTime,
      maxDepth: 18,
      site: at,
      tripId: tripId,
      diverId: diverId,
    ),
  );

  /// A trip from 1 to 14 November unless told otherwise.
  Future<void> trip(
    String id, {
    DateTime? start,
    DateTime? end,
    String? parentTripId,
  }) => TripRepository().createTrip(
    Trip(
      id: id,
      name: id,
      startDate: start ?? DateTime(2026, 11, 1),
      endDate: end ?? DateTime(2026, 11, 14),
      parentTripId: parentTripId,
      createdAt: DateTime(2026, 11, 1),
      updatedAt: DateTime(2026, 11, 1),
    ),
  );

  Future<void> diver(String id) {
    final now = DateTime.now();
    return DiverRepository().createDiver(
      Diver(id: id, name: id, createdAt: now, updatedAt: now),
    );
  }

  group('forDive', () {
    test(
      'the nearest dive of the same trip wins, however far in time',
      () async {
        await trip('elsewhere');
        await trip('bonaire');
        final inTrip = await site('in-trip', island: 'Bonaire');
        final other = await site('other', location: const GeoPoint(50, 4));
        await dive(
          'old',
          when: at.subtract(const Duration(days: 9)),
          at: inTrip,
          tripId: 'bonaire',
        );
        await dive(
          'recent',
          when: at.subtract(const Duration(hours: 1)),
          at: other,
          tripId: 'elsewhere',
        );

        final anchor = await anchors.forDive(at: at, tripId: 'bonaire');

        expect(
          anchor,
          const SiteAreaAnchor(
            point: GeoPoint(12.08, -68.28),
            placeLabel: 'Bonaire',
            siteIds: {'in-trip'},
          ),
        );
      },
    );

    test('within a trip the nearest in time gives the point', () async {
      await trip('bonaire');
      final far = await site('far', location: const GeoPoint(12.2, -68.3));
      final near = await site('near', location: const GeoPoint(12.1, -68.3));
      await dive(
        'd1',
        when: at.subtract(const Duration(days: 2)),
        at: far,
        tripId: 'bonaire',
      );
      await dive(
        'd2',
        when: at.add(const Duration(hours: 3)),
        at: near,
        tripId: 'bonaire',
      );

      final anchor = await anchors.forDive(at: at, tripId: 'bonaire');

      expect(anchor!.point, const GeoPoint(12.1, -68.3));
      expect(anchor.siteIds, {'far', 'near'});
    });

    test("a side trip's sites count for a dive of its parent", () async {
      // A day ashore during a liveaboard is part of the same journey.
      await trip('liveaboard');
      await trip('ashore', parentTripId: 'liveaboard');
      await dive(
        'd1',
        when: at.subtract(const Duration(days: 1)),
        at: await site('ashore-site'),
        tripId: 'ashore',
      );

      final anchor = await anchors.forDive(at: at, tripId: 'liveaboard');

      expect(anchor!.siteIds, {'ashore-site'});
    });

    test("a side trip's dive sees its parent's and siblings' sites", () async {
      await trip('liveaboard');
      await trip('ashore', parentTripId: 'liveaboard');
      await trip('other-day', parentTripId: 'liveaboard');
      await dive(
        'd1',
        when: at.subtract(const Duration(days: 3)),
        at: await site('boat-site'),
        tripId: 'liveaboard',
      );
      await dive(
        'd2',
        when: at.subtract(const Duration(days: 2)),
        at: await site('sibling-site'),
        tripId: 'other-day',
      );

      final anchor = await anchors.forDive(at: at, tripId: 'ashore');

      expect(anchor!.siteIds, {'boat-site', 'sibling-site'});
    });

    test('a trip whose parent is gone counts on its own', () async {
      // A parent deleted on another device reads as no parent (#3658):
      // the trip keeps its own dives and gains no side trips.
      await trip('orphan');
      final db = DatabaseService.instance.database;
      await (db.update(db.trips)..where((t) => t.id.equals('orphan'))).write(
        const TripsCompanion(parentTripId: Value('gone')),
      );
      await dive(
        'd1',
        when: at.subtract(const Duration(hours: 1)),
        at: await site('orphan-site'),
        tripId: 'orphan',
      );

      final anchor = await anchors.forDive(at: at, tripId: 'orphan');

      expect(anchor!.siteIds, {'orphan-site'});
    });

    test('an injected database is read for trips too', () async {
      // Trips, dives and sites must come from one store: a trip looked up in
      // the app's database while the dives come from another finds nothing.
      await trip('bonaire');
      await dive(
        'd1',
        when: at.subtract(const Duration(hours: 1)),
        at: await site('in-trip'),
        tripId: 'bonaire',
      );
      final seeded = DatabaseService.instance.database;
      final other = createTestDatabase();
      DatabaseService.instance.setTestDatabase(other);
      addTearDown(seeded.close);

      final anchor = await SiteAreaAnchorRepository(
        database: seeded,
      ).forDive(at: at, tripId: 'bonaire');

      expect(anchor!.siteIds, {'in-trip'});
    });

    test('a dive in no trip has no area, however near a dive is', () async {
      // Diving a different lake every day: yesterday's lake says nothing
      // about today's (#5191).
      final yesterday = await site('yesterday');
      await dive(
        'd1',
        when: at.subtract(const Duration(hours: 1)),
        at: yesterday,
      );

      expect(await anchors.forDive(at: at), isNull);
    });

    test('a dive with no trip set takes the trip covering its day', () async {
      // A freshly downloaded dive the import did not file yet.
      await trip('bonaire');
      final inTrip = await site('in-trip', island: 'Bonaire');
      await dive(
        'old',
        when: at.subtract(const Duration(days: 6)),
        at: inTrip,
        tripId: 'bonaire',
      );

      final anchor = await anchors.forDive(at: at);

      expect(anchor!.siteIds, {'in-trip'});
      expect(anchor.placeLabel, 'Bonaire');
    });

    test('a dive past the trip covering no day of it has no area', () async {
      await trip('bonaire');
      await dive(
        'old',
        when: at.subtract(const Duration(days: 6)),
        at: await site('in-trip'),
        tripId: 'bonaire',
      );

      expect(await anchors.forDive(at: DateTime.utc(2026, 11, 20, 12)), isNull);
    });

    test('unfiled dives within the trip dates count as the trip', () async {
      await trip('bonaire');
      await dive(
        'unfiled',
        when: at.subtract(const Duration(days: 8)),
        at: await site('unfiled-site'),
      );
      await dive(
        'after-trip',
        when: DateTime.utc(2026, 11, 16, 9),
        at: await site('after-site'),
      );

      final anchor = await anchors.forDive(at: at, tripId: 'bonaire');

      expect(anchor!.siteIds, {'unfiled-site'});
    });

    test('a dive of another trip on the same days does not count', () async {
      await trip('bonaire');
      await trip('curacao');
      await dive(
        'other-trip',
        when: at.subtract(const Duration(hours: 1)),
        at: await site('curacao-site'),
        tripId: 'curacao',
      );

      expect(await anchors.forDive(at: at, tripId: 'bonaire'), isNull);
    });

    test('a trip with no dive at a site yet has no area', () async {
      await trip('bonaire');
      await dive(
        'd1',
        when: at.subtract(const Duration(hours: 1)),
        tripId: 'bonaire',
      );

      expect(await anchors.forDive(at: at, tripId: 'bonaire'), isNull);
    });

    test('a site with no coordinates is a trip site with no point', () async {
      await trip('bonaire');
      await dive(
        'd1',
        when: at.subtract(const Duration(hours: 1)),
        at: await site('unlocated', location: null),
        tripId: 'bonaire',
      );

      final anchor = await anchors.forDive(at: at, tripId: 'bonaire');

      expect(anchor!.siteIds, {'unlocated'});
      expect(anchor.point, isNull);
      expect(anchor.placeLabel, isNull);
    });

    test('the point skips sites with no coordinates', () async {
      await trip('bonaire');
      await dive(
        'd1',
        when: at.subtract(const Duration(hours: 1)),
        at: await site('unlocated', location: null),
        tripId: 'bonaire',
      );
      await dive(
        'd2',
        when: at.subtract(const Duration(hours: 5)),
        at: await site('located', location: const GeoPoint(3, 3)),
        tripId: 'bonaire',
      );

      final anchor = await anchors.forDive(at: at, tripId: 'bonaire');

      expect(anchor!.point, const GeoPoint(3, 3));
      expect(anchor.siteIds, {'unlocated', 'located'});
    });

    test('a planned dive says nothing about where a logged one was', () async {
      await trip('bonaire');
      await dives.createDive(
        Dive(
          id: 'plan',
          diveNumber: 1,
          dateTime: at.add(const Duration(days: 2)),
          maxDepth: 18,
          site: await site('planned-at'),
          tripId: 'bonaire',
          isPlanned: true,
        ),
      );

      expect(await anchors.forDive(at: at, tripId: 'bonaire'), isNull);
    });

    test('the dive being edited is excluded', () async {
      await trip('bonaire');
      await dive(
        'editing',
        when: at,
        at: await site('here'),
        tripId: 'bonaire',
      );

      expect(
        await anchors.forDive(
          at: at,
          tripId: 'bonaire',
          excludeDiveIds: ['editing'],
        ),
        isNull,
      );
      expect(await anchors.forDive(at: at, tripId: 'bonaire'), isNotNull);
    });

    test("another diver's dives are ignored", () async {
      await diver('ana');
      await diver('ben');
      await trip('shared');
      await dive(
        'd1',
        when: at.subtract(const Duration(hours: 1)),
        at: await site('bens', diverId: 'ben'),
        tripId: 'shared',
        diverId: 'ben',
      );

      expect(
        await anchors.forDive(at: at, tripId: 'shared', diverId: 'ana'),
        isNull,
      );
      expect(
        await anchors.forDive(at: at, tripId: 'shared', diverId: 'ben'),
        isNotNull,
      );
    });

    test('the entry time is used when a dive has one', () async {
      await trip('bonaire');
      await dive(
        'd1',
        when: at.subtract(const Duration(days: 1)),
        entryTime: at.subtract(const Duration(minutes: 10)),
        at: await site('by-entry', location: const GeoPoint(4, 4)),
        tripId: 'bonaire',
      );
      await dive(
        'd2',
        when: at.subtract(const Duration(hours: 2)),
        at: await site('by-date', location: const GeoPoint(5, 5)),
        tripId: 'bonaire',
      );

      final anchor = await anchors.forDive(at: at, tripId: 'bonaire');

      expect(anchor!.point, const GeoPoint(4, 4));
    });

    test('the place label is the island, else region, else country', () async {
      await trip('t');
      Future<String?> label() async =>
          (await anchors.forDive(at: at, tripId: 't'))!.placeLabel;

      await dive(
        'd1',
        when: at.subtract(const Duration(hours: 1)),
        at: await site('s1', region: 'Palawan', country: 'Philippines'),
        tripId: 't',
      );
      expect(await label(), 'Palawan');

      await dive(
        'd2',
        when: at.subtract(const Duration(minutes: 30)),
        at: await site('s2', country: 'Egypt'),
        tripId: 't',
      );
      expect(await label(), 'Egypt');

      await dive(
        'd3',
        when: at.subtract(const Duration(minutes: 10)),
        at: await site('s3', island: '  '),
        tripId: 't',
      );
      expect(await label(), isNull);
    });
  });

  group('forDives', () {
    test('uses the earliest selected dive and its trip', () async {
      await trip('bonaire');
      final inTrip = await site('in-trip', island: 'Bonaire');
      await dive(
        'named',
        when: at.subtract(const Duration(days: 6)),
        at: inTrip,
        tripId: 'bonaire',
      );
      await dive('sel-1', when: at, tripId: 'bonaire');
      await dive('sel-2', when: at.add(const Duration(hours: 3)));

      final anchor = await anchors.forDives(['sel-2', 'sel-1']);

      expect(anchor!.placeLabel, 'Bonaire');
    });

    test('excludes every selected dive', () async {
      await trip('bonaire');
      final here = await site('here');
      await dive('sel-1', when: at, at: here, tripId: 'bonaire');
      await dive(
        'sel-2',
        when: at.add(const Duration(hours: 3)),
        at: here,
        tripId: 'bonaire',
      );

      expect(await anchors.forDives(['sel-1', 'sel-2']), isNull);
    });

    test('with no ids returns null', () async {
      expect(await anchors.forDives(const []), isNull);
    });

    test('with ids that no longer exist returns null', () async {
      expect(await anchors.forDives(['gone']), isNull);
    });
  });
}
