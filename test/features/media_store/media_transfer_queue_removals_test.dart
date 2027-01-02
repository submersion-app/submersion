import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/features/media_store/data/media_transfer_queue_repository.dart';

/// Removing a full copy as a queued job (issue #5815).
void main() {
  late LocalCacheDatabase db;
  late MediaTransferQueueRepository queue;

  setUp(() {
    db = LocalCacheDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    queue = MediaTransferQueueRepository(database: db);
  });
  tearDown(() => db.close());

  Future<int> enqueue(List<String> ids) => queue.enqueueRemovals([
    for (final id in ids) (mediaId: id, contentHash: 'hash-$id'),
  ]);

  Future<List<MediaTransferQueueEntry>> removals() async => [
    for (final row in await queue.allForTesting())
      if (row.direction == kRemovalDirection) row,
  ];

  test('queues one removal per item, with its hash', () async {
    expect(await enqueue(['a', 'b']), 2);
    expect(
      {for (final r in await removals()) r.mediaId: r.contentHash},
      {'a': 'hash-a', 'b': 'hash-b'},
    );
    expect(await enqueue([]), 0);
  });

  test('a live removal is left as it is', () async {
    await enqueue(['a', 'b']);
    final first = await removals();
    await queue.markTransferring(first.first.id);

    expect(await enqueue(['a', 'b']), 0);
    expect(
      [for (final r in await removals()) r.id],
      [for (final r in first) r.id],
    );
  });

  test('a finished, kept or failed removal is asked again', () async {
    await enqueue(['done', 'kept', 'failed']);
    final rows = {for (final r in await removals()) r.mediaId: r.id};
    await queue.markDone(rows['done']!);
    await queue.markKept(rows['kept']!, CopyKept.notFound);
    await queue.fail(rows['failed']!, 'boom');

    expect(await enqueue(['done', 'kept', 'failed']), 3);
    final again = await removals();
    expect(again, hasLength(3));
    for (final row in again) {
      expect(row.state, 'pending');
      expect(row.payloadJson, isNull);
      expect(row.errorMessage, isNull);
    }
  });

  test('keys found in the store travel with their removal', () async {
    await queue.enqueueRemovals(
      [(mediaId: 'a', contentHash: 'h'), (mediaId: 'b', contentHash: 'h')],
      strayKeys: {
        'a': ['smv1/objects/h.jpeg'],
      },
    );
    final rows = {for (final r in await removals()) r.mediaId: r};
    expect(strayCopyKeys(rows['a']!), ['smv1/objects/h.jpeg']);
    expect(copyKeptReason(rows['a']!), isNull);
    expect(strayCopyKeys(rows['b']!), isEmpty);
  });

  test('a library of thousands queues in one go', () async {
    final ids = [for (var i = 0; i < 2168; i++) 'm$i'];
    expect(await enqueue(ids), 2168);
    expect(await enqueue(ids), 0);
    expect(await queue.cancelRemovals(), 2168);
  });

  test('an upload of the same item is a different job', () async {
    await queue.enqueueUpload(mediaId: 'a');
    expect(await enqueue(['a']), 1);
    expect(await queue.allForTesting(), hasLength(2));
  });

  test('cancel drops only removals that have not begun', () async {
    await queue.enqueueUpload(mediaId: 'upload');
    await enqueue(['moving', 'waiting', 'kept']);
    final rows = {for (final r in await removals()) r.mediaId: r.id};
    await queue.markTransferring(rows['moving']!);
    await queue.markKept(rows['kept']!, CopyKept.noAccess);

    expect(await queue.cancelRemovals(), 1);
    expect(
      {for (final r in await queue.allForTesting()) r.mediaId},
      {'upload', 'moving', 'kept'},
    );
  });

  test('cancel leaves a removal a worker has claimed', () async {
    await enqueue(['a']);
    final claimed = await queue.claimNextPending(DateTime.now());
    expect(await queue.cancelRemovals(), 0);
    queue.release(claimed!.id);
    expect(await queue.cancelRemovals(), 1);
  });

  test('the tally names what is outstanding and what was kept', () async {
    await enqueue(['wait', 'move', 'gone', 'hidden', 'done', 'failed']);
    final rows = {for (final r in await removals()) r.mediaId: r.id};
    await queue.markTransferring(rows['move']!);
    await queue.markKept(rows['gone']!, CopyKept.notFound);
    await queue.markKept(rows['hidden']!, CopyKept.noAccess);
    await queue.markDone(rows['done']!);
    await queue.fail(rows['failed']!, 'boom');
    await queue.enqueueUpload(mediaId: 'upload');

    final tally = await queue.watchRemovals().first;
    expect(tally.outstanding, {'wait', 'move'});
    expect(tally.kept, {
      'gone': CopyKept.notFound,
      'hidden': CopyKept.noAccess,
    });
  });

  test('a reason a later version wrote is not read as a known one', () async {
    await enqueue(['a']);
    final id = (await removals()).single.id;
    await queue.markDone(id);
    for (final payload in ['{"kept":"someday","keys":"x"}', 'not json', '[]']) {
      await (db.update(db.mediaTransferQueue)..where((t) => t.id.equals(id)))
          .write(MediaTransferQueueCompanion(payloadJson: Value(payload)));
      expect(copyKeptReason((await removals()).single), isNull);
      expect(strayCopyKeys((await removals()).single), isEmpty);
    }
  });

  test('a removal never counts as an upload', () async {
    await enqueue(['wait', 'move', 'later']);
    final rows = {for (final r in await removals()) r.mediaId: r.id};
    await queue.markTransferring(rows['move']!);

    var summary = await queue.watchSummary().first;
    expect(summary.removing, 3);
    expect(summary.transferring + summary.queued, 0);
    expect(summary.isBusy, isFalse);
    expect(summary.isEmpty, isFalse);

    // Parked after a failure, it is waiting like any other row.
    await queue.markFailed(rows['later']!, 'boom');
    summary = await queue.watchSummary().first;
    expect(summary.removing, 2);
    expect(summary.waiting, 1);
    // But it is no upload, so it says nothing of why uploads wait.
    expect(summary.waitingReason, isNull);
    expect(summary.uploads, 0);
    final upload = await queue.enqueueUpload(mediaId: 'new');
    await queue.markFailed(upload, 'offline');
    summary = await queue.watchSummary().first;
    expect(summary.waiting, 2);
    expect(summary.uploads, 1);
    expect(summary.waitingReason, 'offline');
  });

  // Settings reads the reason as "Photo transfers are paused".
  test('a removal never hides or stands in for why uploads wait', () async {
    final upload = await queue.enqueueUpload(mediaId: 'new');
    await queue.markFailed(upload, 'offline');
    // markFailed stamps the wall clock, so make the removal the newer one.
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await enqueue(['fails', 'waits']);
    final rows = {for (final r in await removals()) r.mediaId: r.id};
    await queue.markFailed(rows['fails']!, 'boom');
    expect((await queue.watchSummary().first).waitingReason, 'offline');

    await queue.markDone(upload);
    await queue.deferDueRemovals(
      DateTime.now().add(const Duration(minutes: 10)),
      reason: 'Waiting for this device to finish a sync',
      claimed: rows['waits']!,
    );
    final summary = await queue.watchSummary().first;
    expect(summary.waitingRemovals, 2);
    expect(summary.waitingReason, isNull);
  });
}
