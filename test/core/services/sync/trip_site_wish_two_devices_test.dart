import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/trip_site_wish_identity.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/hlc.dart';
import 'package:submersion/core/services/sync/sync_clock.dart';
import 'package:submersion/core/services/sync/sync_data_serializer.dart';
import 'package:submersion/core/services/sync/sync_service.dart';
import 'package:submersion/features/trips/data/repositories/trip_site_wish_repository.dart';
import 'package:submersion/features/trips/domain/entities/trip_site_wish.dart';
import 'package:submersion/features/trips/presentation/editing/trip_site_wishes_sitting.dart';

import '../../../helpers/fake_cloud_storage_provider.dart';
import '../../../helpers/test_database.dart';

/// The same site wished for on the same trip on two devices before they
/// meet. Each device here is a database of its own that shares one cloud.
void main() {
  late FakeCloudStorageProvider cloud;
  final repository = TripSiteWishRepository();

  AppDatabase db() => DatabaseService.instance.database;

  /// The database of each device that is not at hand.
  final parked = <String, AppDatabase>{};
  late String atHand;

  /// Leaves the device at hand for [id], a new and empty one at first.
  Future<void> onDevice(String id) async {
    parked[atHand] = db();
    atHand = id;
    final known = parked.remove(id);
    if (known != null) {
      DatabaseService.instance.setTestDatabase(known);
      return;
    }
    await setUpTestDatabase();
    await SyncRepository().getDeviceId();
    await db().customStatement(
      "UPDATE sync_metadata SET device_id = ? WHERE id = 'global'",
      [id],
    );
  }

  setUp(() async {
    // Process-wide: a stamp an earlier file received would outrank these.
    SyncClock.instance.reset();
    cloud = FakeCloudStorageProvider();
    parked.clear();
    atHand = 'none';
    await setUpTestDatabase();
  });

  tearDown(() async {
    SyncClock.instance.reset();
    for (final database in parked.values) {
      await database.close();
    }
    await tearDownTestDatabase();
  });

  Future<void> sync() async {
    final result = await SyncService(
      syncRepository: SyncRepository(),
      serializer: SyncDataSerializer(),
      cloudProvider: cloud,
    ).performSync();
    expect(result.status, SyncResultStatus.success);
    expect(result.conflictsFound, 0);
  }

  /// The trip and the site, which both devices already have.
  Future<void> haveTripAndSite() async {
    await db()
        .into(db().trips)
        .insert(
          TripsCompanion.insert(
            id: 'trip',
            name: 'Raja Ampat',
            startDate: const Value(0),
            endDate: const Value(0),
            createdAt: 1,
            updatedAt: 1,
          ),
        );
    await db()
        .into(db().diveSites)
        .insert(
          DiveSitesCompanion.insert(
            id: 'reef',
            name: 'Cape Kri',
            createdAt: 0,
            updatedAt: 0,
          ),
        );
  }

  Future<List<TripSiteWish>> wishes() => repository.getByTripId('trip');

  /// Wishes for the reef as the app does, or as a version from before the
  /// shared id did when [id] is given.
  Future<void> wishFor({String? id}) async {
    final loaded = await wishes();
    final made = withSiteWished(
      loaded,
      tripId: 'trip',
      siteId: 'reef',
      now: DateTime(2026, 12),
    );
    await repository.applyChanges('trip', loaded, [
      ...loaded,
      made.last.copyWith(id: id),
    ]);
  }

  Future<void> removeAll() async =>
      repository.applyChanges('trip', await wishes(), const []);

  Future<void> tick(DateTime at) async {
    final loaded = await wishes();
    await repository.applyChanges(
      'trip',
      loaded,
      withWishCheckedOff(loaded, loaded.single.id, checked: true, now: at),
    );
  }

  /// Enough beside the wish that each sync publishes a changeset of its own,
  /// so what a device did before and after a sync is read one after the other.
  Future<void> haveManyBuddies() async {
    for (var i = 0; i < 200; i++) {
      await db().customStatement(
        'INSERT INTO buddies (id, name, created_at, updated_at) '
        'VALUES (?, ?, 0, 0)',
        ['buddy-$i', 'Buddy $i'],
      );
    }
  }

  /// Removes the wish as a version from before the shared id did: under the
  /// id of its own row alone.
  Future<void> removeAsOlderVersion() async {
    final removed = (await wishes()).single;
    await db().delete(db().tripSiteWishes).go();
    await SyncRepository().logDeletion(
      entityType: tripSiteWishEntity,
      recordId: removed.id,
    );
  }

  /// Device b wished and published it, then device a did so too, and is the
  /// device at hand. With no ids both wishes have the shared one.
  Future<void> bothWish({String? firstId, String? secondId}) async {
    await onDevice('b');
    await haveTripAndSite();
    await wishFor(id: firstId);
    await sync();
    await onDevice('a');
    await haveTripAndSite();
    await wishFor(id: secondId);
    await sync();
    expect(await wishes(), hasLength(1));
  }

  Future<void> expectNoWishOn(String device) async {
    await onDevice(device);
    await sync();
    expect(await db().select(db().diveSites).get(), hasLength(1));
    expect(await wishes(), isEmpty);
  }

  // Every id a wish can have: random ones in either order, as versions from
  // before the shared id made them, the shared one, and one of each. The new
  // device reads the log of the first to publish, b, before the other's.
  final shared = tripSiteWishId('trip', 'reef');
  for (final (name, firstId, secondId, remover) in [
    ('the higher id first', 'w2', 'w1', 'a'),
    ('the lower id first', 'w1', 'w2', 'a'),
    ('the lower id first, removed there', 'w1', 'w2', 'b'),
    ('the shared id twice', shared, shared, 'a'),
    ('the shared id after a lower one', '0', shared, 'a'),
    ('the shared id after a higher one', 'w', shared, 'a'),
  ]) {
    test(
      'a wish removed after they met stays off a new device ($name)',
      () async {
        await bothWish(firstId: firstId, secondId: secondId);
        await onDevice(remover);
        await sync();
        await removeAll();
        await sync();
        await expectNoWishOn('c');
      },
    );
  }

  test('the removal reaches the device that made the other copy', () async {
    await bothWish(firstId: 'w2', secondId: 'w1');
    await removeAll();
    await sync();
    await expectNoWishOn('b');
    await expectNoWishOn('a');
  });

  test('a removal made on an older version stays off a new device once '
      'an updated one has read it', () async {
    await bothWish(firstId: 'w2', secondId: 'w1');
    await onDevice('b');
    await sync();
    await onDevice('a');
    expect((await wishes()).single.id, 'w1');
    await removeAsOlderVersion();
    await sync();
    await expectNoWishOn('b');
    await expectNoWishOn('c');
  });

  test('an older version removing the copy that lost here takes the wish '
      'along', () async {
    await onDevice('a');
    await haveTripAndSite();
    await haveManyBuddies();
    await wishFor(id: 'w2');
    await sync();
    await onDevice('b');
    await haveTripAndSite();
    await wishFor(id: 'w1');
    await onDevice('a');
    await removeAsOlderVersion();
    await sync();
    await expectNoWishOn('b');
    await expectNoWishOn('c');
  });

  test('an older version removing the copy replaced here at an earlier sync '
      'takes the wish along', () async {
    await onDevice('a');
    await haveTripAndSite();
    await haveManyBuddies();
    await wishFor(id: 'w2');
    await sync();
    await onDevice('b');
    await haveTripAndSite();
    await sync();
    expect((await wishes()).single.id, 'w2');
    await onDevice('x');
    await haveTripAndSite();
    await wishFor(id: 'w1');
    await sync();
    await onDevice('b');
    await sync();
    expect((await wishes()).single.id, 'w1');
    await onDevice('a');
    await removeAsOlderVersion();
    await sync();
    await expectNoWishOn('b');
    await expectNoWishOn('c');
  });

  test('a wish not yet published goes with a later removal', () async {
    await onDevice('b');
    await haveTripAndSite();
    await wishFor(id: 'w2');
    await onDevice('a');
    await haveTripAndSite();
    await wishFor();
    await sync();
    await removeAll();
    await sync();
    await expectNoWishOn('b');
    await expectNoWishOn('a');
    await expectNoWishOn('c');
  });

  for (final (name, id) in [('a stored id', 'w'), ('the shared id', null)]) {
    test('a wish made again elsewhere replaces an unpublished one '
        '($name)', () async {
      await onDevice('a');
      await haveTripAndSite();
      await haveManyBuddies();
      await wishFor(id: id);
      await sync();
      await onDevice('b');
      await haveTripAndSite();
      await sync();
      await tick(DateTime(2026, 12, 4, 10));
      await onDevice('a');
      await removeAll();
      await sync();
      await wishFor(id: id);
      await sync();
      await onDevice('b');
      await sync();
      expect((await wishes()).single.isCheckedOff, isFalse);
    });
  }

  test(
    'a copy its own removal rejects leaves the shared one in place',
    () async {
      await onDevice('c');
      await haveTripAndSite();
      String at(int time) => Hlc(time, 0, 'device').toString();
      for (final (id, time) in [(shared, 5), ('w', 8)]) {
        await SyncRepository().logDeletion(
          entityType: tripSiteWishEntity,
          recordId: id,
          deletedAt: time,
          relayed: true,
          originHlc: at(time),
        );
      }
      // Two devices that have not read either removal, one after the other.
      for (final (device, id, time) in [('x', 'w', 7), ('y', 'w2', 4)]) {
        await onDevice(device);
        await haveTripAndSite();
        await db().customStatement(
          'INSERT INTO trip_site_wishes '
          '(id, trip_id, site_id, created_at, updated_at, hlc) '
          "VALUES (?, 'trip', 'reef', ?, ?, ?)",
          [id, time, time, at(time)],
        );
        final published = await SyncDataSerializer().exportChangeset(
          deviceId: device,
          hlcWatermark: null,
          deletions: const [],
        );
        await onDevice('c');
        await SyncService(
          syncRepository: SyncRepository(),
          serializer: SyncDataSerializer(),
          cloudProvider: cloud,
        ).debugApplyPayload(published);
        expect(await wishes(), isEmpty, reason: id);
      }
    },
  );

  for (final (name, firstId, secondId) in [
    ('stored ids', 'w2', 'w1'),
    ('the shared id', null, null),
  ]) {
    final ticked = DateTime(2026, 12, 4, 10);

    Future<void> expectTickedOn(List<String> devices) async {
      for (final device in devices) {
        await onDevice(device);
        await sync();
        expect((await wishes()).single.checkedOffAt, ticked, reason: device);
      }
    }

    test('a tick made on either device survives ($name)', () async {
      await bothWish(firstId: firstId, secondId: secondId);
      await onDevice('b');
      // Before it has read the other device's copy.
      await tick(ticked);
      await sync();
      await expectTickedOn(['a', 'b', 'c']);
    });

    test('a tick made on the second device survives ($name)', () async {
      await bothWish(firstId: firstId, secondId: secondId);
      await tick(ticked);
      await sync();
      await expectTickedOn(['b', 'a', 'c']);
    });

    test('a tick made after the removal keeps the wish ($name)', () async {
      await bothWish(firstId: firstId, secondId: secondId);
      await removeAll();
      await sync();
      await onDevice('b');
      await tick(ticked);
      await sync();
      await expectTickedOn(['a', 'b', 'c']);
    });

    test('a site wished for again is on every device until it is removed '
        'again ($name)', () async {
      await bothWish(firstId: firstId, secondId: secondId);
      await removeAll();
      await sync();
      // These two read the first removal, the new devices later do not.
      await expectNoWishOn('c');
      await expectNoWishOn('b');
      await onDevice('a');
      await wishFor(id: firstId == null ? null : 'w3');
      await sync();
      // Device b removes it: its log is read before the one that wishes for
      // the site again.
      for (final device in ['d', 'b']) {
        await onDevice(device);
        await sync();
        expect(await wishes(), hasLength(1), reason: device);
      }
      await removeAll();
      await sync();
      for (final device in ['c', 'a', 'd', 'e']) {
        await expectNoWishOn(device);
      }
    });
  }
}
