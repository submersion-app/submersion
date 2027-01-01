import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/services/library_photo_check.dart';
import 'package:submersion/features/media/data/services/media_source_resolver_registry.dart';
import 'package:submersion/features/media_store/data/full_copy_removal_processor.dart';
import 'package:submersion/features/media_store/data/library_full_copies_repository.dart';
import 'package:submersion/features/media_store/data/media_cache_store.dart';
import 'package:submersion/features/media_store/data/media_delete_processor.dart';
import 'package:submersion/features/media_store/data/media_store_worker.dart';
import 'package:submersion/features/media_store/data/media_transfer_queue_repository.dart';
import 'package:submersion/features/media_store/data/media_upload_pipeline.dart';
import 'package:submersion/features/media_store/data/thumbnail_generator.dart';
import 'package:submersion/features/media_store/domain/library_thumbnail_rule.dart';

import '../../helpers/in_memory_media_object_store.dart';
import '../../helpers/test_database.dart';

class _RecordingPipeline extends MediaUploadPipeline {
  _RecordingPipeline({
    required this.queueRef,
    required super.mediaRepository,
    required super.queue,
    required super.store,
    required super.registry,
    required super.cache,
  });

  final MediaTransferQueueRepository queueRef;
  final processed = <String>[];

  @override
  Future<UploadOutcome> process(MediaTransferQueueEntry entry) async {
    processed.add(entry.mediaId);
    await queueRef.markDone(entry.id);
    return UploadOutcome.uploaded;
  }
}

class _RecordingDeleteProcessor extends MediaDeleteProcessor {
  _RecordingDeleteProcessor({
    required this.queueRef,
    required super.queue,
    required super.store,
    required super.mediaRepository,
  });

  final MediaTransferQueueRepository queueRef;
  final processed = <int>[];

  @override
  Future<void> process(MediaTransferQueueEntry entry) async {
    processed.add(entry.id);
    await queueRef.markDone(entry.id);
  }
}

class _RecordingRemovalProcessor extends FullCopyRemovalProcessor {
  _RecordingRemovalProcessor({
    required this.queueRef,
    required super.queue,
    required super.store,
    required super.storeId,
    required super.mediaRepository,
    required super.copies,
    required super.thumbnails,
    required super.rule,
    required super.presence,
    required super.takesOver,
    required super.agreed,
    required super.maySendThumbnail,
    required super.deleteGuard,
  });

  final MediaTransferQueueRepository queueRef;
  final processed = <String>[];

  @override
  Future<void> process(MediaTransferQueueEntry entry) async {
    processed.add(entry.mediaId);
    await queueRef.markDone(entry.id);
  }
}

void main() {
  late MediaRepository mediaRepository;
  late LocalCacheDatabase cacheDb;
  late Directory root;
  late InMemoryMediaObjectStore store;
  late MediaTransferQueueRepository queue;
  late _RecordingPipeline pipeline;
  late _RecordingDeleteProcessor deleteProcessor;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await setUpTestDatabase();
    mediaRepository = MediaRepository();
    cacheDb = LocalCacheDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    root = await Directory.systemTemp.createTemp('worker_delete');
    store = InMemoryMediaObjectStore();
    queue = MediaTransferQueueRepository(database: cacheDb);
    pipeline = _RecordingPipeline(
      queueRef: queue,
      mediaRepository: mediaRepository,
      queue: queue,
      store: store,
      registry: MediaSourceResolverRegistry({}),
      cache: MediaCacheStore(database: cacheDb, root: root),
    );
    deleteProcessor = _RecordingDeleteProcessor(
      queueRef: queue,
      queue: queue,
      store: store,
      mediaRepository: mediaRepository,
    );
  });

  tearDown(() async {
    await cacheDb.close();
    await root.delete(recursive: true);
    await tearDownTestDatabase();
  });

  /// [worker], retired when the test ends. A drain that leaves a row parked
  /// sets a timer for it, which would otherwise go off in a later test,
  /// against a closed database.
  MediaStoreWorker disposed(MediaStoreWorker worker) {
    addTearDown(worker.dispose);
    return worker;
  }

  test('drain routes delete entries to the delete processor', () async {
    final deleteId = await queue.enqueueDelete(
      mediaId: 'dead',
      contentHash: 'aa',
      originalExt: 'jpg',
      renditionExt: 'jpg',
    );
    await queue.enqueueUpload(mediaId: 'alive');

    final worker = disposed(
      MediaStoreWorker(
        queue: queue,
        pipeline: pipeline,
        deleteProcessor: deleteProcessor,
      ),
    );
    await worker.drain();

    expect(deleteProcessor.processed, [deleteId]);
    expect(pipeline.processed, ['alive']);
  });

  // Issue #5815: the pipeline would answer a removal by uploading the item.
  test('a removal is never handed to the upload pipeline', () async {
    await queue.enqueueRemovals([(mediaId: 'reef', contentHash: 'aa')]);

    await disposed(
      MediaStoreWorker(
        queue: queue,
        pipeline: pipeline,
        deleteProcessor: deleteProcessor,
      ),
    ).drain();
    expect((await queue.allForTesting()).single.state, 'failed');
    expect(pipeline.processed, isEmpty);
    expect(deleteProcessor.processed, isEmpty);

    final removals = _RecordingRemovalProcessor(
      queueRef: queue,
      queue: queue,
      store: store,
      storeId: 's1',
      mediaRepository: mediaRepository,
      copies: LibraryFullCopiesRepository(),
      thumbnails: ThumbnailGenerator(
        registry: MediaSourceResolverRegistry({}),
        cache: MediaCacheStore(database: cacheDb, root: root),
      ),
      rule: () async => LibraryThumbnailRule.off,
      presence: (_, _) async => LibraryPresence.unknown,
      takesOver: () async => true,
      agreed: () async => true,
      maySendThumbnail: () async => true,
      deleteGuard: () async =>
          () => true,
    );
    await queue.enqueueRemovals([(mediaId: 'reef', contentHash: 'aa')]);
    await disposed(
      MediaStoreWorker(
        queue: queue,
        pipeline: pipeline,
        deleteProcessor: deleteProcessor,
        removalProcessor: removals,
      ),
    ).drain();
    expect(removals.processed, ['reef']);
    expect(pipeline.processed, isEmpty);
    expect(deleteProcessor.processed, isEmpty);
  });

  test('a removal waiting for a sync says so and counts no try', () async {
    await queue.enqueueRemovals([(mediaId: 'reef', contentHash: 'aa')]);

    await disposed(
      MediaStoreWorker(
        queue: queue,
        pipeline: pipeline,
        gate: (_) async => WorkerGate.awaitSync,
      ),
    ).drain();

    final row = (await queue.allForTesting()).single;
    expect(row.state, 'pending');
    expect(row.attempts, 0);
    expect(row.nextAttemptAt, isNotNull);
    expect(row.errorMessage, contains('sync'));
  });

  test('every due removal waits for the sync at once', () async {
    await queue.enqueueRemovals([
      for (var i = 0; i < 5; i++) (mediaId: 'reef$i', contentHash: 'aa$i'),
    ]);
    // Parked for a reason of its own, which stays.
    final failed = (await queue.allForTesting()).last;
    await queue.markFailed(failed.id, 'boom');
    await queue.enqueueUpload(mediaId: 'new');
    var preflights = 0;
    final asked = <String>[];

    await disposed(
      MediaStoreWorker(
        queue: queue,
        pipeline: pipeline,
        preflight: () async {
          preflights++;
          return null;
        },
        gate: (entry) async {
          asked.add(entry.mediaId);
          return entry.direction == kRemovalDirection
              ? WorkerGate.awaitSync
              : WorkerGate.proceed;
        },
      ),
    ).drain();

    expect(asked, ['reef0', 'new']);
    expect(preflights, 3);
    expect(pipeline.processed, ['new']);
    for (final row in await queue.allForTesting()) {
      if (row.direction != kRemovalDirection) continue;
      expect(row.nextAttemptAt, isNotNull);
      expect(row.attempts, row.id == failed.id ? 1 : 0);
      expect(row.errorMessage, row.id == failed.id ? 'boom' : contains('sync'));
    }
  });

  // A deferral hid an entry this worker can never process behind a retry
  // that could not succeed (media sync program spec 7.1).
  test('delete entries are failed with a message when no delete processor is '
      'wired', () async {
    await queue.enqueueDelete(
      mediaId: 'dead',
      contentHash: 'aa',
      originalExt: 'jpg',
      renditionExt: 'jpg',
    );
    final worker = disposed(MediaStoreWorker(queue: queue, pipeline: pipeline));
    await worker.drain(); // must terminate, not spin

    final row = (await queue.allForTesting()).single;
    expect(row.state, 'failed');
    expect(row.errorMessage, isNotNull);
    expect(row.attempts, 0, reason: 'no attempt was made');
    expect(pipeline.processed, isEmpty);
  });
}
