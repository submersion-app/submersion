import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/local_cache_database_service.dart';
import 'package:submersion/core/services/media_store/library_thumbnails_policy.dart';
import 'package:submersion/core/services/media_store/media_store_attach_state.dart';
import 'package:submersion/core/services/media_store/network_status_service.dart';
import 'package:submersion/core/services/media_store/store_keys.dart';
import 'package:submersion/core/services/storage/cache_location.dart';
import 'package:submersion/core/services/storage/gc/storage_gc_store.dart';
import 'package:submersion/core/services/sync/sync_coordinator.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/services/library_photo_check.dart';
import 'package:submersion/features/media/data/services/media_source_resolver_registry.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/presentation/providers/media_resolver_providers.dart';
import 'package:submersion/features/media_store/data/media_transfer_queue_repository.dart';
import 'package:submersion/features/media_store/data/pdf_thumb_refresh_sweep.dart';
import 'package:submersion/features/media_store/data/removal_consent.dart';
import 'package:submersion/features/media_store/domain/library_thumbnail_rule.dart';
import 'package:submersion/features/media_store/presentation/providers/library_thumbnails_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';
import 'package:submersion/features/settings/data/repositories/app_settings_repository.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/providers/sync_providers.dart';

import '../../helpers/fake_path_provider.dart';
import '../../helpers/in_memory_media_object_store.dart';
import '../../helpers/temp_dir.dart';
import '../../helpers/test_database.dart';

/// Offline until the test says otherwise; [asked] counts the checks.
class _Network implements NetworkStatusService {
  NetworkKind kind = NetworkKind.offline;
  int asked = 0;

  @override
  Future<NetworkKind> current() async {
    asked++;
    return kind;
  }

  @override
  Stream<NetworkKind> get changes => const Stream.empty();
}

/// Finds every photo in the library.
class _PhotoCheck implements LibraryPhotoCheck {
  _PhotoCheck(this.whileChecking);

  final Future<void> Function()? whileChecking;

  @override
  Future<LibraryPresence> check(
    MediaItem item,
    LibraryThumbnailRule rule,
  ) async {
    await whileChecking?.call();
    return LibraryPresence.present;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

class _PathProvider extends PathProviderPlatform {
  _PathProvider(this.path);

  final String path;

  @override
  Future<String?> getTemporaryPath() async => path;

  @override
  Future<String?> getApplicationSupportPath() async => path;

  @override
  Future<String?> getApplicationCachePath() async => path;
}

/// The runtime wires the removal of full copies to its worker (issue #5815):
/// the removal's own rules are covered by the processor's tests.
void main() {
  late LocalCacheDatabase cacheDb;
  late Directory root;
  late InMemoryMediaObjectStore store;
  late SharedPreferences prefs;
  late _Network network;
  final original = StoreKeys.objectKey('aabb', extension: 'jpg');

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      MediaStoreAttachState.storeIdKey: 'store-1',
      PdfThumbRefreshSweep.doneFlagKey: true,
    });
    prefs = await SharedPreferences.getInstance();
    await setUpTestDatabase();
    cacheDb = LocalCacheDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    LocalCacheDatabaseService.instance.setTestDatabase(cacheDb);
    root = await Directory.systemTemp.createTemp('runtime_removal');
    useFakePathProvider(_PathProvider(root.path));
    resetCacheLocationForTesting();
    network = _Network();
    store = InMemoryMediaObjectStore();
    store.objects['smv1/store.json'] = utf8.encode(
      jsonEncode({'storeId': 'store-1', 'formatVersion': 1, 'createdAt': ''}),
    );
  });

  tearDown(() async {
    LocalCacheDatabaseService.instance.resetForTesting();
    resetCacheLocationForTesting();
    await cacheDb.close();
    await deleteTempDir(root);
    await tearDownTestDatabase();
  });

  /// Queues the removal of one of this device's photos and runs it through
  /// the runtime of a device with the photo library [library]. Returns the
  /// photo's id. Without [agreed], the user's yes was for an earlier change
  /// of the switch. Returns too when the removal was put off.
  Future<String> remove({
    required PhotoLibraryKind? library,
    bool agreed = true,
    Future<void> Function()? whileChecking,
  }) async {
    final photo = await MediaRepository().createMedia(
      MediaItem(
        id: '',
        mediaType: MediaType.photo,
        sourceType: MediaSourceType.platformGallery,
        platformAssetId: 'asset-1',
        originalFilename: 'reef.jpg',
        takenAt: DateTime(2026),
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    );
    final db = DatabaseService.instance.database;
    await (db.update(db.media)..where((m) => m.id.equals(photo.id))).write(
      MediaCompanion(
        originDeviceId: Value(await SyncRepository().getDeviceId()),
        contentHash: const Value('aabb'),
        remoteStoreId: const Value('store-1'),
        remoteUploadedAt: const Value(1000),
        remoteThumbUploadedAt: const Value(1000),
      ),
    );
    store.objects[original] = [1, 2, 3];
    store.objects[StoreKeys.thumbKey('aabb')] = [1];
    await LibraryThumbnailsPolicy().set(PhotoLibraryKind.apple, true);
    final switchedAt = await AppSettingsRepository().getSettingChangedAt(
      LibraryThumbnailsPolicy.appleKey,
    );
    await RemovalConsent().grant(
      'store-1',
      DateTime.now(),
      switchedAt: agreed ? switchedAt! : DateTime(2026),
    );
    final queue = MediaTransferQueueRepository();
    await queue.enqueueRemovals([(mediaId: photo.id, contentHash: 'aabb')]);

    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        cloudStorageProviderProvider.overrideWithValue(null),
        photoLibraryKindProvider.overrideWithValue(library),
        libraryPhotoCheckProvider.overrideWithValue(_PhotoCheck(whileChecking)),
        networkStatusServiceProvider.overrideWithValue(network),
        // The real one is rebuilt, and the runtime with it, once the
        // connected accounts have loaded.
        mediaSourceResolverRegistryProvider.overrideWithValue(
          MediaSourceResolverRegistry({}),
        ),
        attachedMediaObjectStoreProvider.overrideWith((ref) async => store),
      ],
    );
    addTearDown(container.dispose);
    final runtime = await container.read(mediaStoreRuntimeProvider.future);

    // The runtime's own drain stops at the offline check, so the one that
    // runs the removal is awaited here and none outlives the test.
    final deadline = DateTime.now().add(const Duration(seconds: 10));
    while (network.asked == 0 ||
        (await queue.allForTesting()).any(
          (r) => r.state == 'pending' && r.nextAttemptAt == null,
        )) {
      if (DateTime.now().isAfter(deadline)) {
        fail('stuck at ${(await queue.allForTesting()).single}');
      }
      if (network.asked > 0) {
        network.kind = NetworkKind.unmetered;
        await runtime!.worker!.drain();
      }
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    return photo.id;
  }

  test('a device with a photo library removes the copy', () async {
    final id = await remove(library: PhotoLibraryKind.apple);

    expect(
      (await MediaTransferQueueRepository().allForTesting()).single.state,
      'done',
    );
    expect(store.objects.keys, isNot(contains(original)));
    expect(store.objects.keys, contains(StoreKeys.thumbKey('aabb')));
    final photo = await MediaRepository().getMediaById(id);
    expect(photo!.remoteUploadedAt, isNull);
    expect(photo.remoteThumbUploadedAt, isNotNull);
  });

  test('not once the switch was changed since the user agreed', () async {
    final id = await remove(library: PhotoLibraryKind.apple, agreed: false);

    expect(await MediaTransferQueueRepository().allForTesting(), isEmpty);
    expect(store.objects.keys, contains(original));
    expect(
      (await MediaRepository().getMediaById(id))!.remoteUploadedAt,
      isNotNull,
    );
  });

  for (final (what, happens) in [
    ('a sync', () => SyncCoordinator.run(() async {})),
    (
      'a restore',
      () async => StorageGcStore.markRestored(
        await SharedPreferences.getInstance(),
        DateTime.now(),
      ),
    ),
    (
      'another store',
      () => MediaStoreAttachState().setAttached(
        'store-2',
        providerType: CloudProviderType.s3,
      ),
    ),
  ]) {
    test('not after $what during the library check', () async {
      addTearDown(SyncCoordinator.reset);
      final id = await remove(
        library: PhotoLibraryKind.apple,
        whileChecking: happens,
      );

      final row = (await MediaTransferQueueRepository().allForTesting()).single;
      expect(row.state, 'pending');
      expect(row.attempts, 0);
      expect(store.objects.keys, contains(original));
      expect(
        (await MediaRepository().getMediaById(id))!.remoteUploadedAt,
        isNotNull,
      );
    });
  }

  test('a device without one never does', () async {
    final id = await remove(library: null);

    expect(
      (await MediaTransferQueueRepository().allForTesting()).single.state,
      'failed',
    );
    expect(store.objects.keys, contains(original));
    expect(
      (await MediaRepository().getMediaById(id))!.remoteUploadedAt,
      isNotNull,
    );
  });
}
