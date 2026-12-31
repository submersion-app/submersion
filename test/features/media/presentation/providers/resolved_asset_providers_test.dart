import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/core/data/repositories/connected_accounts_repository.dart';
import 'package:submersion/core/database/app_sql_functions.dart';
import 'package:submersion/core/database/local_cache_database.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/features/media/data/repositories/local_asset_cache_repository.dart';
import 'package:submersion/features/media/data/services/asset_resolution_service.dart';
import 'package:submersion/features/media/data/services/photo_picker_service.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/presentation/providers/photo_picker_providers.dart';
import 'package:submersion/features/media/presentation/providers/resolved_asset_providers.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media_store/data/kept_copies_lookup.dart';
import 'package:submersion/features/media_store/presentation/providers/kept_copies_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';

@GenerateMocks([PhotoPickerService])
import '../../../../helpers/test_database.dart';
import 'resolved_asset_providers_test.mocks.dart';

/// A resolution can be cached and still be stale: the asset it points at may
/// have been deleted from the library since. These providers are the place
/// that notices (the bytes come back null) and must drop the cached mapping,
/// or every later load repeats the same dead lookup.
void main() {
  late LocalCacheDatabase db;
  late LocalAssetCacheRepository cache;
  late MockPhotoPickerService picker;

  const mediaId = 'media-1';
  const assetId = 'local-1';

  setUp(() async {
    db = LocalCacheDatabase(
      NativeDatabase.memory(setup: registerAppSqlFunctions),
    );
    cache = LocalAssetCacheRepository(database: db);
    picker = MockPhotoPickerService();

    when(picker.supportsGalleryBrowsing).thenReturn(true);
    // The cached mapping still verifies as loadable (size: 50 probe), so
    // resolution succeeds and the providers go on to load real bytes.
    when(
      picker.getThumbnail(assetId, size: 50),
    ).thenAnswer((_) async => Uint8List.fromList([1, 2, 3]));

    await cache.cacheResolution(
      mediaId: mediaId,
      localAssetId: assetId,
      method: 'original_id',
    );
  });

  tearDown(() => db.close());

  MediaItem item() => MediaItem(
    id: mediaId,
    platformAssetId: 'original-asset-id',
    originalFilename: 'IMG_001.jpg',
    mediaType: MediaType.photo,
    takenAt: DateTime(2025, 6, 15, 10, 30),
    width: 4000,
    height: 3000,
    createdAt: DateTime(2025, 6, 15),
    updatedAt: DateTime(2025, 6, 15),
  );

  ProviderContainer container() {
    final c = ProviderContainer(
      overrides: [
        localAssetCacheRepositoryProvider.overrideWithValue(cache),
        photoPickerServiceProvider.overrideWithValue(picker),
        assetResolutionServiceProvider.overrideWithValue(
          AssetResolutionService(
            cacheRepository: cache,
            photoPickerService: picker,
          ),
        ),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  test('resolvedThumbnailProvider clears the cached resolution when the '
      'thumbnail no longer loads', () async {
    when(picker.getThumbnail(assetId)).thenAnswer((_) async => null);

    final result = await container().read(
      resolvedThumbnailProvider(item()).future,
    );

    expect(result.isUnavailable, isTrue);
    expect(await cache.getCacheEntry(mediaId), isNull);
  });

  test('resolvedThumbnailProvider returns bytes and keeps the cached '
      'resolution when the thumbnail loads', () async {
    when(
      picker.getThumbnail(assetId),
    ).thenAnswer((_) async => Uint8List.fromList([9, 9, 9]));

    final result = await container().read(
      resolvedThumbnailProvider(item()).future,
    );

    expect(result.isAvailable, isTrue);
    expect(result.bytes, equals(Uint8List.fromList([9, 9, 9])));
    expect((await cache.getCacheEntry(mediaId))?.localAssetId, equals(assetId));
  });

  test('resolvedFullResolutionProvider clears the cached resolution when the '
      'full-size bytes no longer load', () async {
    when(picker.getFileBytes(assetId)).thenAnswer((_) async => null);

    final result = await container().read(
      resolvedFullResolutionProvider(item()).future,
    );

    expect(result.isUnavailable, isTrue);
    expect(await cache.getCacheEntry(mediaId), isNull);
  });

  test('resolvedFullResolutionProvider returns bytes when the asset '
      'loads', () async {
    when(
      picker.getFileBytes(assetId),
    ).thenAnswer((_) async => Uint8List.fromList([7, 7]));

    final result = await container().read(
      resolvedFullResolutionProvider(item()).future,
    );

    expect(result.isAvailable, isTrue);
    expect(result.bytes, equals(Uint8List.fromList([7, 7])));
  });

  test('linkedGalleryAssetsProvider counts the id a row resolves to on this '
      'device, not just its synced id', () async {
    // setUp cached media-1 -> local-1, so this device knows the row's photo
    // as 'local-1' while the synced row still says 'original-asset-id'.
    final ids = await container()
        .read(linkedGalleryAssetsProvider)
        .idsOnThisDevice([item()]);

    expect(ids, {'original-asset-id', 'local-1'});
  });

  test('linkedGalleryAssetsProvider knows which accounts are in the library '
      '(issue #6293)', () async {
    await setUpTestDatabase();
    addTearDown(tearDownTestDatabase);
    final taken = DateTime.utc(2025, 6, 15, 10, 30);
    final onServer = MediaItem(
      id: 'm1',
      sourceType: MediaSourceType.serviceConnector,
      connectorAccountId: 'immich1',
      remoteAssetId: 'a1',
      originalFilename: 'IMG_1.HEIC',
      mediaType: MediaType.photo,
      takenAt: taken,
      createdAt: taken,
      updatedAt: taken,
    );
    final linked = container().read(linkedGalleryAssetsProvider);
    Future<List<AssetInfo>> offered() => linked.withoutLinked(
      candidates: [
        AssetInfo(
          id: 'p1',
          type: AssetType.image,
          createDateTime: DateTime(2025, 6, 15, 10, 30),
          width: 4000,
          height: 3000,
          filename: 'IMG_1.HEIC',
        ),
      ],
      linked: [onServer],
    );

    expect(await offered(), hasLength(1));

    await ConnectedAccountsRepository().create(
      kind: AccountKind.immich,
      label: 'photos.example.com',
      id: 'immich1',
    );
    expect(await offered(), isEmpty);
  });

  test('galleryTitlesProvider reads nothing without access', () async {
    when(
      picker.currentPermission(),
    ).thenAnswer((_) async => PhotoPermissionStatus.notDetermined);

    expect(await container().read(galleryTitlesProvider).ofRow(item()), isNull);
    verifyNever(picker.getThumbnail(any, size: anyNamed('size')));
  });

  test('resolvedFilePathProvider plays a kept copy with no store attached '
      '(issue #5443)', () async {
    final dir = Directory.systemTemp.createTempSync('kept_5443_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final kept = File(p.join(dir.path, 'kept.mov'))..writeAsStringSync('movie');
    final c = ProviderContainer(
      overrides: [
        mediaStoreRuntimeProvider.overrideWith((ref) async => null),
        keptCopiesLookupProvider.overrideWithValue(
          KeptCopiesLookup.fixed(
            (item, {required thumbnail}) async => FileData(file: kept),
          ),
        ),
      ],
    );
    addTearDown(c.dispose);

    final path = await c.read(
      resolvedFilePathProvider(
        MediaItem(
          id: 'v1',
          mediaType: MediaType.video,
          contentHash: 'abc',
          remoteUploadedAt: DateTime(2026),
          takenAt: DateTime(2026),
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        ),
      ).future,
    );

    expect(path, kept.path);
  });
}
