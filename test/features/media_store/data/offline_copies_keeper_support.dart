import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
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
import 'package:submersion/features/media_store/data/kept_copy_failures_repository.dart';
import 'package:submersion/features/media_store/data/kept_copy_store.dart';
import 'package:submersion/features/media_store/data/media_cache_store.dart';
import 'package:submersion/features/media_store/data/offline_copies_keeper.dart';
import 'package:submersion/features/media_store/data/offline_copy_candidates.dart';

import '../../../helpers/in_memory_media_object_store.dart';
import '../../../helpers/test_database.dart';

const keeperTestGib = 1024 * 1024 * 1024;

/// A store that downloads in 4-byte pieces, as a ranged adapter does.
class ResumableTestStore extends InMemoryMediaObjectStore
    implements ResumableDownloadStore {
  final downloads = <String>[];
  final starts = <int>[];
  int active = 0;
  int maxActive = 0;

  /// Runs before each piece; may throw, or cancel.
  FutureOr<void> Function(String key, int piece)? beforePiece;

  /// How many times the store was asked an object's size.
  int heads = 0;

  /// The store answers a HEAD with no size, as some servers do.
  bool unsized = false;

  @override
  Future<StoreObjectInfo?> head(String key) async {
    heads++;
    final info = await super.head(key);
    if (!unsized || info == null) return info;
    return StoreObjectInfo(key: info.key, lastModified: info.lastModified);
  }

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

class FakeNetwork implements NetworkStatusService {
  NetworkKind kind = NetworkKind.unmetered;
  final controller = StreamController<NetworkKind>.broadcast();

  @override
  Future<NetworkKind> current() async => kind;

  @override
  Stream<NetworkKind> get changes => controller.stream;
}

/// Switches held in memory, so a test can turn one off mid-pass.
class SwitchPolicies extends OfflineCopiesPolicies {
  SwitchPolicies({this.videos = true, this.photos = false});

  bool videos;
  bool photos;

  /// The storage limit in bytes, or null for none.
  int? limit;

  @override
  Future<int?> limitBytes() async => limit;

  @override
  Future<bool> keepVideos() async => videos;

  @override
  Future<bool> keepPhotos() async => photos;

  @override
  Future<bool> useCellular() async => false;
}

/// A media item's bytes and their hash.
class KeeperTestItem {
  KeeperTestItem(this.bytes) : hash = sha256.convert(bytes).toString();
  final List<int> bytes;
  final String hash;
}

/// A keeper over an in-memory library, cache database and store.
class KeeperFixture {
  late Directory temp;
  late AppDatabase db;
  late LocalCacheDatabase cacheDb;
  late KeptCopyStore kept;
  late KeptCopyFailuresRepository failures;
  late SwitchPolicies policies;
  late FakeNetwork network;
  late ResumableTestStore store;
  late MediaCacheStore cache;
  late OfflineCopiesKeeper keeper;
  late SharedPreferences prefs;
  var _serial = 0;

  /// The store is attached and reachable.
  bool hasStore = true;

  /// What the kept volume reports.
  ({int free, int total}) space = (
    free: 100 * keeperTestGib,
    total: 200 * keeperTestGib,
  );

  /// [keptStore] builds the pool, for a test that hooks its writes.
  Future<void> setUp({
    KeptCopyStore Function(LocalCacheDatabase db, Directory root)? keptStore,
    Future<KeeperRuntime?> Function()? runtime,
    Duration previewTimeout = const Duration(seconds: 5),
    int posterAllowance = 3,
  }) async {
    temp = await Directory.systemTemp.createTemp('keeper_fixture');
    db = createTestDatabase();
    cacheDb = LocalCacheDatabase(NativeDatabase.memory());
    final root = Directory(p.join(temp.path, 'media_kept'));
    kept =
        keptStore?.call(cacheDb, root) ??
        KeptCopyStore(database: cacheDb, root: root);
    failures = KeptCopyFailuresRepository(database: cacheDb);
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    policies = SwitchPolicies();
    network = FakeNetwork();
    store = ResumableTestStore();
    cache = MediaCacheStore(
      database: cacheDb,
      root: Directory(p.join(temp.path, 'media_cache')),
    );
    keeper = OfflineCopiesKeeper(
      candidates: OfflineCopyCandidates(db: db),
      kept: kept,
      failures: failures,
      policies: policies,
      network: network,
      storage: DeviceStorageService(
        host: DeviceStorageHost.ffi,
        ffiSpace: (_) => space,
      ),
      runtime:
          runtime ??
          () async => hasStore
              ? (
                  store: store as MediaObjectStore,
                  storeId: 'store-1',
                  cache: cache,
                )
              : null,
      previewTimeout: previewTimeout,
      posterAllowance: posterAllowance,
      deviceId: () async => 'me',
      prefs: prefs,
    );
  }

  Future<void> tearDown() async {
    keeper.dispose();
    await db.close();
    await cacheDb.close();
    await temp.delete(recursive: true);
  }

  /// A video (or [type]) from another device, uploaded to the store as an
  /// original, or as a rendition only when [rendition] is set.
  /// [sized] records the object's size on the row, as an upload does.
  Future<KeeperTestItem> video({
    bool thumb = false,
    String type = 'video',
    bool rendition = false,
    int? takenAt,
    bool sized = true,
    int? size,
  }) async {
    final n = _serial++;
    final item = KeeperTestItem(utf8.encode('$type $n with some bytes'));
    final ext = type == 'video' ? 'mov' : 'jpg';
    final key = rendition
        ? StoreKeys.renditionKey(
            item.hash,
            ext: StoreKeys.renditionExtension(isVideo: type == 'video'),
          )
        : StoreKeys.objectKey(item.hash, extension: ext);
    store.objects[key] = item.bytes;
    if (thumb) store.objects[StoreKeys.thumbKey(item.hash)] = [9, 9, 9];
    await db
        .into(db.media)
        .insert(
          MediaCompanion.insert(
            id: 'm$n',
            filePath: '/m$n',
            fileType: Value(type),
            contentHash: Value(item.hash),
            remoteUploadedAt: Value(rendition ? null : 1000),
            remoteCompressedUploadedAt: Value(rendition ? 1000 : null),
            remoteThumbUploadedAt: Value(thumb ? 1000 : null),
            originDeviceId: const Value('peer'),
            originalFilename: Value('clip$n.$ext'),
            contentSizeBytes: Value(
              !rendition && sized ? size ?? item.bytes.length : null,
            ),
            compressedSizeBytes: Value(
              rendition && sized ? size ?? item.bytes.length : null,
            ),
            takenAt: Value(takenAt ?? n),
            createdAt: 0,
            updatedAt: 0,
          ),
        );
    return item;
  }

  Future<File> source(List<int> bytes) async {
    final file = File(p.join(temp.path, 'src${_serial++}'));
    return file.writeAsBytes(bytes);
  }
}
