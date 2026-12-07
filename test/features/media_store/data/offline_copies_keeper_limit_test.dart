import 'package:flutter_test/flutter_test.dart';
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

  DateTime at(int ms) => DateTime.fromMillisecondsSinceEpoch(ms);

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
    await f.video(takenAt: 2000, size: 1 << 30);
    final newest = await f.video(takenAt: 3000);
    f.policies.limit = newest.bytes.length + oldest.bytes.length + 10;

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
}
