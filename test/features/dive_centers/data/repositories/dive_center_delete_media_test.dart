import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/features/dive_centers/data/repositories/dive_center_repository.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media_store/data/media_deletion_coordinator.dart';
import 'package:submersion/features/media_store/data/media_transfer_queue_repository.dart';

import '../../../../helpers/test_database.dart';

/// Deleting a dive center takes its own photos with it (issue #1744): a
/// photo only the center linked is deleted and tombstoned (the original
/// stays where the diver keeps it), and one a dive still shows survives
/// with the center link cleared and published.
void main() {
  late AppDatabase db;
  late LocalCacheDatabase cacheDb;
  late DiveCenterRepository repository;
  const t = 1000;

  setUp(() async {
    db = await setUpTestDatabase();
    cacheDb = LocalCacheDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    final queue = MediaTransferQueueRepository(database: cacheDb);
    repository = DiveCenterRepository(
      mediaDeletionCoordinator: MediaDeletionCoordinator(
        mediaRepository: MediaRepository(),
        queue: () => queue,
      ),
    );
    await db
        .into(db.diveCenters)
        .insert(
          DiveCentersCompanion.insert(
            id: 'c1',
            name: 'Reef Divers',
            createdAt: t,
            updatedAt: t,
          ),
        );
    await db
        .into(db.dives)
        .insert(
          DivesCompanion.insert(
            id: 'd1',
            diveDateTime: t,
            createdAt: t,
            updatedAt: t,
          ),
        );
  });

  tearDown(() async {
    await cacheDb.close();
    await tearDownTestDatabase();
  });

  Future<String> photo({String? dive}) async =>
      (await MediaRepository().createMedia(
        MediaItem(
          id: '',
          mediaType: MediaType.photo,
          sourceType: MediaSourceType.localFile,
          localPath: p.join('photos', 'shop.jpg'),
          originalFilename: 'shop.jpg',
          diveId: dive,
          diveCenterId: 'c1',
          takenAt: DateTime(2026, 1, 1),
          createdAt: DateTime(2026, 1, 1),
          updatedAt: DateTime(2026, 1, 1),
        ),
      )).id;

  Future<MediaData?> row(String id) =>
      (db.select(db.media)..where((m) => m.id.equals(id))).getSingleOrNull();

  Future<int> tombstones(String id) async =>
      (await db
              .customSelect(
                'SELECT COUNT(*) AS n FROM deletion_log '
                "WHERE entity_type = 'media' AND record_id = ?",
                variables: [Variable<String>(id)],
              )
              .getSingle())
          .read<int>('n');

  test(
    'deleting a center deletes and tombstones its center-only photos',
    () async {
      final id = await photo();

      await repository.deleteDiveCenter('c1');

      expect(await row(id), isNull);
      expect(await tombstones(id), 1);
    },
  );

  test('deleting a center keeps a photo a dive still links, with '
      'dive_center_id cleared and stamped', () async {
    final id = await photo(dive: 'd1');
    await SyncRepository().clearPendingRecords();

    await repository.deleteDiveCenter('c1');

    final kept = await row(id);
    expect(kept, isNotNull);
    expect(kept!.diveCenterId, isNull);
    expect(kept.diveId, 'd1');
    expect(await tombstones(id), 0);
    final pending = await SyncRepository().getPendingRecords();
    expect(
      pending.any((r) => r.entityType == 'media' && r.recordId == id),
      isTrue,
    );
  });

  test('deleting a center keeps a photo the diver kept in the library, with '
      'dive_center_id cleared and stamped', () async {
    final id = await photo();
    await (db.update(db.media)..where((m) => m.id.equals(id))).write(
      const MediaCompanion(retainInLibrary: Value(true)),
    );
    await SyncRepository().clearPendingRecords();

    await repository.deleteDiveCenter('c1');

    final kept = await row(id);
    expect(kept, isNotNull);
    expect(kept!.diveCenterId, isNull);
    expect(kept.retainInLibrary, isTrue);
    expect(await tombstones(id), 0);
    final pending = await SyncRepository().getPendingRecords();
    expect(
      pending.any((r) => r.entityType == 'media' && r.recordId == id),
      isTrue,
    );
  });

  test('a center delete that fails leaves its photos as they were', () async {
    final only = await photo();
    final shared = await photo(dive: 'd1');
    // A child table the delete reads is gone, so its transaction fails.
    await db.customStatement('DROP TABLE dive_center_prices');

    await expectLater(repository.deleteDiveCenter('c1'), throwsA(anything));

    expect((await row(only))?.diveCenterId, 'c1');
    expect((await row(shared))?.diveCenterId, 'c1');
    expect(await tombstones(only), 0);
  });

  test('getLinkedPhotoCount counts the photos linked to the centers', () async {
    await photo();
    await photo(dive: 'd1');
    expect(await repository.getLinkedPhotoCount(['c1']), 2);
    expect(await repository.getLinkedPhotoCount(['other']), 0);
  });

  test(
    'a delete that can still be reverted holds the remote deletes',
    () async {
      final id = await photo();
      final holds = <bool>[];
      final held = DiveCenterRepository(
        mediaDeletionCoordinator: _RecordingCoordinator(
          holds,
          MediaTransferQueueRepository(database: cacheDb),
        ),
      );

      await held.deleteDiveCenter('c1', holdRemoteMedia: true);

      expect(await row(id), isNull);
      expect(holds, [true]);
    },
  );
}

class _RecordingCoordinator extends MediaDeletionCoordinator {
  _RecordingCoordinator(this.holds, MediaTransferQueueRepository queue)
    : super(mediaRepository: MediaRepository(), queue: () => queue);

  final List<bool> holds;

  @override
  Future<void> deleteMediaItems(
    List<MediaItem> items, {
    bool Function(MediaData row)? keepIf,
    bool holdRemoteDelete = false,
  }) {
    holds.add(holdRemoteDelete);
    return super.deleteMediaItems(
      items,
      keepIf: keepIf,
      holdRemoteDelete: holdRemoteDelete,
    );
  }
}
