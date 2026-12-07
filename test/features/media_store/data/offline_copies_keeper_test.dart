import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/core/services/media_store/media_object_store.dart';
import 'package:submersion/core/services/media_store/network_status_service.dart';
import 'package:submersion/core/services/media_store/offline_copies_policies.dart';
import 'package:submersion/core/services/media_store/resumable_download.dart';
import 'package:submersion/core/services/media_store/store_keys.dart';
import 'package:submersion/core/services/storage/device_storage_service.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media_store/data/kept_copy_failures_repository.dart';
import 'package:submersion/features/media_store/data/kept_copy_store.dart';
import 'package:submersion/features/media_store/data/media_cache_store.dart';
import 'package:submersion/features/media_store/data/offline_copies_keeper.dart';
import 'package:submersion/features/media_store/data/offline_copy_candidates.dart';
import 'package:submersion/features/media_store/domain/offline_copies_status.dart';

import '../../../helpers/in_memory_media_object_store.dart';
import '../../../helpers/test_database.dart';

const _gib = 1024 * 1024 * 1024;

/// A store that downloads in 4-byte pieces, as a ranged adapter does.
class _ResumableStore extends InMemoryMediaObjectStore
    implements ResumableDownloadStore {
  final downloads = <String>[];
  final starts = <int>[];
  int active = 0;
  int maxActive = 0;

  /// Runs before each piece; may throw, or cancel.
  FutureOr<void> Function(String key, int piece)? beforePiece;

  @override
  Future<void> getFileFrom(
    String key,
    File partial, {
    TransferProgressCallback? onProgress,
    bool Function()? isCancelled,
  }) async {
    final bytes = objects[key];
    if (bytes == null) {
      throw const MediaStoreException('nf', kind: MediaStoreErrorKind.notFound);
    }
    downloads.add(key);
    active++;
    maxActive = active > maxActive ? active : maxActive;
    try {
      var received = await partial.exists() ? await partial.length() : 0;
      starts.add(received);
      var piece = 0;
      while (received < bytes.length) {
        if (isCancelled?.call() ?? false) throw const DownloadCancelled();
        await beforePiece?.call(key, piece++);
        if (isCancelled?.call() ?? false) throw const DownloadCancelled();
        final end = received + 4 > bytes.length ? bytes.length : received + 4;
        await partial.writeAsBytes(
          bytes.sublist(received, end),
          mode: FileMode.append,
        );
        received = end;
        onProgress?.call(received, bytes.length);
        await Future<void>.delayed(Duration.zero);
      }
    } finally {
      active--;
    }
  }
}

class _FakeNetwork implements NetworkStatusService {
  NetworkKind kind = NetworkKind.unmetered;
  final controller = StreamController<NetworkKind>.broadcast();

  @override
  Future<NetworkKind> current() async => kind;

  @override
  Stream<NetworkKind> get changes => controller.stream;
}

class _CountingCandidates extends OfflineCopyCandidates {
  _CountingCandidates(AppDatabase db) : super(db: db);
  int passes = 0;

  @override
  Future<List<KeepCandidate>> wanted({
    required bool videos,
    required bool photos,
    required String storeId,
    required String deviceId,
  }) {
    passes++;
    return super.wanted(
      videos: videos,
      photos: photos,
      storeId: storeId,
      deviceId: deviceId,
    );
  }
}

class _Item {
  _Item(this.bytes) : hash = sha256.convert(bytes).toString();
  final List<int> bytes;
  final String hash;
}

void main() {
  late Directory temp;
  late AppDatabase db;
  late LocalCacheDatabase cacheDb;
  late KeptCopyStore kept;
  late KeptCopyFailuresRepository failures;
  late OfflineCopiesPolicies policies;
  late _FakeNetwork network;
  late _ResumableStore store;
  late MediaCacheStore cache;
  late _CountingCandidates candidates;
  late OfflineCopiesKeeper keeper;
  ({int free, int total})? space;
  late bool hasStore;
  late SharedPreferences prefs;
  var serial = 0;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('keeper_test');
    db = createTestDatabase();
    cacheDb = LocalCacheDatabase(NativeDatabase.memory());
    kept = KeptCopyStore(
      database: cacheDb,
      root: Directory(p.join(temp.path, 'media_kept')),
    );
    failures = KeptCopyFailuresRepository(database: cacheDb);
    SharedPreferences.setMockInitialValues({'media_keep_videos': true});
    prefs = await SharedPreferences.getInstance();
    policies = OfflineCopiesPolicies(prefs: prefs);
    network = _FakeNetwork();
    store = _ResumableStore();
    cache = MediaCacheStore(
      database: cacheDb,
      root: Directory(p.join(temp.path, 'media_cache')),
    );
    candidates = _CountingCandidates(db);
    space = (free: 100 * _gib, total: 200 * _gib);
    hasStore = true;
    keeper = OfflineCopiesKeeper(
      candidates: candidates,
      kept: kept,
      failures: failures,
      policies: policies,
      network: network,
      storage: DeviceStorageService(
        host: DeviceStorageHost.ffi,
        ffiSpace: (_) => space,
      ),
      runtime: () async => hasStore
          ? (store: store as MediaObjectStore, storeId: 'store-1', cache: cache)
          : null,
      deviceId: () async => 'me',
      prefs: prefs,
      clock: const Clock(),
    );
  });

  tearDown(() async {
    keeper.dispose();
    await db.close();
    await cacheDb.close();
    await temp.delete(recursive: true);
  });

  /// A video from another device, uploaded to the store.
  Future<_Item> video({
    String? id,
    int? takenAt,
    String? hash,
    bool thumb = false,
    String type = 'video',
  }) async {
    final n = serial++;
    final item = _Item(utf8.encode('$type $n with some bytes'));
    final h = hash ?? item.hash;
    final ext = type == 'video' ? 'mov' : 'jpg';
    store.objects[StoreKeys.objectKey(h, extension: ext)] = item.bytes;
    if (thumb) store.objects[StoreKeys.thumbKey(h)] = [9, 9, 9];
    await db
        .into(db.media)
        .insert(
          MediaCompanion.insert(
            id: id ?? 'm$n',
            filePath: '/m$n',
            fileType: Value(type),
            contentHash: Value(h),
            remoteUploadedAt: const Value(1000),
            remoteThumbUploadedAt: Value(thumb ? 1000 : null),
            originDeviceId: const Value('peer'),
            originalFilename: Value('clip$n.$ext'),
            takenAt: Value(takenAt ?? n),
            createdAt: 0,
            updatedAt: 0,
          ),
        );
    return item;
  }

  Future<File> source(List<int> bytes) async {
    final file = File(p.join(temp.path, 'src${serial++}'));
    return file.writeAsBytes(bytes);
  }

  test('both switches off holds and downloads nothing', () async {
    await policies.setKeepVideos(false);
    await video();

    await keeper.reconcile();

    expect(keeper.current.hold, KeeperHold.off);
    expect(store.downloads, isEmpty);
  });

  test('downloads newest first, one at a time, and keeps them', () async {
    final a = await video(takenAt: 1);
    final b = await video(takenAt: 3);
    final c = await video(takenAt: 2);

    await keeper.reconcile();

    expect(store.downloads, [
      for (final item in [b, c, a])
        StoreKeys.objectKey(item.hash, extension: 'mov'),
    ]);
    expect(store.maxActive, 1);
    expect(await kept.keptHashes(), {a.hash, b.hash, c.hash});
    final file = await kept.find(a.hash, thumb: false);
    expect(file!.path, endsWith('.mov'));
    expect(await file.readAsBytes(), a.bytes);
    expect(keeper.current.hold, KeeperHold.none);
    expect(keeper.current.running, isFalse);
  });

  test('a hash shared by two rows downloads once', () async {
    final item = await video();
    await video(hash: item.hash);

    await keeper.reconcile();

    expect(store.downloads, hasLength(1));
  });

  test('an item in the originals cache is promoted, not downloaded', () async {
    final item = await video();
    await cache.put(
      item.hash,
      MediaCacheKind.original,
      await source(item.bytes),
      extension: 'mov',
    );

    await keeper.reconcile();

    expect(store.downloads, isEmpty);
    expect(await kept.find(item.hash, thumb: false), isNotNull);
    expect(await cache.contains(item.hash, MediaCacheKind.original), isFalse);
  });

  test('the thumbnail is kept beside the copy', () async {
    final item = await video(thumb: true);

    await keeper.reconcile();

    final thumb = await kept.find(item.hash, thumb: true);
    expect(await thumb!.readAsBytes(), [9, 9, 9]);
  });

  test('mobile data waits for Wi-Fi unless allowed', () async {
    await video();
    network.kind = NetworkKind.cellular;

    await keeper.reconcile();

    expect(keeper.current.hold, KeeperHold.waitingForWifi);
    expect(store.downloads, isEmpty);

    await policies.setUseCellular(true);
    await keeper.reconcile();

    expect(store.downloads, hasLength(1));
  });

  test('no connection holds', () async {
    await video();
    network.kind = NetworkKind.offline;

    await keeper.reconcile();

    expect(keeper.current.hold, KeeperHold.offline);
    expect(store.downloads, isEmpty);
  });

  test('the free space floor is 2 GiB on a small volume', () async {
    await video();
    space = (free: 2 * _gib + 10, total: 16 * _gib);

    await keeper.reconcile();

    expect(keeper.current.hold, KeeperHold.lowStorage);
    expect(keeper.current.freeBytes, 2 * _gib + 10);
    expect(store.downloads, isEmpty);
  });

  test('the free space floor is 5% on a large volume', () async {
    await video();
    space = (free: 4 * _gib, total: 100 * _gib);

    await keeper.reconcile();

    expect(keeper.current.hold, KeeperHold.lowStorage);

    space = (free: 6 * _gib, total: 100 * _gib);
    await keeper.reconcile();

    expect(store.downloads, hasLength(1));
  });

  test('no store holds and removes nothing that can still play', () async {
    final item = await video();
    await kept.put(item.hash, await source(item.bytes), thumb: false);
    hasStore = false;

    await keeper.reconcile();

    expect(keeper.current.hold, KeeperHold.noStore);
    expect(await kept.keptHashes(), {item.hash});
    expect(store.getFileKeys, isEmpty);
  });

  test('a copy no longer wanted is removed at the end of the pass', () async {
    final gone = _Item([1, 2, 3]);
    await kept.put(gone.hash, await source(gone.bytes), thumb: false);
    await (await kept.partialFile('unwanted')).writeAsString('half');
    final item = await video();

    await keeper.reconcile();

    expect(await kept.keptHashes(), {item.hash});
    expect(await kept.partialHashes(), isEmpty);
  });

  test('a partial download is resumed from its length', () async {
    final item = await video();
    await (await kept.partialFile(
      '${item.hash}.o',
    )).writeAsBytes(item.bytes.sublist(0, 8));

    await keeper.reconcile();

    expect(store.starts, [8]);
    expect(
      await (await kept.find(item.hash, thumb: false))!.readAsBytes(),
      item.bytes,
    );
  });

  test('a full disk mid-write holds the pass and keeps the partial', () async {
    final item = await video();
    store.beforePiece = (key, piece) {
      if (piece == 1) {
        throw const FileSystemException(
          'write failed',
          'partial',
          OSError('No space left on device', 28),
        );
      }
    };

    await keeper.reconcile();

    expect(keeper.current.hold, KeeperHold.lowStorage);
    expect(await kept.partialHashes(), {'${item.hash}.o'});
    expect(await kept.keptHashes(), isEmpty);
    expect(await failures.find(item.hash), isNull);
  });

  test('a switch turned off mid-download drops the partial', () async {
    final item = await video();
    store.beforePiece = (key, piece) async {
      if (piece == 1) {
        await policies.setKeepVideos(false);
        keeper.cancelCurrent();
      }
    };

    await keeper.reconcile();

    expect(await kept.partialHashes(), isEmpty);
    expect(await kept.keptHashes(), isEmpty);
    expect(await failures.find(item.hash), isNull);
  });

  test('a reconcile asked for during a pass runs exactly one more', () async {
    await video();
    store.beforePiece = (key, piece) {
      if (piece == 0) {
        unawaited(keeper.reconcile());
        unawaited(keeper.reconcile());
      }
    };

    await keeper.reconcile();

    expect(candidates.passes, 2);
  });

  test('a missing object and a bad hash are recorded', () async {
    final missing = await video();
    store.objects.remove(StoreKeys.objectKey(missing.hash, extension: 'mov'));
    final bad = await video();
    store.objects[StoreKeys.objectKey(bad.hash, extension: 'mov')] = [1, 2];

    await keeper.reconcile();

    expect(
      (await failures.find(missing.hash))!.kind,
      KeptCopyErrorKind.notFound,
    );
    expect(
      (await failures.find(bad.hash))!.kind,
      KeptCopyErrorKind.hashMismatch,
    );
    expect(await kept.partialHashes(), isEmpty);
  });

  test('a failure waits out its backoff', () async {
    final item = await video();
    store.failNextWith = null;
    store.beforePiece = (key, piece) => throw const MediaStoreException(
      'boom',
      kind: MediaStoreErrorKind.transient,
    );

    await keeper.reconcile();
    store.beforePiece = null;
    await keeper.reconcile();

    expect((await failures.find(item.hash))!.attempts, 1);
    expect(await kept.keptHashes(), isEmpty);
  });

  test('a kept rendition is replaced by a newer one', () async {
    final item = _Item(utf8.encode('rendition bytes'));
    await kept.put(
      item.hash,
      await source([0]),
      thumb: false,
      extension: 'mp4',
      sourceVersion: 1000,
    );
    store.objects[StoreKeys.renditionKey(item.hash, ext: 'mp4')] = item.bytes;
    await db
        .into(db.media)
        .insert(
          MediaCompanion.insert(
            id: 'r',
            filePath: '/r',
            fileType: const Value('video'),
            contentHash: Value(item.hash),
            remoteCompressedUploadedAt: const Value(2000),
            originDeviceId: const Value('peer'),
            createdAt: 0,
            updatedAt: 0,
          ),
        );

    await keeper.reconcile();

    final file = await kept.find(
      item.hash,
      thumb: false,
      freshAfter: DateTime.fromMillisecondsSinceEpoch(2000),
    );
    expect(await file!.readAsBytes(), item.bytes);
  });

  test('removeType removes only that type', () async {
    final v = await video();
    final ph = await video(type: 'photo');
    await kept.put(v.hash, await source(v.bytes), thumb: false);
    await kept.put(ph.hash, await source(ph.bytes), thumb: false);

    await keeper.removeType(MediaType.video);

    expect(await kept.keptHashes(), {ph.hash});
  });

  test('removeType also removes copies no row names any more', () async {
    final ph = await video(type: 'photo');
    await kept.put(ph.hash, await source(ph.bytes), thumb: false);
    await kept.put('deleted-row', await source([1, 2, 3]), thumb: false);

    await keeper.removeType(MediaType.video);

    expect(await kept.keptHashes(), {ph.hash});
  });

  test(
    "removeType clears that type's failures and keeps the other's",
    () async {
      await policies.setKeepPhotos(true);
      final v = await video();
      final ph = await video(type: 'photo');
      for (final candidate in await candidates.wanted(
        videos: true,
        photos: true,
        storeId: 'store-1',
        deviceId: 'me',
      )) {
        await failures.record(candidate, KeptCopyErrorKind.notFound, 'x');
      }

      await keeper.removeType(MediaType.video);

      final left = await failures.watch().first;
      expect([for (final f in left) f.contentHash], [ph.hash]);
      expect(left.any((f) => f.contentHash == v.hash), isFalse);
    },
  );

  test('removeAll empties the pool and the failures', () async {
    final v = await video();
    await kept.put(v.hash, await source(v.bytes), thumb: false);
    await failures.record(
      (await candidates.wanted(
        videos: true,
        photos: false,
        storeId: 'store-1',
        deviceId: 'me',
      )).single,
      KeptCopyErrorKind.notFound,
      'x',
    );

    await keeper.removeAll();

    expect(await kept.keptHashes(), isEmpty);
    expect(await failures.watch().first, isEmpty);
  });

  test('status reports the file being downloaded', () async {
    await video();
    final seen = <OfflineCopiesStatus>[];
    final sub = keeper.status.listen(seen.add);
    addTearDown(sub.cancel);

    await keeper.reconcile();
    await pumpEventQueue();

    expect(seen.any((s) => s.running && s.currentName != null), isTrue);
    expect(seen.last.running, isFalse);
  });

  test('a missing thumbnail of a kept copy waits for Wi-Fi and is asked for '
      'once', () async {
    final item = await video(thumb: true);
    store.objects.remove(StoreKeys.thumbKey(item.hash));
    await kept.put(
      item.hash,
      await source(item.bytes),
      thumb: false,
      extension: 'mov',
    );
    network.kind = NetworkKind.cellular;

    await keeper.reconcile();

    expect(store.getFileKeys, isEmpty);

    network.kind = NetworkKind.unmetered;
    await keeper.reconcile();
    await keeper.reconcile();

    expect(
      store.getFileKeys.where((k) => k == StoreKeys.thumbKey(item.hash)),
      hasLength(1),
    );
  });

  test('a store runtime that never answers reads as no store', () async {
    await video();
    final never = Completer<KeeperRuntime?>();
    final stuck = OfflineCopiesKeeper(
      candidates: candidates,
      kept: kept,
      failures: failures,
      policies: policies,
      network: network,
      storage: DeviceStorageService(
        host: DeviceStorageHost.ffi,
        ffiSpace: (_) => space,
      ),
      runtime: () => never.future,
      deviceId: () async => 'me',
      prefs: prefs,
      runtimeTimeout: const Duration(milliseconds: 20),
    );
    addTearDown(stuck.dispose);

    await stuck.reconcile();

    expect(stuck.current.hold, KeeperHold.noStore);
  });

  test(
    'with no store nothing is removed, not even copies no row names',
    () async {
      final gone = _Item([4, 5, 6]);
      await kept.put(gone.hash, await source(gone.bytes), thumb: false);
      final item = await video();
      await kept.put(item.hash, await source(item.bytes), thumb: false);
      hasStore = false;

      await keeper.reconcile();

      expect(await kept.keptHashes(), {gone.hash, item.hash});
    },
  );

  test("a rendition's partial is never resumed as the original", () async {
    final item = await video();
    await (await kept.partialFile(
      '${item.hash}.r500',
    )).writeAsBytes([1, 2, 3, 4, 5, 6, 7, 8]);

    await keeper.reconcile();

    expect(store.starts, [0]);
    expect(
      await (await kept.find(item.hash, thumb: false))!.readAsBytes(),
      item.bytes,
    );
    expect(await kept.partialHashes(), isEmpty);
  });

  test('a thumbnail that failed on the network is tried again', () async {
    final item = await video(thumb: true);
    await kept.put(
      item.hash,
      await source(item.bytes),
      thumb: false,
      extension: 'mov',
    );
    store.failNextWith = const MediaStoreException(
      'timeout',
      kind: MediaStoreErrorKind.transient,
    );

    await keeper.reconcile();
    await keeper.reconcile();

    expect(await kept.find(item.hash, thumb: true), isNotNull);
  });

  test('an item already cached is kept with no connection', () async {
    final item = await video();
    await cache.put(
      item.hash,
      MediaCacheKind.original,
      await source(item.bytes),
      extension: 'mov',
    );
    network.kind = NetworkKind.offline;

    await keeper.reconcile();

    expect(await kept.keptHashes(), {item.hash});
    expect(store.downloads, isEmpty);
  });

  test('a copy whose row another store stamped stays kept', () async {
    final item = _Item(utf8.encode('from the old store'));
    await kept.put(item.hash, await source(item.bytes), thumb: false);
    await db
        .into(db.media)
        .insert(
          MediaCompanion.insert(
            id: 'old',
            filePath: '/old',
            fileType: const Value('video'),
            contentHash: Value(item.hash),
            remoteUploadedAt: const Value(1000),
            remoteStoreId: const Value('old-store'),
            originDeviceId: const Value('peer'),
            createdAt: 0,
            updatedAt: 0,
          ),
        );

    await keeper.reconcile();

    expect(await kept.keptHashes(), {item.hash});
  });

  test('a failed download is tried again when its wait is over', () async {
    final item = await video();
    store.beforePiece = (key, piece) => throw const MediaStoreException(
      'boom',
      kind: MediaStoreErrorKind.transient,
    );

    await keeper.reconcile();

    final failure = (await failures.find(item.hash))!;
    expect(keeper.scheduledRetryAt, failure.nextAttemptAt);
  });

  test('an offline promotion keeps the cached poster too', () async {
    final item = await video(thumb: true);
    await cache.put(
      item.hash,
      MediaCacheKind.original,
      await source(item.bytes),
      extension: 'mov',
    );
    await cache.put(
      item.hash,
      MediaCacheKind.thumb,
      await source([7, 7]),
      extension: 'jpg',
    );
    network.kind = NetworkKind.offline;

    await keeper.reconcile();

    final thumb = await kept.find(item.hash, thumb: true);
    expect(await thumb!.readAsBytes(), [7, 7]);
  });

  test('a store runtime that fails to build reads as no store', () async {
    await video();
    final failing = OfflineCopiesKeeper(
      candidates: candidates,
      kept: kept,
      failures: failures,
      policies: policies,
      network: network,
      storage: DeviceStorageService(
        host: DeviceStorageHost.ffi,
        ffiSpace: (_) => space,
      ),
      runtime: () => Future.error(StateError('credentials expired')),
      deviceId: () async => 'me',
      prefs: prefs,
    );
    addTearDown(failing.dispose);

    await failing.reconcile();

    expect(failing.current.hold, KeeperHold.noStore);
  });
}
