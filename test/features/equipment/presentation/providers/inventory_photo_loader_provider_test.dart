import 'dart:async';
import 'dart:ui' show Size;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/data/repositories/gear_photo_repository.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/providers/equipment_report_providers.dart';
import 'package:submersion/features/equipment/presentation/providers/gear_photo_providers.dart';
import 'package:submersion/features/media/data/resolvers/media_store_resolver.dart';
import 'package:submersion/features/media/data/services/media_source_resolver_registry.dart';
import 'package:submersion/features/media/data/services/network_credentials_service.dart';
import 'package:submersion/features/media/data/services/network_url_resolver.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/services/media_source_resolver.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/domain/value_objects/verify_result.dart';
import 'package:submersion/features/media/presentation/providers/media_resolver_providers.dart';
import 'package:submersion/features/media/presentation/providers/url_tab_providers.dart';
import 'package:submersion/core/services/media_store/media_object_store.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/media_sweep_providers.dart';

final _photo = MediaItem(
  id: 'p1',
  equipmentId: 'reg',
  mediaType: MediaType.photo,
  sourceType: MediaSourceType.localFile,
  filePath: p.join('elsewhere', 'p1.jpg'),
  takenAt: DateTime(2026),
  createdAt: DateTime(2026),
  updatedAt: DateTime(2026),
);

class _Photos implements GearPhotoRepository {
  @override
  Future<List<MediaItem>> identificationPhotos(String equipmentId) async => [
    _photo,
  ];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A photo taken on another device: nothing here can read it.
class _NotHere implements MediaSourceResolver {
  @override
  MediaSourceType get sourceType => MediaSourceType.localFile;

  @override
  bool canResolveOnThisDevice(MediaItem item) => false;

  @override
  Future<MediaSourceData> resolve(MediaItem item) async =>
      const UnavailableData(kind: UnavailableKind.fromOtherDevice);

  @override
  Future<MediaSourceData> resolveThumbnail(
    MediaItem item, {
    required Size target,
  }) => resolve(item);

  @override
  Future<VerifyResult> verify(MediaItem item) async => VerifyResult.notFound;
}

class _Store implements MediaStoreResolver {
  final asked = <({String id, bool thumbnail})>[];

  @override
  Future<MediaSourceData?> tryResolveRemote(
    MediaItem item, {
    required bool thumbnail,
  }) async {
    asked.add((id: item.id, thumbnail: thumbnail));
    return null;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _NoCredentials implements NetworkCredentialsService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ObjectStore implements MediaObjectStore {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('a rebuilt provider leaves the loader it handed out working', () async {
    final store = _Store();
    final container = ProviderContainer(
      overrides: [
        gearPhotoRepositoryProvider.overrideWithValue(_Photos()),
        mediaSourceResolverRegistryProvider.overrideWithValue(
          MediaSourceResolverRegistry({MediaSourceType.localFile: _NotHere()}),
        ),
        networkUrlResolverProvider.overrideWithValue(
          NetworkUrlResolver(
            client: MockClient((_) async => http.Response('', 404)),
            credentials: _NoCredentials(),
          ),
        ),
        mediaStoreRuntimeProvider.overrideWith(
          (ref) async => MediaStoreRuntime(
            storeId: 's',
            store: _ObjectStore(),
            resolver: store,
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    final loader = container.read(inventoryPhotoLoaderProvider);
    // Something it depends on changes mid-export (a store reconnect).
    container.invalidate(inventoryPhotoLoaderProvider);
    container.read(inventoryPhotoLoaderProvider);

    await loader.load(const [
      EquipmentItem(id: 'reg', name: 'reg', type: EquipmentType.regulator),
    ]);

    // The original, not the store's 512 px thumb.
    expect(store.asked, [(id: 'p1', thumbnail: false)]);
  });

  test('a store that never starts is waited for only so long', () async {
    final container = ProviderContainer(
      overrides: [
        gearPhotoRepositoryProvider.overrideWithValue(_Photos()),
        mediaSourceResolverRegistryProvider.overrideWithValue(
          MediaSourceResolverRegistry({MediaSourceType.localFile: _NotHere()}),
        ),
        networkUrlResolverProvider.overrideWithValue(
          NetworkUrlResolver(
            client: MockClient((_) async => http.Response('', 404)),
            credentials: _NoCredentials(),
          ),
        ),
        // A runtime whose build keeps failing and retrying never answers.
        mediaStoreRuntimeProvider.overrideWith(
          (ref) => Completer<MediaStoreRuntime?>().future,
        ),
        mediaStoreRuntimeWaitProvider.overrideWithValue(
          const Duration(milliseconds: 10),
        ),
      ],
    );
    addTearDown(container.dispose);

    final photos = await container
        .read(inventoryPhotoLoaderProvider)
        .load(const [
          EquipmentItem(id: 'reg', name: 'reg', type: EquipmentType.regulator),
        ])
        .timeout(const Duration(seconds: 5));

    expect(photos['reg']!.photos.single.isAvailable, isFalse);
  });
}
