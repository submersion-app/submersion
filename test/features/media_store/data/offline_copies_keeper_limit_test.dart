import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/media_store/network_status_service.dart';
import 'package:submersion/features/media_store/data/offline_copies_keeper.dart';
import 'package:submersion/core/services/media_store/store_keys.dart';

import 'offline_copies_keeper_support.dart';

/// The storage limit: only the newest items that fit stay offline (issue
/// #5443, the diver's follow-up).
void main() {
  late KeeperFixture f;

  setUp(() async {
    f = KeeperFixture();
    await f.setUp();
  });

  tearDown(() => f.tearDown());

  // taken_at is wall-clock-as-UTC, so a taken time reads back as UTC.
  DateTime at(int ms) => DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);

  test('keeps only the newest items that fit', () async {
    final oldest = await f.video(takenAt: 1000);
    final middle = await f.video(takenAt: 2000);
    final newest = await f.video(takenAt: 3000);
    f.policies.limit = newest.bytes.length + middle.bytes.length;

    await f.keeper.reconcile();

    expect(await f.kept.keptHashes(), {newest.hash, middle.hash});
    expect(f.store.downloads, hasLength(2));
    expect(f.keeper.current.limitReached, isTrue);
    expect(f.keeper.current.keptBackTo, at(2000));
    expect(f.keeper.current.outsideLimit, 1);
    expect(await f.kept.keptHashes(), isNot(contains(oldest.hash)));
  });

  test('stops at the first item that does not fit, though an older one '
      'would', () async {
    final oldest = await f.video(takenAt: 1000);
    const limit = 1000;
    // Fits on its own, but not beside the newest.
    await f.video(takenAt: 2000, size: limit - 1);
    final newest = await f.video(takenAt: 3000);
    f.policies.limit = limit;
    expect(newest.bytes.length + oldest.bytes.length, lessThan(limit));

    await f.keeper.reconcile();

    expect(await f.kept.keptHashes(), {newest.hash});
    expect(f.keeper.current.outsideLimit, 2);
  });

  test('a new item pushes the oldest copy out', () async {
    final older = await f.video(takenAt: 1000);
    final newer = await f.video(takenAt: 2000);
    f.policies.limit = older.bytes.length + newer.bytes.length;
    await f.keeper.reconcile();
    expect(await f.kept.keptHashes(), {older.hash, newer.hash});

    final newest = await f.video(takenAt: 3000);
    await f.keeper.reconcile();

    expect(await f.kept.keptHashes(), {newer.hash, newest.hash});
  });

  test('a kept copy counts by the bytes it takes', () async {
    final older = await f.video(takenAt: 1000);
    final newer = await f.video(takenAt: 2000, size: 5);
    await f.kept.put(
      newer.hash,
      await f.source(List.filled(40, 1)),
      thumb: false,
      extension: 'mov',
    );
    f.policies.limit = 40 + older.bytes.length - 1;

    await f.keeper.reconcile();

    expect(await f.kept.keptHashes(), {newer.hash});
  });

  test('a size it cannot find removes nothing past it', () async {
    final older = await f.video(takenAt: 1000);
    await f.kept.put(older.hash, await f.source(older.bytes), thumb: false);
    final unknown = await f.video(takenAt: 2000, sized: false);
    f.store.objects.remove(StoreKeys.objectKey(unknown.hash, extension: 'mov'));
    f.policies.limit = 1 << 20;

    await f.keeper.reconcile();

    expect(await f.kept.keptHashes(), {older.hash});
  });

  test('the store answers a size the rows do not record', () async {
    final unsized = await f.video(takenAt: 2000, sized: false);
    final older = await f.video(takenAt: 1000);
    f.policies.limit = unsized.bytes.length;

    await f.keeper.reconcile();

    expect(await f.kept.keptHashes(), {unsized.hash});
    expect(await f.kept.keptHashes(), isNot(contains(older.hash)));
  });

  test('with room for everything the limit is not reached', () async {
    await f.video();
    f.policies.limit = 1 << 30;

    await f.keeper.reconcile();

    expect(f.keeper.current.limitReached, isFalse);
    expect(f.keeper.current.outsideLimit, 0);
  });

  test('previewLimit counts the copies a lower limit would remove', () async {
    final oldest = await f.video(takenAt: 1000);
    final middle = await f.video(takenAt: 2000);
    final newest = await f.video(takenAt: 3000);
    await f.keeper.reconcile();

    final removed = await f.keeper.previewLimit(newest.bytes.length);

    expect(removed.count, 2);
    expect(removed.bytes, oldest.bytes.length + middle.bytes.length);
    expect(await f.kept.keptHashes(), hasLength(3));
  });

  test(
    'previewLimit counts newer items still to come against the limit',
    () async {
      final older = await f.video(takenAt: 1000);
      await f.keeper.reconcile();
      final newer = await f.video(takenAt: 2000);

      final removed = await f.keeper.previewLimit(newer.bytes.length);

      expect(removed.count, 1);
      expect(removed.bytes, older.bytes.length);
    },
  );

  group('review', () {
    test(
      'on mobile data without permission the store is not asked sizes',
      () async {
        final older = await f.video(takenAt: 1000);
        await f.kept.put(older.hash, await f.source(older.bytes), thumb: false);
        await f.video(takenAt: 2000, sized: false);
        f.network.kind = NetworkKind.cellular;
        f.policies.limit = 1 << 20;

        await f.keeper.reconcile();

        expect(f.store.heads, 0);
        expect(await f.kept.keptHashes(), {older.hash});
      },
    );

    test(
      'a download whose row records its size asks the store nothing',
      () async {
        await f.video();

        await f.keeper.reconcile();

        expect(f.store.heads, 0);
      },
    );

    test(
      'previewLimit with no store counts the kept copies it would remove',
      () async {
        final oldest = await f.video(takenAt: 1000);
        await f.video(takenAt: 2000);
        final newest = await f.video(takenAt: 3000);
        await f.keeper.reconcile();
        f.hasStore = false;

        final removed = await f.keeper.previewLimit(newest.bytes.length);

        expect(removed.count, 2);
        expect(removed.bytes, isNot(lessThan(oldest.bytes.length)));
      },
    );

    test('previewLimit counts past a size it cannot find', () async {
      final older = await f.video(takenAt: 1000);
      await f.keeper.reconcile();
      await f.video(takenAt: 2000, sized: false);
      f.network.kind = NetworkKind.offline;

      final removed = await f.keeper.previewLimit(older.bytes.length - 1);

      expect(removed.count, 1);
      expect(removed.bytes, older.bytes.length);
    });

    test('previewLimit counts copies, not posters left without one', () async {
      final kept = await f.video(takenAt: 1000);
      await f.keeper.reconcile();
      await f.video(takenAt: 2000, sized: false);
      f.network.kind = NetworkKind.offline;
      await f.kept.put('deleted-item', await f.source([1, 2, 3]), thumb: true);
      await f.kept.put(kept.hash, await f.source([4, 5]), thumb: true);

      final removed = await f.keeper.previewLimit(1);

      expect(removed.count, 1);
      expect(removed.bytes, kept.bytes.length + 2);
    });

    test(
      'an item that cannot be downloaded leaves its room to older ones',
      () async {
        final older = await f.video(takenAt: 1000);
        final missing = await f.video(takenAt: 2000);
        f.store.objects.remove(
          StoreKeys.objectKey(missing.hash, extension: 'mov'),
        );
        f.policies.limit = older.bytes.length;
        await f.keeper.reconcile();

        await f.keeper.reconcile();

        expect(await f.kept.keptHashes(), {older.hash});
      },
    );
  });

  test('previewLimit gives up on a store that does not answer', () async {
    final stuck = KeeperFixture();
    await stuck.setUp(
      runtime: () => Completer<KeeperRuntime?>().future,
      previewTimeout: const Duration(milliseconds: 50),
    );
    addTearDown(stuck.tearDown);
    final older = await stuck.video(takenAt: 1000);
    await stuck.kept.put(
      older.hash,
      await stuck.source(older.bytes),
      thumb: false,
    );

    final removed = await stuck.keeper.previewLimit(1);

    expect(removed.count, 1);
  });

  test(
    'an item larger than the whole limit is skipped, and older ones kept',
    () async {
      final older = await f.video(takenAt: 1000);
      final huge = await f.video(takenAt: 2000, size: 1 << 30);
      f.policies.limit = older.bytes.length;

      await f.keeper.reconcile();

      expect(await f.kept.keptHashes(), {older.hash});
      expect(f.store.downloads, isNot(contains(contains(huge.hash))));
      expect(f.keeper.current.tooLarge, 1);
      expect(f.keeper.current.limitReached, isFalse);
    },
  );

  group('review round 3', () {
    test(
      'the item at the edge of the limit is not fetched and removed by turns',
      () async {
        final older = await f.video(takenAt: 1000, thumb: true);
        final newer = await f.video(takenAt: 2000, thumb: true);
        // Room for both copies and one 3-byte poster, not two.
        f.policies.limit = older.bytes.length + newer.bytes.length + 3;

        await f.keeper.reconcile();
        await f.keeper.reconcile();
        await f.keeper.reconcile();

        expect(f.store.downloads, hasLength(1));
        expect(await f.kept.keptHashes(), {newer.hash});
      },
    );

    test('an upgrade kept as it is leaves no partial behind', () async {
      final item = await f.video(takenAt: 1000, size: 1 << 30);
      await f.kept.put(
        item.hash,
        await f.source([1, 2, 3, 4]),
        thumb: false,
        sourceVersion: 500,
      );
      final partial = await f.kept.partialFile('${item.hash}.o');
      await partial.writeAsBytes([5, 6, 7]);
      f.policies.limit = 1000;

      await f.keeper.reconcile();

      expect(await f.kept.keptHashes(), {item.hash});
      expect(await f.kept.partialHashes(), isEmpty);
    });

    test('an unsized item is asked its size once a session', () async {
      final kept = await f.video(takenAt: 2000);
      await f.keeper.reconcile();
      await f.video(takenAt: 1000, sized: false);
      f.policies.limit = kept.bytes.length;

      await f.keeper.reconcile();
      await f.keeper.reconcile();

      expect(f.store.heads, 1);
    });
  });
}
