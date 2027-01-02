import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/features/media_store/data/library_copy_removal.dart';
import 'package:submersion/features/media_store/data/library_full_copies_repository.dart';
import 'package:submersion/features/media_store/data/media_transfer_queue_repository.dart';
import 'package:submersion/features/media_store/data/removal_consent.dart';
import 'package:submersion/features/media_store/domain/library_thumbnail_rule.dart';

/// Answers a fixed list and records what it was asked with.
class _Copies extends LibraryFullCopiesRepository {
  _Copies(this.copies);

  List<LibraryFullCopy> copies;
  String? askedStore;

  @override
  Future<List<LibraryFullCopy>> find({
    required String storeId,
    required LibraryThumbnailRule rule,
  }) async {
    askedStore = storeId;
    return rule.ownIsOn ? copies : const [];
  }
}

LibraryFullCopy _copy(String id, {String? hash, int bytes = 100}) =>
    LibraryFullCopy(mediaId: id, contentHash: hash ?? 'hash-$id', bytes: bytes);

const RemovalTally _noRemovals = (outstanding: {}, kept: {});

/// What is left to remove, and starting and stopping it (issue #5815).
void main() {
  group('what is left', () {
    test('counts items, and shared bytes once', () {
      final left = FullCopiesLeft.of((
        terms: null,
        copies: [
          _copy('a', hash: 'same', bytes: 100),
          _copy('b', hash: 'same', bytes: 120),
          _copy('c', bytes: 30),
        ],
      ), _noRemovals);
      expect(left.count, 3);
      expect(left.bytes, 150);
      expect(left.isEmpty, isFalse);
    });

    // Or a page that shows one would keep offering the other.
    test('is not the same for other copies of the same size', () {
      FullCopiesLeft of(String id) =>
          FullCopiesLeft.of((terms: null, copies: [_copy(id)]), _noRemovals);
      expect(of('a'), of('a'));
      expect(of('a'), isNot(of('b')));
    });

    test('tells what is under way from what stays, and why', () {
      final left = FullCopiesLeft.of(
        (
          terms: null,
          copies: [_copy('a'), _copy('b'), _copy('c'), _copy('d'), _copy('e')],
        ),
        (
          outstanding: {'a'},
          kept: {
            'b': CopyKept.notFound,
            'c': CopyKept.noAccess,
            'd': CopyKept.notFound,
            'e': CopyKept.changed,
          },
        ),
      );
      expect(left.removing, 1);
      expect(left.notFound, 2);
      expect(left.noAccess, 1);
      expect(left.changed, 1);
    });

    test('forgets a kept copy that is gone from the store since', () {
      final left = FullCopiesLeft.of(
        (terms: null, copies: const []),
        (outstanding: {}, kept: {'a': CopyKept.notFound}),
      );
      expect(left.notFound, 0);
      expect(left.isEmpty, isTrue);
    });
  });

  group('removal', () {
    late LocalCacheDatabase cacheDb;
    late MediaTransferQueueRepository queue;
    late int kicks;
    late RemovalConsent consent;
    final switchedAt = DateTime(2026, 7, 1);

    setUp(() {
      cacheDb = LocalCacheDatabase(
        NativeDatabase.memory(setup: registerAppSqlFunctions),
      );
      queue = MediaTransferQueueRepository(database: cacheDb);
      kicks = 0;
      SharedPreferences.setMockInitialValues({});
      consent = RemovalConsent();
    });
    tearDown(() => cacheDb.close());

    LibraryCopyRemoval removal(
      _Copies copies, {
      bool on = true,
      String? storeId = 's1',
      String? announced = 's1',
      Future<void> Function()? drain,
      DateTime? Function()? switched,
    }) => LibraryCopyRemoval(
      copies: copies,
      queue: queue,
      rule: () async => LibraryThumbnailRule(
        apple: on,
        deviceId: 'me',
        library: PhotoLibraryKind.apple,
      ),
      storeId: () async => storeId,
      announcedStoreId: () async => announced,
      drain: drain ?? () async => kicks++,
      consent: consent,
      switchedAt: () async => switched == null ? switchedAt : switched(),
    );

    final terms = (storeId: 's1', switchedAt: switchedAt);
    final RemovalOffer offer = (terms: terms, copies: [_copy('a'), _copy('b')]);

    test('start queues every copy and wakes the worker', () async {
      final copies = _Copies([_copy('a'), _copy('b')]);
      final r = removal(copies);
      expect(await r.start((await r.left()).offer), 2);
      final tally = await queue.watchRemovals().first;
      expect(tally.outstanding, {'a', 'b'});
      expect(copies.askedStore, 's1');
      expect(kicks, 1);
    });

    test('a worker that cannot run leaves the removals queued', () async {
      final r = removal(
        _Copies([_copy('a')]),
        drain: () async => throw StateError('store is closed'),
      );
      expect(await r.start(offer), 1);
      expect((await queue.watchRemovals().first).outstanding, {'a'});
    });

    test('stop drops the ones that have not begun', () async {
      final r = removal(_Copies([_copy('a'), _copy('b')]));
      await r.start(offer);
      await r.stop();
      expect((await queue.watchRemovals().first).outstanding, isEmpty);
    });

    test('start records the agreement; keeping them or stop ends it', () async {
      final r = removal(_Copies([_copy('a')]));
      Future<DateTime?> granted() =>
          consent.grantedAt('s1', switchedAt: switchedAt);
      expect(await granted(), isNull);
      await r.start(offer);
      expect(await granted(), isNotNull);
      await r.decline();
      expect(await granted(), isNull);
      await r.start(offer);
      await r.stop();
      expect(await granted(), isNull);
    });

    // The user reads the question for as long as they like.
    group('an offer confirmed after', () {
      late DateTime at;
      late String attached;
      late LibraryCopyRemoval r;
      late _Copies copies;

      setUp(() {
        at = switchedAt;
        attached = 's1';
        copies = _Copies([_copy('a')]);
        r = LibraryCopyRemoval(
          copies: copies,
          queue: queue,
          rule: () async => const LibraryThumbnailRule(
            apple: true,
            deviceId: 'me',
            library: PhotoLibraryKind.apple,
          ),
          storeId: () async => attached,
          announcedStoreId: () async => null,
          drain: () async => kicks++,
          consent: consent,
          switchedAt: () async => at,
        );
      });

      Future<void> expectRefused(RemovalOffer offered) async {
        expect(await r.start(offered), isNull);
        expect((await queue.watchRemovals().first).outstanding, isEmpty);
        expect(await consent.grantedAt(attached, switchedAt: at), isNull);
        expect(kicks, 0);
      }

      test('another store was attached is no yes for that one', () async {
        final offered = (await r.left()).offer;
        attached = 's2';
        await expectRefused(offered);
      });

      test('the switch was changed is no yes under the new one', () async {
        final offered = (await r.left()).offer;
        at = DateTime(2026, 7, 2);
        await expectRefused(offered);
        // Asked again, it is.
        expect(await r.start((await r.left()).offer), 1);
        expect(await consent.grantedAt('s1', switchedAt: at), isNotNull);
      });

      // The dialog names how many there are, and their size.
      test('more copies arrived removes only the ones shown', () async {
        final offered = (await r.left()).offer;
        copies.copies = [_copy('b'), _copy('a', bytes: 200), _copy('c')];
        expect(await r.start(offered), 1);
        expect((await queue.watchRemovals().first).outstanding, {'a'});
      });

      test('an item got other bytes leaves those alone', () async {
        final offered = (await r.left()).offer;
        copies.copies = [_copy('a', hash: 'other')];
        expect(await r.start(offered), 0);
        expect((await queue.watchRemovals().first).outstanding, isEmpty);
      });

      test('no terms is a yes to nothing', () {
        return expectRefused((terms: null, copies: [_copy('a')]));
      });
    });

    test('queues nothing that no agreement could cover', () async {
      final copies = _Copies([_copy('a')]);
      expect(await removal(copies, switched: () => null).start(offer), isNull);
      expect(await removal(copies, storeId: null).start(offer), isNull);
      expect((await queue.watchRemovals().first).outstanding, isEmpty);
    });

    test('finds nothing with the switch off or no store', () async {
      final copies = _Copies([_copy('a')]);
      expect((await removal(copies, on: false).find()).copies, isEmpty);
      expect((await removal(copies, storeId: null).find()).copies, isEmpty);
    });

    test('finds nothing in a store the library has left', () async {
      final copies = _Copies([_copy('a')]);
      expect((await removal(copies, announced: 's2').find()).copies, isEmpty);
      expect(
        (await removal(copies, announced: null).find()).copies,
        hasLength(1),
      );
    });
  });
}
