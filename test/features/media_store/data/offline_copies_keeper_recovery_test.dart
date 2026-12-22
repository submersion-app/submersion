import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/core/services/media_store/media_object_store.dart';
import 'package:submersion/core/services/media_store/network_status_service.dart';
import 'package:submersion/core/services/media_store/store_keys.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media_store/data/kept_copy_failures_repository.dart';
import 'package:submersion/features/media_store/data/kept_copy_store.dart';
import 'package:submersion/features/media_store/data/media_cache_store.dart';
import 'package:submersion/features/media_store/data/offline_copy_candidates.dart';
import 'package:submersion/features/media_store/domain/offline_copies_status.dart';

import 'offline_copies_keeper_support.dart';

/// A pool whose reads and writes a test can step in after.
class _HookedKept extends KeptCopyStore {
  _HookedKept(LocalCacheDatabase db, Directory root)
    : super(database: db, root: root);

  /// Runs once, after the next read of the kept versions.
  void Function()? afterVersions;

  /// Runs after each put.
  void Function(bool thumb)? afterPut;

  @override
  Future<Map<String, int?>> keptVersions() async {
    final versions = await super.keptVersions();
    final hook = afterVersions;
    afterVersions = null;
    hook?.call();
    return versions;
  }

  @override
  Future<File> put(
    String contentHash,
    File source, {
    required bool thumb,
    String? extension,
    int? sourceVersion,
  }) async {
    final file = await super.put(
      contentHash,
      source,
      thumb: thumb,
      extension: extension,
      sourceVersion: sourceVersion,
    );
    afterPut?.call(thumb);
    return file;
  }
}

/// How the keeper recovers from interruptions, races and stale state
/// (issue #5443, review).
void main() {
  late KeeperFixture f;
  late _HookedKept kept;

  setUp(() async {
    f = KeeperFixture();
    await f.setUp(keptStore: (db, root) => kept = _HookedKept(db, root));
  });

  tearDown(() => f.tearDown());

  Future<KeepCandidate> candidateOf(String hash) async =>
      (await OfflineCopyCandidates(db: f.db).wanted(
        videos: true,
        photos: true,
        storeId: 'store-1',
        deviceId: 'me',
      )).singleWhere((c) => c.contentHash == hash);

  test('a due failure held back by a gate arms no zero-delay retry', () async {
    final item = await f.video();
    await f.failures.record(
      await candidateOf(item.hash),
      KeptCopyErrorKind.transient,
      'boom',
    );
    await f.failures.retry(item.hash);
    f.network.kind = NetworkKind.offline;

    await f.keeper.reconcile();

    expect(f.keeper.current.hold, KeeperHold.offline);
    expect(f.keeper.scheduledRetryAt, isNull);
  });

  test('a download cut short after progress resumes in the same run and is '
      'not a failure', () async {
    final item = await f.video();
    var thrown = false;
    f.store.beforePiece = (key, piece) {
      if (piece == 2 && !thrown) {
        thrown = true;
        throw const MediaStoreException(
          'connection reset',
          kind: MediaStoreErrorKind.transient,
        );
      }
    };

    await f.keeper.reconcile();

    expect(await f.failures.find(item.hash), isNull);
    expect(f.store.starts, [0, 8]);
    expect(await kept.keptHashes(), {item.hash});
  });

  test(
    'a download that fails before any progress is still a failure',
    () async {
      final item = await f.video();
      f.store.beforePiece = (key, piece) => throw const MediaStoreException(
        'boom',
        kind: MediaStoreErrorKind.transient,
      );

      await f.keeper.reconcile();

      expect((await f.failures.find(item.hash))!.attempts, 1);
    },
  );

  test(
    'posters are not kept for a type switched off during the pass',
    () async {
      final item = await f.video(thumb: true);
      await kept.put(item.hash, await f.source(item.bytes), thumb: false);
      kept.afterVersions = () => f.policies.videos = false;

      await f.keeper.reconcile();

      expect(await kept.keptThumbHashes(), isEmpty);
    },
  );

  test('a copy finished as its switch went off does not stay', () async {
    final item = await f.video();
    kept.afterPut = (thumb) {
      if (!thumb) f.policies.videos = false;
    };

    await f.keeper.reconcile();

    expect(await kept.keptHashes(), isEmpty);
    expect(await f.failures.find(item.hash), isNull);
  });

  test('a poster left without its copy is removed', () async {
    await kept.put('deleted-item', await f.source([1, 2]), thumb: true);

    await f.keeper.reconcile();

    expect(await kept.keptThumbHashes(), isEmpty);
  });

  test('removeType removes a poster left without its copy', () async {
    await kept.put('deleted-item', await f.source([1, 2]), thumb: true);

    await f.keeper.removeType(MediaType.video);

    expect(await kept.keptThumbHashes(), isEmpty);
  });

  test('a rendition replaced in the store since its partial was written '
      'starts over', () async {
    final item = await f.video(rendition: true);
    final key = StoreKeys.renditionKey(
      item.hash,
      ext: StoreKeys.renditionExtension(isVideo: true),
    );
    f.store.modified[key] = DateTime.now();
    final partial = await kept.partialFile('${item.hash}.r1000');
    await partial.writeAsBytes(utf8.encode('OLD!'));
    await partial.setLastModified(DateTime(2000));

    await f.keeper.reconcile();

    expect(f.store.starts, [0]);
    final file = await kept.find(item.hash, thumb: false);
    expect(await file!.readAsBytes(), item.bytes);
  });

  test('a rendition partial newer than the store object resumes', () async {
    final item = await f.video(rendition: true);
    final key = StoreKeys.renditionKey(
      item.hash,
      ext: StoreKeys.renditionExtension(isVideo: true),
    );
    f.store.modified[key] = DateTime(2000);
    final partial = await kept.partialFile('${item.hash}.r1000');
    await partial.writeAsBytes(item.bytes.sublist(0, 4));

    await f.keeper.reconcile();

    expect(f.store.starts, [4]);
    final file = await kept.find(item.hash, thumb: false);
    expect(await file!.readAsBytes(), item.bytes);
  });

  test('a bad hash after resuming a partial is tried again, not given up '
      'on', () async {
    final item = await f.video();
    final partial = await kept.partialFile('${item.hash}.o');
    await partial.writeAsBytes(utf8.encode('BAD!'));

    await f.keeper.reconcile();

    final failure = (await f.failures.find(item.hash))!;
    expect(failure.kind, KeptCopyErrorKind.transient);
    expect(failure.nextAttemptAt, isNotNull);
    expect(await kept.partialHashes(), isEmpty);
  });

  test(
    'a poster the store lacked is fetched once a new one is uploaded',
    () async {
      final item = await f.video(thumb: true);
      f.store.objects.remove(StoreKeys.thumbKey(item.hash));
      await f.keeper.reconcile();
      expect(await kept.keptThumbHashes(), isEmpty);

      f.store.objects[StoreKeys.thumbKey(item.hash)] = [7, 7, 7];
      await (f.db.update(f.db.media)
            ..where((t) => t.contentHash.equals(item.hash)))
          .write(const MediaCompanion(remoteThumbUploadedAt: Value(2000)));
      await f.keeper.reconcile();

      expect(await kept.keptThumbHashes(), {item.hash});
    },
  );

  test('a poster is not kept below the free-space floor', () async {
    final item = await f.video(thumb: true);
    await kept.put(item.hash, await f.source(item.bytes), thumb: false);
    f.space = (free: 2 * keeperTestGib, total: 10 * keeperTestGib);

    await f.keeper.reconcile();

    expect(await kept.keptThumbHashes(), isEmpty);
  });

  test('a partial left from an earlier download goes once the copy is '
      'promoted from the cache', () async {
    final item = await f.video();
    await (await kept.partialFile('${item.hash}.o')).writeAsBytes([1, 2]);
    await f.cache.put(
      item.hash,
      MediaCacheKind.original,
      await f.source(item.bytes),
      extension: 'mov',
    );

    await f.keeper.reconcile();

    expect(await kept.keptHashes(), {item.hash});
    expect(await kept.partialHashes(), isEmpty);
  });

  test('a poster uploaded again replaces the kept one, from the store '
      'rather than the cache', () async {
    final item = await f.video(thumb: true);
    await f.keeper.reconcile();
    f.store.objects[StoreKeys.thumbKey(item.hash)] = [7, 7, 7];
    await f.cache.put(
      item.hash,
      MediaCacheKind.thumb,
      await f.source([5, 5]),
      extension: 'jpg',
    );
    await (f.db.update(f.db.media)
          ..where((t) => t.contentHash.equals(item.hash)))
        .write(const MediaCompanion(remoteThumbUploadedAt: Value(2000)));

    await f.keeper.reconcile();

    final poster = await kept.entry(item.hash, thumb: true);
    expect(await poster!.file.readAsBytes(), [7, 7, 7]);
  });

  test('a kept poster as new as the upload is not fetched again', () async {
    final item = await f.video(thumb: true);
    await f.keeper.reconcile();
    f.store.objects[StoreKeys.thumbKey(item.hash)] = [7, 7, 7];

    await f.keeper.reconcile();

    final poster = await kept.entry(item.hash, thumb: true);
    expect(await poster!.file.readAsBytes(), [9, 9, 9]);
  });

  test('the partial of an upgrade to the original stays for the next pass, '
      'beside the rendition kept', () async {
    final item = await f.video();
    await kept.put(
      item.hash,
      await f.source([1, 2, 3]),
      thumb: false,
      extension: 'mp4',
      sourceVersion: 500,
    );
    await (await kept.partialFile(
      '${item.hash}.o',
    )).writeAsBytes(item.bytes.sublist(0, 4));
    f.store.beforePiece = (key, piece) => throw const MediaStoreException(
      'connection reset',
      kind: MediaStoreErrorKind.transient,
    );

    await f.keeper.reconcile();

    expect(await kept.partialHashes(), {'${item.hash}.o'});
  });

  test('a removal waits for the pass under way, so nothing it keeps '
      'outlives the removal', () async {
    await f.video();
    final release = Completer<void>();
    final started = Completer<void>();
    f.store.beforePiece = (key, piece) async {
      if (piece != 1) return;
      if (!started.isCompleted) started.complete();
      await release.future;
    };
    final pass = f.keeper.reconcile();
    await started.future;
    f.policies.videos = false;
    var removed = false;
    final removal = f.keeper.removeAll().then((_) => removed = true);
    await pumpEventQueue();

    expect(removed, isFalse);

    release.complete();
    await Future.wait([pass, removal]);

    expect(await kept.keptHashes(), isEmpty);
    expect(await kept.partialHashes(), isEmpty);
  });

  test('a pass asked for during a removal runs after it', () async {
    final item = await f.video();
    final release = Completer<void>();
    final started = Completer<void>();
    var held = false;
    f.store.beforePiece = (key, piece) async {
      if (piece != 1 || held) return;
      held = true;
      started.complete();
      await release.future;
    };
    final pass = f.keeper.reconcile();
    await started.future;
    final removal = f.keeper.removeType(MediaType.photo);
    unawaited(f.keeper.reconcile());
    release.complete();
    await Future.wait([pass, removal]);
    await f.keeper.reconcile();

    expect(await kept.keptHashes(), {item.hash});
  });

  test(
    'a pass stopped between items by a removal runs again after it',
    () async {
      final cached = await f.video(takenAt: 2000);
      final later = await f.video(takenAt: 1000);
      await f.cache.put(
        cached.hash,
        MediaCacheKind.original,
        await f.source(cached.bytes),
        extension: 'mov',
      );
      Future<void>? removal;
      kept.afterPut = (thumb) {
        if (!thumb) removal ??= f.keeper.removeType(MediaType.photo);
      };

      await f.keeper.reconcile();
      await removal;
      for (var i = 0; i < 50; i++) {
        if ((await kept.keptHashes()).contains(later.hash)) break;
        await pumpEventQueue();
      }

      expect(await kept.keptHashes(), {cached.hash, later.hash});
    },
  );

  test('a download of unknown size stops at the free-space floor', () async {
    await f.video(sized: false);
    f.store.unsized = true;
    // Room for 8 bytes above the 2 GiB floor; the object is larger.
    f.space = (free: 2 * keeperTestGib + 8, total: 10 * keeperTestGib);

    await f.keeper.reconcile();

    expect(await kept.keptHashes(), isEmpty);
    expect(f.keeper.current.hold, KeeperHold.lowStorage);
  });

  test('the poster partial of an item with no poster any more goes', () async {
    final item = await f.video();
    await (await kept.partialFile('${item.hash}.thumb')).writeAsBytes([1]);

    await f.keeper.reconcile();

    expect(await kept.partialHashes(), isEmpty);
  });
}
