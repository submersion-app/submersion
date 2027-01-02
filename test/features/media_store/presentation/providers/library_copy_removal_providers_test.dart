import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/core/services/media_store/library_thumbnails_policy.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media_store/data/library_copy_removal.dart';
import 'package:submersion/features/media_store/data/library_full_copies_repository.dart';
import 'package:submersion/features/media_store/data/media_transfer_queue_repository.dart';
import 'package:submersion/features/media_store/domain/library_thumbnail_rule.dart';
import 'package:submersion/features/media_store/presentation/providers/library_copy_removal_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/library_thumbnails_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';

import '../../../../helpers/test_database.dart';

/// The count under the switch follows the switch, the library and the queue
/// (issue #5815).
void main() {
  late AppDatabase db;
  late LocalCacheDatabase cacheDb;
  late MediaTransferQueueRepository queue;
  late ProviderContainer container;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = await setUpTestDatabase();
    cacheDb = LocalCacheDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    queue = MediaTransferQueueRepository(database: cacheDb);
    container = ProviderContainer(
      overrides: [
        photoLibraryKindProvider.overrideWithValue(PhotoLibraryKind.apple),
        mediaAttachedStoreIdProvider.overrideWith((ref) async => 's1'),
        mediaStoreRuntimeProvider.overrideWith((ref) async => null),
        mediaTransferQueueRepositoryProvider.overrideWithValue(queue),
      ],
    );
  });
  tearDown(() async {
    container.dispose();
    await cacheDb.close();
    await tearDownTestDatabase();
  });

  Future<String> addCopy(String hash) async {
    final row = await MediaRepository().createMedia(
      MediaItem(
        id: '',
        mediaType: MediaType.photo,
        sourceType: MediaSourceType.platformGallery,
        platformAssetId: 'asset-$hash',
        takenAt: DateTime(2026),
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    );
    final me = await SyncRepository().getDeviceId();
    await (db.update(db.media)..where((m) => m.id.equals(row.id))).write(
      MediaCompanion(
        originDeviceId: Value(me),
        contentHash: Value(hash),
        contentSizeBytes: const Value(500),
        remoteStoreId: const Value('s1'),
        remoteUploadedAt: const Value(1000),
        remoteThumbUploadedAt: const Value(1000),
      ),
    );
    return row.id;
  }

  Future<void> until(bool Function(FullCopiesLeft? left) reached) async {
    final deadline = DateTime.now().add(const Duration(seconds: 5));
    while (!reached(container.read(libraryFullCopiesProvider))) {
      if (DateTime.now().isAfter(deadline)) {
        fail('stuck at ${container.read(libraryFullCopiesProvider)}');
      }
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  test('follows the switch, the queue and the stamps', () async {
    final id = await addCopy('one');
    await addCopy('two');
    container.listen(libraryFullCopiesProvider, (_, _) {});
    await until((left) => left != null && left.isEmpty);

    final policy = container.read(libraryThumbnailsPolicyProvider);
    await policy.set(PhotoLibraryKind.apple, true);
    await until((left) => left?.count == 2 && left?.bytes == 1000);

    final removal = container.read(libraryCopyRemovalProvider);
    await removal.start(container.read(libraryFullCopiesProvider)!.offer);
    await until((left) => left?.removing == 2);

    await LibraryFullCopiesRepository().clearCopyStamp(
      (await MediaRepository().getMediaById(id))!,
      original: true,
    );
    await until((left) => left?.count == 1);

    await removal.stop();
    await until((left) => left?.removing == 0);

    await policy.set(PhotoLibraryKind.apple, false);
    await until((left) => left?.count == 0);
  });

  // The rule reads the same before and after, so nothing but the setting
  // itself says that the offer on the page is out of date.
  test('the offer follows a switch set again elsewhere', () async {
    await addCopy('one');
    container.listen(libraryFullCopiesProvider, (_, _) {});
    await container
        .read(libraryThumbnailsPolicyProvider)
        .set(PhotoLibraryKind.apple, true);
    await until((left) => left?.count == 1);
    final before = container.read(libraryFullCopiesProvider)!.offer;
    expect(before.terms!.storeId, 's1');

    await db
        .into(db.settings)
        .insertOnConflictUpdate(
          const SettingsCompanion(
            key: Value(LibraryThumbnailsPolicy.appleKey),
            value: Value('true'),
            updatedAt: Value(1000),
          ),
        );
    await until(
      (left) =>
          left?.terms != null && left!.terms != before.terms && left.count == 1,
    );
    final removal = container.read(libraryCopyRemovalProvider);
    expect(await removal.start(before), isNull);
    expect(
      await removal.start(container.read(libraryFullCopiesProvider)!.offer),
      1,
    );
  });

  // What a removal asks before it deletes. This device only ever reads the
  // switch as on.
  test('turning the switch off and on elsewhere ends the agreement', () async {
    await addCopy('one');
    final agreedAt = container.read(removalAgreementProvider);
    await container
        .read(libraryThumbnailsPolicyProvider)
        .set(PhotoLibraryKind.apple, true);
    expect(await agreedAt('s1'), isNull);
    final removal = container.read(libraryCopyRemovalProvider);
    expect(await removal.start((await removal.left()).offer), 1);
    expect(await agreedAt('s1'), isNotNull);
    expect(await agreedAt('s2'), isNull);

    await db
        .into(db.settings)
        .insertOnConflictUpdate(
          const SettingsCompanion(
            key: Value(LibraryThumbnailsPolicy.appleKey),
            value: Value('true'),
            updatedAt: Value(1000),
          ),
        );
    expect(await agreedAt('s1'), isNull);
  });
}
