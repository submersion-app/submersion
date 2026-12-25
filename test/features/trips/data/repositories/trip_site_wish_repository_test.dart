import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/trip_site_wish_identity.dart';
import 'package:submersion/features/trips/data/repositories/trip_site_wish_repository.dart';
import 'package:submersion/features/trips/domain/entities/trip_site_wish.dart';

import '../../../../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late TripSiteWishRepository repository;
  final t0 = DateTime(2026, 12, 1);

  TripSiteWish wish(String id, String siteId, {DateTime? checkedOffAt}) =>
      TripSiteWish(
        id: id,
        tripId: 'trip-1',
        siteId: siteId,
        checkedOffAt: checkedOffAt,
        createdAt: t0,
        updatedAt: t0,
      );

  Future<List<String>> pendingIds() async {
    final rows = await db
        .customSelect(
          'SELECT record_id FROM sync_records '
          'WHERE entity_type = ? AND sync_status = ?',
          variables: const [
            Variable<String>(tripSiteWishEntity),
            Variable<String>('pending'),
          ],
        )
        .get();
    return [for (final r in rows) r.read<String>('record_id')]..sort();
  }

  Future<List<String>> tombstones() async {
    final rows = await db
        .customSelect(
          'SELECT record_id FROM deletion_log WHERE entity_type = ?',
          variables: const [Variable<String>(tripSiteWishEntity)],
        )
        .get();
    return [for (final r in rows) r.read<String>('record_id')]..sort();
  }

  setUp(() async {
    db = await setUpTestDatabase();
    repository = TripSiteWishRepository();
    await db
        .into(db.trips)
        .insert(
          TripsCompanion.insert(
            id: 'trip-1',
            name: 'Raja Ampat',
            startDate: const Value(0),
            endDate: const Value(0),
            createdAt: 1,
            updatedAt: 1,
          ),
        );
    for (final id in ['reef', 'wall', 'wreck']) {
      await db
          .into(db.diveSites)
          .insert(
            DiveSitesCompanion.insert(
              id: id,
              name: id,
              createdAt: 0,
              updatedAt: 0,
            ),
          );
    }
  });

  tearDown(tearDownTestDatabase);

  test('adds new wishes, keeping their ids, in the order added', () async {
    final wrote = await repository.applyChanges('trip-1', const [], [
      wish('a', 'reef'),
      wish('b', 'wall'),
    ]);
    expect(wrote, isTrue);
    final stored = await repository.getByTripId('trip-1');
    expect(stored.map((w) => w.id), ['a', 'b']);
    expect(stored.map((w) => w.siteId), ['reef', 'wall']);
    expect(await pendingIds(), ['a', 'b']);
  });

  test('ticks a wish off and takes the tick back', () async {
    await repository.applyChanges('trip-1', const [], [wish('a', 'reef')]);
    final loaded = await repository.getByTripId('trip-1');
    final ticked = DateTime(2026, 12, 4, 10);
    await repository.applyChanges('trip-1', loaded, [
      loaded.single.copyWith(checkedOffAt: () => ticked),
    ]);
    final stored = (await repository.getByTripId('trip-1')).single;
    expect(stored.checkedOffAt, ticked);

    await repository.applyChanges(
      'trip-1',
      [stored],
      [stored.copyWith(checkedOffAt: () => null)],
    );
    expect(
      (await repository.getByTripId('trip-1')).single.isCheckedOff,
      isFalse,
    );
  });

  test('removes a wish and tombstones it and its shared id', () async {
    await repository.applyChanges('trip-1', const [], [
      wish('a', 'reef'),
      wish('b', 'wall'),
    ]);
    final loaded = await repository.getByTripId('trip-1');
    await repository.applyChanges('trip-1', loaded, [loaded.last]);
    expect((await repository.getByTripId('trip-1')).map((w) => w.id), ['b']);
    expect(
      await tombstones(),
      unorderedEquals(['a', tripSiteWishId('trip-1', 'reef')]),
    );
  });

  test(
    'a site wished for again leaves no tombstone on its shared id',
    () async {
      final shared = tripSiteWishId('trip-1', 'reef');
      await repository.applyChanges('trip-1', const [], [wish(shared, 'reef')]);
      final loaded = await repository.getByTripId('trip-1');
      await repository.applyChanges('trip-1', loaded, const []);
      expect(await tombstones(), [shared]);

      await repository.applyChanges('trip-1', const [], [wish(shared, 'reef')]);
      expect(await tombstones(), isEmpty);
      expect(await pendingIds(), contains(shared));
    },
  );

  group('a wish a sync settled on another id while the page was open', () {
    late List<TripSiteWish> loaded;

    setUp(() async {
      await repository.applyChanges('trip-1', const [], [wish('b', 'reef')]);
      loaded = await repository.getByTripId('trip-1');
      // The other device's copy, wished for a while earlier.
      await db.customStatement(
        "UPDATE trip_site_wishes SET id = 'a', created_at = 1",
      );
    });

    test('still takes the tick', () async {
      final ticked = DateTime(2026, 12, 4, 10);
      await repository.applyChanges('trip-1', loaded, [
        loaded.single.copyWith(checkedOffAt: () => ticked),
      ]);
      final stored = (await repository.getByTripId('trip-1')).single;
      expect((stored.id, stored.checkedOffAt), ('a', ticked));
      expect(stored.createdAt.millisecondsSinceEpoch, 1);
      expect(await pendingIds(), contains('a'));
    });

    test('is still removed', () async {
      await repository.applyChanges('trip-1', loaded, const []);
      expect(await repository.getByTripId('trip-1'), isEmpty);
      expect(
        await tombstones(),
        unorderedEquals(['a', 'b', tripSiteWishId('trip-1', 'reef')]),
      );
    });
  });

  group('a site taken off and wished for again in one sitting', () {
    final shared = tripSiteWishId('trip-1', 'reef');
    final ticked = DateTime(2026, 12, 4, 10);
    final again = wish(
      shared,
      'reef',
    ).copyWith(createdAt: t0.add(const Duration(days: 1)));

    test('replaces the wish a sync settled on the shared id', () async {
      await repository.applyChanges('trip-1', const [], [
        wish('w', 'reef', checkedOffAt: ticked),
      ]);
      final loaded = await repository.getByTripId('trip-1');
      await db.customStatement('UPDATE trip_site_wishes SET id = ?', [shared]);
      await db.customStatement('DELETE FROM sync_records');

      await repository.applyChanges('trip-1', loaded, [again]);
      final stored = (await repository.getByTripId('trip-1')).single;
      expect((stored.id, stored.checkedOffAt), (shared, null));
      expect(stored.createdAt, again.createdAt);
      // Published after the removal of the old id, so it outlives it.
      expect(await pendingIds(), [shared]);
      expect(await tombstones(), ['w']);
    });

    test('goes to the end of the list', () async {
      await repository.applyChanges('trip-1', const [], [
        wish(shared, 'reef', checkedOffAt: ticked),
        wish('b', 'wall').copyWith(createdAt: t0.add(const Duration(hours: 1))),
      ]);
      final loaded = await repository.getByTripId('trip-1');
      expect(loaded.map((w) => w.siteId), ['reef', 'wall']);

      await repository.applyChanges('trip-1', loaded, [loaded.last, again]);
      final stored = await repository.getByTripId('trip-1');
      expect(stored.map((w) => w.siteId), ['wall', 'reef']);
      expect(stored.last.createdAt, again.createdAt);
      expect(stored.last.isCheckedOff, isFalse);
      expect(await tombstones(), isEmpty);
    });

    test('is kept when a sync removed the old wish meanwhile', () async {
      await repository.applyChanges('trip-1', const [], [wish(shared, 'reef')]);
      final loaded = await repository.getByTripId('trip-1');
      await db.customStatement('DELETE FROM trip_site_wishes');

      expect(await repository.applyChanges('trip-1', loaded, [again]), isTrue);
      expect((await repository.getByTripId('trip-1')).single.id, shared);
      expect(await pendingIds(), [shared]);
      expect(await tombstones(), isEmpty);
    });
  });

  test('an unchanged list writes nothing', () async {
    await repository.applyChanges('trip-1', const [], [wish('a', 'reef')]);
    final loaded = await repository.getByTripId('trip-1');
    expect(await repository.applyChanges('trip-1', loaded, loaded), isFalse);
  });

  test(
    'a site another device wished for meanwhile is not added twice',
    () async {
      await repository.applyChanges('trip-1', const [], [
        wish('theirs', 'reef'),
      ]);
      final later = t0.add(const Duration(hours: 1));
      await repository.applyChanges('trip-1', const [], [
        wish('mine', 'reef').copyWith(createdAt: later),
        wish('other', 'wall').copyWith(createdAt: later),
      ]);
      final stored = await repository.getByTripId('trip-1');
      expect(stored.map((w) => w.id), ['theirs', 'other']);
    },
  );

  test('a site removed and wished for again in one save is kept', () async {
    await repository.applyChanges('trip-1', const [], [wish('a', 'reef')]);
    final loaded = await repository.getByTripId('trip-1');
    final wrote = await repository.applyChanges('trip-1', loaded, [
      wish('b', 'reef'),
    ]);
    expect(wrote, isTrue);
    expect((await repository.getByTripId('trip-1')).map((w) => w.id), ['b']);
    expect(await pendingIds(), contains('b'));
    expect(await tombstones(), ['a']);
  });

  test('a wish whose site is claimed during the save is not staged', () async {
    await repository.applyChanges('trip-1', const [], [wish('a', 'wall')]);
    final loaded = await repository.getByTripId('trip-1');
    // Another write claims the pair after the read, while the save removes
    // the wall.
    await db.customStatement(
      'CREATE TEMP TRIGGER claim_reef AFTER DELETE ON trip_site_wishes '
      'BEGIN INSERT INTO trip_site_wishes '
      '(id, trip_id, site_id, created_at, updated_at) '
      "VALUES ('theirs', 'trip-1', 'reef', 0, 0); END",
    );
    addTearDown(() => db.customStatement('DROP TRIGGER claim_reef'));

    await repository.applyChanges('trip-1', loaded, [wish('mine', 'reef')]);
    expect((await repository.getByTripId('trip-1')).map((w) => w.id), [
      'theirs',
    ]);
    expect(await pendingIds(), isNot(contains('mine')));
  });

  test('a wish goes with its trip and with its site', () async {
    await repository.applyChanges('trip-1', const [], [
      wish('a', 'reef'),
      wish('b', 'wall'),
    ]);
    await (db.delete(db.diveSites)..where((s) => s.id.equals('reef'))).go();
    expect((await repository.getByTripId('trip-1')).map((w) => w.id), ['b']);
    await (db.delete(db.trips)..where((t) => t.id.equals('trip-1'))).go();
    expect(await repository.getByTripId('trip-1'), isEmpty);
  });
}
