import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart'
    hide Dive, DiveSite, Trip;
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_repository_impl.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/trips/data/repositories/trip_repository.dart';
import 'package:submersion/features/trips/domain/entities/trip.dart';

import '../../../helpers/test_database.dart';

/// The cover photo column (issue #2023) reaches the entities, and only the
/// cover writer changes it: a general save leaves it as it is.
void main() {
  late AppDatabase db;

  setUp(() async => db = await setUpTestDatabase());
  tearDown(tearDownTestDatabase);

  Future<void> setRawCover(String table, String id, String? mediaId) =>
      db.customUpdate(
        'UPDATE $table SET cover_media_id = ? WHERE id = ?',
        variables: [Variable(mediaId), Variable(id)],
      );

  Future<Object?> rawCover(String table, String id) async =>
      (await db
              .customSelect(
                'SELECT cover_media_id FROM $table WHERE id = ?',
                variables: [Variable(id)],
              )
              .getSingle())
          .data['cover_media_id'];

  group('copyWith', () {
    test('DiveSite keeps, replaces and clears coverMediaId', () {
      const site = DiveSite(id: 's', name: 'Salt Pier', coverMediaId: 'm1');
      expect(site.copyWith(name: 'x').coverMediaId, 'm1');
      expect(site.copyWith(coverMediaId: 'm2').coverMediaId, 'm2');
      expect(site.copyWith(clearCoverMediaId: true).coverMediaId, isNull);
      expect(site, isNot(site.copyWith(coverMediaId: 'm2')));
    });

    test('Dive keeps, replaces and clears coverMediaId', () {
      final dive = Dive(
        id: 'd',
        dateTime: DateTime.utc(2026, 5, 3),
        coverMediaId: 'm1',
      );
      expect(dive.copyWith(notes: 'x').coverMediaId, 'm1');
      expect(dive.copyWith(coverMediaId: 'm2').coverMediaId, 'm2');
      expect(dive.copyWith(clearCoverMediaId: true).coverMediaId, isNull);
      expect(dive, isNot(dive.copyWith(coverMediaId: 'm2')));
    });

    test('Trip keeps, replaces and clears coverMediaId', () {
      final at = DateTime.utc(2027, 3, 6);
      final trip = Trip(
        id: 't',
        name: 'Bonaire 2027',
        startDate: at,
        endDate: at,
        createdAt: at,
        updatedAt: at,
        coverMediaId: 'm1',
      );
      expect(trip.copyWith(name: 'x').coverMediaId, 'm1');
      expect(trip.copyWith(coverMediaId: 'm2').coverMediaId, 'm2');
      expect(trip.copyWith(coverMediaId: null).coverMediaId, isNull);
      expect(trip, isNot(trip.copyWith(coverMediaId: 'm2')));
    });
  });

  test('a site reads cover_media_id and updateSite leaves it', () async {
    final sites = SiteRepository();
    final site = await sites.createSite(
      const DiveSite(id: '', name: 'Salt Pier'),
    );
    await setRawCover('dive_sites', site.id, 'm1');
    final read = await sites.getSiteById(site.id);
    expect(read!.coverMediaId, 'm1');

    await sites.updateSite(read.copyWith(name: 'Salt Pier North'));
    expect(await rawCover('dive_sites', site.id), 'm1');
    // Nor does a save that carries a different cover in the entity.
    await sites.updateSite(read.copyWith(coverMediaId: 'm9'));
    expect(await rawCover('dive_sites', site.id), 'm1');
  });

  test('a dive reads cover_media_id and updateDive leaves it', () async {
    final dives = DiveRepository();
    final dive = await dives.createDive(
      Dive(id: '', dateTime: DateTime.utc(2026, 5, 3, 9)),
    );
    expect(await rawCover('dives', dive.id), isNull);
    await setRawCover('dives', dive.id, 'm1');
    final read = await dives.getDiveById(dive.id);
    expect(read!.coverMediaId, 'm1');

    await dives.updateDive(read.copyWith(notes: 'Seahorse at the pier'));
    expect(await rawCover('dives', dive.id), 'm1');
    await dives.updateDive(read.copyWith(coverMediaId: 'm9'));
    expect(await rawCover('dives', dive.id), 'm1');
  });

  test('createDive never writes a cover the entity carries', () async {
    final dive = await DiveRepository().createDive(
      Dive(id: '', dateTime: DateTime.utc(2026, 5, 3, 9), coverMediaId: 'm1'),
    );
    expect(await rawCover('dives', dive.id), isNull);
  });

  test('a trip reads cover_media_id and updateTrip leaves it', () async {
    final trips = TripRepository();
    final at = DateTime.utc(2027, 3, 6);
    final trip = await trips.createTrip(
      Trip(
        id: '',
        name: 'Bonaire 2027',
        startDate: at,
        endDate: at.add(const Duration(days: 6)),
        createdAt: at,
        updatedAt: at,
      ),
    );
    await setRawCover('trips', trip.id, 'm1');
    final read = await trips.getTripById(trip.id);
    expect(read!.coverMediaId, 'm1');

    await trips.updateTrip(read.copyWith(name: 'Bonaire spring'));
    expect(await rawCover('trips', trip.id), 'm1');
    await trips.updateTrip(read.copyWith(coverMediaId: 'm9'));
    expect(await rawCover('trips', trip.id), 'm1');
  });

  test('trips read through custom queries carry their cover', () async {
    final trips = TripRepository();
    final at = DateTime.utc(2027, 3, 6);
    final trip = await trips.createTrip(
      Trip(
        id: '',
        name: 'Bonaire 2027',
        startDate: at,
        endDate: at.add(const Duration(days: 6)),
        createdAt: at,
        updatedAt: at,
      ),
    );
    await setRawCover('trips', trip.id, 'm1');

    expect((await trips.searchTrips('Bonaire')).single.coverMediaId, 'm1');
    expect((await trips.getAllTripsWithStats()).single.trip.coverMediaId, 'm1');
  });
}
