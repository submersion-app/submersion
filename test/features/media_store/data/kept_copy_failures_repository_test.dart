import 'package:clock/clock.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media_store/data/kept_copy_failures_repository.dart';
import 'package:submersion/features/media_store/data/offline_copy_candidates.dart';

KeepCandidate _candidate(String hash, {int stamp = 1000}) => KeepCandidate(
  mediaId: 'm-$hash',
  contentHash: hash,
  type: MediaType.video,
  rendition: false,
  storeStamp: DateTime.fromMillisecondsSinceEpoch(stamp),
  hasThumb: false,
);

void main() {
  late LocalCacheDatabase db;
  late DateTime now;
  late KeptCopyFailuresRepository repo;

  setUp(() {
    db = LocalCacheDatabase(NativeDatabase.memory());
    now = DateTime.utc(2026, 12, 6, 12);
    repo = KeptCopyFailuresRepository(database: db, clock: Clock(() => now));
  });

  tearDown(() => db.close());

  test('no failure means due', () async {
    expect(await repo.isDue(_candidate('a')), isTrue);
  });

  test(
    'transient failures back off 1 min, 5 min, 30 min, 2 h, 6 h, 6 h',
    () async {
      final c = _candidate('a');
      const waits = [
        Duration(minutes: 1),
        Duration(minutes: 5),
        Duration(minutes: 30),
        Duration(hours: 2),
        Duration(hours: 6),
        Duration(hours: 6),
      ];
      for (final (i, wait) in waits.indexed) {
        await repo.record(c, KeptCopyErrorKind.transient, 'timeout');
        final failure = (await repo.watch().first).single;
        expect(failure.attempts, i + 1);
        expect(
          failure.nextAttemptAt?.millisecondsSinceEpoch,
          now.add(wait).millisecondsSinceEpoch,
          reason: 'attempt ${i + 1}',
        );
        expect(await repo.isDue(c), isFalse);
        now = now.add(wait);
        expect(await repo.isDue(c), isTrue);
      }
    },
  );

  test('not found waits for a retry', () async {
    final c = _candidate('a');
    await repo.record(c, KeptCopyErrorKind.notFound, 'gone');
    now = now.add(const Duration(days: 30));

    expect(await repo.isDue(c), isFalse);

    await repo.retry('a');

    expect(await repo.isDue(c), isTrue);
  });

  test('a new upload re-arms a permanent failure', () async {
    await repo.record(_candidate('a'), KeptCopyErrorKind.hashMismatch, 'bad');

    expect(await repo.isDue(_candidate('a')), isFalse);
    expect(await repo.isDue(_candidate('a', stamp: 2000)), isTrue);
  });

  test('retryAll makes every failure due', () async {
    await repo.record(_candidate('a'), KeptCopyErrorKind.notFound, 'x');
    await repo.record(_candidate('b'), KeptCopyErrorKind.transient, 'y');

    await repo.retryAll();

    expect(await repo.isDue(_candidate('a')), isTrue);
    expect(await repo.isDue(_candidate('b')), isTrue);
  });

  test('clear and keepOnly drop rows', () async {
    for (final hash in ['a', 'b', 'c']) {
      await repo.record(_candidate(hash), KeptCopyErrorKind.transient, 'x');
    }

    await repo.clear('a');
    await repo.keepOnly({'b'});

    final left = await repo.watch().first;
    expect(left.map((f) => f.contentHash), ['b']);
    expect(left.single.mediaId, 'm-b');
    expect(left.single.kind, KeptCopyErrorKind.transient);
    expect(left.single.message, 'x');
  });

  test('a new upload starts the backoff again', () async {
    for (var i = 0; i < 5; i++) {
      await repo.record(_candidate('a'), KeptCopyErrorKind.transient, 'x');
    }

    await repo.record(
      _candidate('a', stamp: 2000),
      KeptCopyErrorKind.transient,
      'x',
    );

    final failure = (await repo.find('a'))!;
    expect(failure.attempts, 1);
    expect(
      failure.nextAttemptAt!.millisecondsSinceEpoch,
      now.add(const Duration(minutes: 1)).millisecondsSinceEpoch,
    );
  });
}
