import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/services/media_source_resolver_registry.dart';
import 'package:submersion/features/media_store/data/media_cache_store.dart';
import 'package:submersion/features/media_store/data/media_store_worker.dart';
import 'package:submersion/features/media_store/data/media_transfer_queue_repository.dart';
import 'package:submersion/features/media_store/data/media_upload_pipeline.dart';
import 'package:submersion/features/media_store/domain/media_transfer_hold.dart';

import '../../helpers/in_memory_media_object_store.dart';
import '../../helpers/temp_dir.dart';
import '../../helpers/test_database.dart';

/// Records what it processed, holding each transfer until [hold] completes.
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
  final started = <String>[];
  Completer<void>? hold;

  @override
  Future<UploadOutcome> process(MediaTransferQueueEntry entry) async {
    started.add(entry.mediaId);
    await queueRef.markTransferring(entry.id);
    await hold?.future;
    await queueRef.markDone(entry.id);
    return UploadOutcome.uploaded;
  }
}

/// Holds a claim it has taken until [hold] completes.
class _SlowClaimQueue extends MediaTransferQueueRepository {
  _SlowClaimQueue(LocalCacheDatabase database) : super(database: database);

  final hold = Completer<void>();
  int? claimed;

  @override
  Future<MediaTransferQueueEntry?> claimNextPending(DateTime now) async {
    final entry = await super.claimNextPending(now);
    claimed = entry?.id;
    await hold.future;
    return entry;
  }
}

/// Issue #6292: a runtime rebuild leaves the worker it replaces draining,
/// with the resolvers and accounts it was built with. The transfer it is on
/// finishes; every row after it belongs to the replacement, which knows the
/// accounts as they are now.
void main() {
  late LocalCacheDatabase cacheDb;
  late Directory root;
  late MediaTransferQueueRepository queue;
  late MediaRepository mediaRepository;

  _RecordingPipeline buildPipeline() => _RecordingPipeline(
    queueRef: queue,
    mediaRepository: mediaRepository,
    queue: queue,
    store: InMemoryMediaObjectStore(),
    registry: MediaSourceResolverRegistry({}),
    cache: MediaCacheStore(database: cacheDb, root: root),
  );

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await setUpTestDatabase();
    mediaRepository = MediaRepository();
    cacheDb = LocalCacheDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    root = await Directory.systemTemp.createTemp('worker_superseded');
    queue = MediaTransferQueueRepository(database: cacheDb);
  });

  tearDown(() async {
    await cacheDb.close();
    await deleteTempDir(root);
    await tearDownTestDatabase();
  });

  Future<void> waitUntil(bool Function() condition) async {
    for (var i = 0; i < 2000 && !condition(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(condition(), isTrue, reason: 'timed out waiting');
  }

  test('a disposed worker finishes its transfer and takes no other', () async {
    await queue.enqueueUpload(mediaId: 'm1');
    await queue.enqueueUpload(mediaId: 'm2');
    final pipeline = buildPipeline()..hold = Completer<void>();
    final worker = MediaStoreWorker(queue: queue, pipeline: pipeline);

    final drain = worker.drain();
    await waitUntil(() => pipeline.started.isNotEmpty);
    worker.dispose();
    pipeline.hold!.complete();
    await drain;

    expect(pipeline.started, ['m1']);
    final states = {
      for (final row in await queue.allForTesting()) row.mediaId: row.state,
    };
    expect(states, {'m1': 'done', 'm2': 'pending'});
  });

  test('its replacement takes the rows it left', () async {
    await queue.enqueueUpload(mediaId: 'm1');
    await queue.enqueueUpload(mediaId: 'm2');
    final oldPipeline = buildPipeline()..hold = Completer<void>();
    final superseded = MediaStoreWorker(queue: queue, pipeline: oldPipeline);
    final first = superseded.drain();
    await waitUntil(() => oldPipeline.started.isNotEmpty);

    superseded.dispose();
    final newPipeline = buildPipeline();
    final replacement = MediaStoreWorker(queue: queue, pipeline: newPipeline);
    addTearDown(replacement.dispose);
    await replacement.drain();
    oldPipeline.hold!.complete();
    await first;

    expect(oldPipeline.started, ['m1']);
    expect(newPipeline.started, ['m2']);
  });

  // Disposed while the preflight's network call is out: nothing is claimed
  // yet, and nothing may be.
  test('a worker disposed during its preflight claims nothing', () async {
    await queue.enqueueUpload(mediaId: 'm1');
    final answer = Completer<MediaTransferHoldKind?>();
    final pipeline = buildPipeline();
    final worker = MediaStoreWorker(
      queue: queue,
      pipeline: pipeline,
      preflight: () => answer.future,
    );

    final drain = worker.drain();
    await pumpEventQueue();
    worker.dispose();
    answer.complete(null);
    await drain;

    expect(pipeline.started, isEmpty);
  });

  // No gate, so nothing else is asked between the claim and the transfer.
  test('a worker disposed while claiming starts nothing', () async {
    final claiming = _SlowClaimQueue(cacheDb);
    await claiming.enqueueUpload(mediaId: 'm1');
    final pipeline = buildPipeline();
    final worker = MediaStoreWorker(queue: claiming, pipeline: pipeline);

    final drain = worker.drain();
    await waitUntil(() => claiming.claimed != null);
    worker.dispose();
    claiming.hold.complete();
    await drain;

    expect(pipeline.started, isEmpty);
    expect(claiming.isClaimedForTesting(claiming.claimed!), isFalse);
    expect((await queue.allForTesting()).single.state, 'pending');
  });

  // The replacement's drain skipped the row while it was claimed and armed
  // nothing for it, so giving the claim back in silence would strand it.
  test('a row claimed but not started goes to the replacement', () async {
    await queue.enqueueUpload(mediaId: 'm1');
    final gate = Completer<WorkerGate>();
    var asked = false;
    final oldPipeline = buildPipeline();
    final superseded = MediaStoreWorker(
      queue: queue,
      pipeline: oldPipeline,
      gate: (_) {
        asked = true;
        return gate.future;
      },
    );
    final first = superseded.drain();
    await waitUntil(() => asked);

    superseded.dispose();
    final newPipeline = buildPipeline();
    final replacement = MediaStoreWorker(queue: queue, pipeline: newPipeline);
    addTearDown(replacement.dispose);
    await replacement.drain();
    expect(newPipeline.started, isEmpty, reason: 'the row is claimed');

    gate.complete(WorkerGate.proceed);
    await first;
    await waitUntil(() => newPipeline.started.isNotEmpty);

    expect(oldPipeline.started, isEmpty);
    expect(newPipeline.started, ['m1']);
  });
}
