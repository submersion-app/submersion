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
import 'package:submersion/features/media_store/data/media_transfer_queue_repository.dart';
import 'package:submersion/features/media_store/data/removal_consent.dart';
import 'package:submersion/features/media_store/domain/library_thumbnail_rule.dart';
import 'package:submersion/features/media_store/presentation/providers/library_thumbnails_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';

import '../../../../helpers/test_database.dart';

/// Which full copies with no record the storage check may remove on its own:
/// only ones the user agreed to remove (issue #5815).
void main() {
  late AppDatabase db;
  late LocalCacheDatabase cacheDb;
  late MediaTransferQueueRepository queue;
  late ProviderContainer container;
  final switchedOn = DateTime(2026, 7, 1);
  final agreed = DateTime(2026, 7, 2);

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
        mediaTransferQueueRepositoryProvider.overrideWithValue(queue),
      ],
    );
    final row = await MediaRepository().createMedia(
      MediaItem(
        id: '',
        mediaType: MediaType.photo,
        sourceType: MediaSourceType.platformGallery,
        platformAssetId: 'asset-1',
        takenAt: DateTime(2026),
        createdAt: DateTime(2026),
        updatedAt: DateTime(2026),
      ),
    );
    // Its thumbnail is on record, and its full copy never was: the app
    // stopped after the upload and before the record of it.
    await (db.update(db.media)..where((m) => m.id.equals(row.id))).write(
      MediaCompanion(
        originDeviceId: Value(await SyncRepository().getDeviceId()),
        contentHash: const Value('aabb'),
        remoteStoreId: const Value('s1'),
        remoteThumbUploadedAt: const Value(1000),
      ),
    );
  });
  tearDown(() async {
    container.dispose();
    await cacheDb.close();
    await tearDownTestDatabase();
  });

  /// Turns the switch on at [at], as this or another device would.
  Future<void> switchOn(DateTime at) => db
      .into(db.settings)
      .insertOnConflictUpdate(
        SettingsCompanion(
          key: const Value(LibraryThumbnailsPolicy.appleKey),
          value: const Value('true'),
          updatedAt: Value(at.millisecondsSinceEpoch),
        ),
      );

  /// Whether a copy that arrived at [modified] is queued for removal.
  Future<bool> queues({required DateTime modified}) async {
    await container.read(leftoverCopyQueueProvider)('s1', (
      contentHash: 'aabb',
      keys: const ['smv1/objects/aa/aabb.jpg'],
      modified: modified,
    ));
    return (await queue.allForTesting()).isNotEmpty;
  }

  test('a copy there when the user agreed is queued', () async {
    await switchOn(switchedOn);
    await RemovalConsent().grant('s1', agreed, switchedAt: switchedOn);
    expect(await queues(modified: DateTime(2026, 6)), isTrue);
  });

  test('turning the switch on is no agreement', () async {
    await switchOn(switchedOn);
    expect(await queues(modified: DateTime(2026, 6)), isFalse);
  });

  test('an agreement for another store does not count', () async {
    await switchOn(switchedOn);
    await RemovalConsent().grant('s2', agreed, switchedAt: switchedOn);
    expect(await queues(modified: DateTime(2026, 6)), isFalse);
  });

  test('a copy sent since the agreement stays', () async {
    await switchOn(switchedOn);
    await RemovalConsent().grant('s1', agreed, switchedAt: switchedOn);
    expect(await queues(modified: DateTime(2026, 7, 3)), isFalse);
  });

  test('a switch turned off and on elsewhere since asks anew', () async {
    await RemovalConsent().grant('s1', agreed, switchedAt: switchedOn);
    await switchOn(agreed.add(const Duration(days: 1)));
    expect(await queues(modified: DateTime(2026, 6)), isFalse);
  });

  test('so does one turned off and on by a device with a slow clock', () async {
    await RemovalConsent().grant('s1', agreed, switchedAt: switchedOn);
    await switchOn(switchedOn.subtract(const Duration(days: 1)));
    expect(await queues(modified: DateTime(2026, 6)), isFalse);
  });
}
