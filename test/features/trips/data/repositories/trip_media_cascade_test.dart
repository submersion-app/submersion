import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/owner_link_identity.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/features/dive_sites/data/repositories/site_repository_impl.dart';
import 'package:submersion/features/divers/data/repositories/diver_repository.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/value_objects/media_owners.dart';
import 'package:submersion/features/media_store/data/media_deletion_coordinator.dart';
import 'package:submersion/features/media_store/data/media_transfer_queue_repository.dart';
import 'package:submersion/features/trips/data/repositories/trip_media_cascade.dart';
import 'package:submersion/features/trips/data/repositories/trip_repository.dart';

import '../../../../helpers/test_database.dart';

/// Deleting a trip treats the photos on the trip itself (issue #1746) the
/// way deleting a site treats site photos; a side trip's move to its parent.
void main() {
  late AppDatabase db;
  late LocalCacheDatabase cacheDb;
  late MediaDeletionCoordinator coordinator;
  late TripRepository trips;
  const t = 1000;

  setUp(() async {
    db = await setUpTestDatabase();
    cacheDb = LocalCacheDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    final queue = MediaTransferQueueRepository(database: cacheDb);
    coordinator = MediaDeletionCoordinator(
      mediaRepository: MediaRepository(),
      queue: () => queue,
    );
    trips = TripRepository(mediaDeletionCoordinator: coordinator);
    await db
        .into(db.divers)
        .insert(
          const DiversCompanion(
            id: Value('diver-a'),
            name: Value('A'),
            isDefault: Value(true),
            createdAt: Value(t),
            updatedAt: Value(t),
          ),
        );
  });

  tearDown(() async {
    await cacheDb.close();
    await tearDownTestDatabase();
  });

  Future<void> trip(String id, {String? parent, String diver = 'diver-a'}) => db
      .into(db.trips)
      .insert(
        TripsCompanion.insert(
          id: id,
          diverId: Value(diver),
          name: id,
          startDate: const Value(t),
          endDate: const Value(t + 1),
          parentTripId: Value(parent),
          createdAt: t,
          updatedAt: t,
        ),
      );

  Future<void> site(String id) => db
      .into(db.diveSites)
      .insert(
        DiveSitesCompanion.insert(id: id, name: id, createdAt: t, updatedAt: t),
      );

  Future<String> photo({
    String? tripId,
    String? siteId,
    String? diveId,
    bool retain = false,
  }) async => (await MediaRepository().createMedia(
    MediaItem(
      id: '',
      tripId: tripId,
      siteId: siteId,
      diveId: diveId,
      retainInLibrary: retain,
      filePath: '/photos/x.jpg',
      mediaType: MediaType.photo,
      takenAt: DateTime.utc(2026, 4, 12),
      createdAt: DateTime.utc(2026, 4, 12),
      updatedAt: DateTime.utc(2026, 4, 12),
    ),
  )).id;

  Future<MediaItem?> read(String id) => MediaRepository().getMediaById(id);

  Future<bool> isPending(String id) async =>
      (await SyncRepository().getPendingRecords()).any(
        (r) => r.entityType == 'media' && r.recordId == id,
      );

  Future<bool> isTombstoned(String id) async =>
      (await SyncRepository().getAllDeletions()).any(
        (d) => d.entityType == 'media' && d.recordId == id,
      );

  test('deleting a trip deletes its trip-only photos', () async {
    await trip('t1');
    final id = await photo(tripId: 't1');

    await trips.deleteTrip('t1');

    expect(await read(id), isNull);
    expect(await isTombstoned(id), isTrue);
  });

  test('with no trip foreign key and a failed delete, no photo is left on '
      'the deleted trip', () async {
    // An upgraded database adds trip_id with no foreign key, so nothing
    // clears it when the trip goes; the post-commit delete may not run.
    await db.customStatement('PRAGMA foreign_keys = OFF');
    await trip('t1');
    await site('s1');
    final doomed = await photo(tripId: 't1');
    final kept = await photo(tripId: 't1', siteId: 's1');
    await TripRepository(
      mediaDeletionCoordinator: _FailingCoordinator(),
    ).deleteTrip('t1');

    // The trip-only photo has no link left, so the orphan sweep collects it.
    expect((await read(doomed))?.tripId, isNull);
    expect((await read(kept))!.tripId, isNull);
    expect(await isPending(kept), isTrue);
  });

  // Its trip link goes with the trip, on every device by the trip's own
  // tombstone (issue #5272).
  test('a trip photo with a site survives off the trip', () async {
    await trip('t1');
    await site('s1');
    final id = await photo(tripId: 't1', siteId: 's1');
    await SyncRepository().clearPendingRecords();

    await trips.deleteTrip('t1');

    final row = await read(id);
    expect(row, isNotNull);
    expect(row!.tripId, isNull);
    expect(row.siteId, 's1');
  });

  test('a kept trip photo survives', () async {
    await trip('t1');
    final id = await photo(tripId: 't1', retain: true);

    await trips.deleteTrip('t1');

    expect((await read(id))!.tripId, isNull);
  });

  test('deleting a side trip moves its photos to the parent', () async {
    await trip('p');
    await trip('c', parent: 'p');
    final id = await photo(tripId: 'c');
    await SyncRepository().clearPendingRecords();

    await trips.deleteTrip('c');

    expect((await read(id))!.tripId, 'p');
    // The move travels as the new link record (issue #5272).
    final pending = await SyncRepository().getPendingRecords();
    expect(
      pending.map((r) => r.recordId),
      contains(mediaOwnerLinkId(id, 'trip', 'p')),
    );
  });

  test('deleting a parent trip leaves its side trip its photos', () async {
    await trip('p');
    await trip('c', parent: 'p');
    final id = await photo(tripId: 'c');

    await trips.deleteTrip('p');

    expect((await read(id))!.tripId, 'c');
  });

  test('deleting a site keeps a photo still on a trip', () async {
    await trip('t1');
    await site('s1');
    final id = await photo(tripId: 't1', siteId: 's1');

    await SiteRepository(
      mediaDeletionCoordinator: coordinator,
    ).deleteSite('s1');

    final row = await read(id);
    expect(row, isNotNull);
    expect(row!.tripId, 't1');
  });

  test("deleting a diver takes their trips' photos", () async {
    await db
        .into(db.divers)
        .insert(
          const DiversCompanion(
            id: Value('diver-b'),
            name: Value('B'),
            createdAt: Value(t),
            updatedAt: Value(t),
          ),
        );
    await trip('tb', diver: 'diver-b');
    final id = await photo(tripId: 'tb');

    await DiverRepository(
      mediaDeletionCoordinator: coordinator,
    ).deleteDiver('diver-b');

    expect(await read(id), isNull);
  });

  test("deleting a diver moves the photos on their side trip to another "
      "profile's surviving parent", () async {
    await db
        .into(db.divers)
        .insert(
          const DiversCompanion(
            id: Value('diver-b'),
            name: Value('B'),
            createdAt: Value(t),
            updatedAt: Value(t),
          ),
        );
    await trip('parent');
    await trip('side', parent: 'parent', diver: 'diver-b');
    final id = await photo(tripId: 'side');

    await DiverRepository(
      mediaDeletionCoordinator: coordinator,
    ).deleteDiver('diver-b');

    expect((await read(id))?.tripId, 'parent');
  });

  test('with no trip foreign key and a failed delete, deleting a diver '
      'leaves no photo on its deleted trip', () async {
    // An upgraded database adds trip_id with no foreign key, so the commit
    // clears nothing; the post-commit delete may not run.
    await db.customStatement('PRAGMA foreign_keys = OFF');
    await db
        .into(db.divers)
        .insert(
          const DiversCompanion(
            id: Value('diver-b'),
            name: Value('B'),
            createdAt: Value(t),
            updatedAt: Value(t),
          ),
        );
    await trip('tb', diver: 'diver-b');
    final id = await photo(tripId: 'tb');

    await DiverRepository(
      mediaDeletionCoordinator: _FailingCoordinator(),
    ).deleteDiver('diver-b');

    // The photo has no link left, so the orphan sweep collects it.
    expect((await read(id))?.tripId, isNull);
  });

  test('countTripOnlyMedia counts only rows the delete would remove', () async {
    await trip('t1');
    await trip('c', parent: 't1');
    await site('s1');
    await photo(tripId: 't1');
    await photo(tripId: 't1');
    await photo(tripId: 't1', siteId: 's1');
    await photo(tripId: 't1', retain: true);
    await photo(tripId: 'c');

    expect(await countTripOnlyMedia(db, ['t1']), 2);
    // A side trip's photos move to its parent: none go.
    expect(await countTripOnlyMedia(db, ['c']), 0);
    // Deleted with its parent, the side trip's photos go too.
    expect(await countTripOnlyMedia(db, ['t1', 'c']), 3);
  });
}

/// A coordinator whose delete fails, as a crash after the commit would leave
/// it undone.
class _FailingCoordinator extends MediaDeletionCoordinator {
  _FailingCoordinator()
    : super(
        mediaRepository: MediaRepository(),
        queue: () => throw StateError('no queue'),
      );

  @override
  Future<void> deleteMediaItems(
    List<MediaItem> items, {
    bool Function(MediaData row, MediaOwners owners)? keepIf,
    bool holdRemoteDelete = false,
  }) => throw StateError('the delete did not run');
}
