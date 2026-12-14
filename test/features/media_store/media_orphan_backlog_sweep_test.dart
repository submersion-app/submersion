import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media_store/data/media_deletion_coordinator.dart';
import 'package:submersion/features/media_store/data/media_orphan_backlog_sweep.dart';
import 'package:submersion/features/media_store/data/media_transfer_queue_repository.dart';

import '../../helpers/test_database.dart';

class _ThrowingMediaRepository extends MediaRepository {
  @override
  Future<List<String>> getSweepableOrphanIds({required DateTime olderThan}) {
    throw StateError('db unavailable');
  }
}

/// Answers the sweep's first read with the ids it read before the library
/// changed under it, and every later one as the library now stands.
class _StaleMediaRepository extends MediaRepository {
  _StaleMediaRepository(this._stale);

  List<String>? _stale;

  @override
  Future<List<String>> getSweepableOrphanIds({
    required DateTime olderThan,
  }) async {
    final stale = _stale;
    _stale = null;
    return stale ?? super.getSweepableOrphanIds(olderThan: olderThan);
  }
}

void main() {
  late AppDatabase db;
  late LocalCacheDatabase cacheDb;
  late MediaTransferQueueRepository queue;
  late MediaRepository repo;
  late MediaOrphanBacklogSweep sweep;

  setUp(() async {
    db = await setUpTestDatabase();
    cacheDb = LocalCacheDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    queue = MediaTransferQueueRepository(database: cacheDb);
    repo = MediaRepository();
    sweep = MediaOrphanBacklogSweep(
      mediaRepository: repo,
      coordinator: MediaDeletionCoordinator(
        mediaRepository: repo,
        queue: () => queue,
      ),
    );
  });

  tearDown(() async {
    await cacheDb.close();
    await tearDownTestDatabase();
  });

  MediaItem item(
    String name, {
    String? diveId,
    String? hash,
    DateTime? uploadedAt,
    MediaSourceType sourceType = MediaSourceType.platformGallery,
  }) => MediaItem(
    id: '',
    mediaType: MediaType.photo,
    sourceType: sourceType,
    filePath: '/tmp/$name',
    localPath: '/tmp/$name',
    originalFilename: name,
    diveId: diveId,
    contentHash: hash,
    remoteUploadedAt: uploadedAt,
    takenAt: DateTime(2026, 1, 1),
    createdAt: DateTime(2026, 1, 1),
    updatedAt: DateTime(2026, 1, 1),
  );

  // createMedia stamps createdAt with the real wall clock, so the sweep's
  // 24h age guard is satisfied by running "two days in the future".
  final sweepTime = DateTime.now().add(const Duration(days: 2));

  test('spares a row the diver kept with no place (issue #5122)', () async {
    final kept = await repo.createMedia(
      item('kept.jpg').copyWith(retainInLibrary: true),
    );
    final stray = await repo.createMedia(item('stray.jpg'));

    expect(await sweep.run(now: sweepTime), 1);

    expect(await repo.getMediaById(kept.id), isNotNull);
    expect(await repo.getMediaById(stray.id), isNull);
  });

  test('sweeps every old unlinked row on each run', () async {
    final epoch = DateTime(2026, 1, 1).millisecondsSinceEpoch;
    await db
        .into(db.dives)
        .insert(
          DivesCompanion(
            id: const Value('d1'),
            diveDateTime: Value(epoch),
            createdAt: Value(epoch),
            updatedAt: Value(epoch),
          ),
        );
    final orphan = await repo.createMedia(
      item('orphan.jpg', hash: 'h1', uploadedAt: DateTime(2026, 2)),
    );
    final url = await repo.createMedia(
      item('url.jpg', sourceType: MediaSourceType.networkUrl),
    );
    final linked = await repo.createMedia(item('linked.jpg', diveId: 'd1'));

    expect(await sweep.run(now: sweepTime), 2);
    expect(await repo.getMediaById(orphan.id), isNull);
    expect(await repo.getMediaById(url.id), isNull);
    expect(await repo.getMediaById(linked.id), isNotNull);
    // The uploaded orphan produced a blob-delete intent.
    final entry = (await queue.allForTesting()).single;
    expect(entry.direction, 'delete');
    expect(entry.contentHash, 'h1');

    // A second run is idempotent on a clean library.
    expect(await sweep.run(now: sweepTime), 0);

    // A row that arrives later (a peer that has not upgraded yet can still
    // sync one in) is caught on a later launch once it is old enough.
    final late = await repo.createMedia(item('late-orphan.jpg'));
    expect(await sweep.run(now: sweepTime), 1);
    expect(await repo.getMediaById(late.id), isNull);
  });

  // The sweep reads its ids, then deletes them. A sync in between can give a
  // row an owner (a link, or an old owner column kept for an owner still to
  // come, issue #5719); the delete judges each row again and spares it.
  test('spares a row that gained an owner after the sweep read it', () async {
    final epoch = DateTime(2026, 1, 1).millisecondsSinceEpoch;
    await db
        .into(db.dives)
        .insert(
          DivesCompanion(
            id: const Value('d1'),
            diveDateTime: Value(epoch),
            createdAt: Value(epoch),
            updatedAt: Value(epoch),
          ),
        );
    final linked = await repo.createMedia(item('linked.jpg'));
    final awaiting = await repo.createMedia(item('awaiting.jpg'));
    final loose = await repo.createMedia(item('loose.jpg'));
    final stale = await repo.getSweepableOrphanIds(olderThan: sweepTime);
    expect(stale, containsAll([linked.id, awaiting.id, loose.id]));

    await db.customStatement(
      'INSERT INTO media_owner_links (id, media_id, dive_id, created_at) '
      "VALUES ('l1', ?, 'd1', 1)",
      [linked.id],
    );
    await db.customStatement('PRAGMA foreign_keys = OFF');
    await db.customStatement(
      "UPDATE media SET trip_id = 'later' WHERE id = ?",
      [awaiting.id],
    );
    await db.customStatement('PRAGMA foreign_keys = ON');

    await MediaOrphanBacklogSweep(
      mediaRepository: _StaleMediaRepository(stale),
      coordinator: MediaDeletionCoordinator(
        mediaRepository: repo,
        queue: () => queue,
      ),
    ).run(now: sweepTime);

    expect(await repo.getMediaById(linked.id), isNotNull);
    expect(await repo.getMediaById(awaiting.id), isNotNull);
    expect(await repo.getMediaById(loose.id), isNull);
  });

  test('a row younger than the age guard is left alone', () async {
    await repo.createMedia(item('fresh.jpg'));
    expect(await sweep.run(now: DateTime.now()), 0);
  });

  test('a repository failure propagates', () async {
    final broken = MediaOrphanBacklogSweep(
      mediaRepository: _ThrowingMediaRepository(),
      coordinator: MediaDeletionCoordinator(
        mediaRepository: repo,
        queue: () => queue,
      ),
    );
    await expectLater(broken.run(now: sweepTime), throwsStateError);
  });
}
