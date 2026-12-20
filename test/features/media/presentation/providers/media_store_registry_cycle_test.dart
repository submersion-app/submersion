import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/services/media_store/media_object_store.dart';
import 'package:submersion/features/media/data/resolvers/media_store_resolver.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/services/media_source_resolver.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/domain/value_objects/verify_result.dart';
import 'package:submersion/features/media/presentation/providers/media_resolver_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/test_database.dart';

class _Store extends Fake implements MediaObjectStore {}

class _StoreResolver extends Fake implements MediaStoreResolver {
  _StoreResolver(this.bytes);

  final Uint8List bytes;

  @override
  Future<MediaSourceData?> tryResolveRemote(
    MediaItem item, {
    required bool thumbnail,
  }) async => BytesData(bytes: bytes);
}

MediaItem _row({required String storeId}) => MediaItem(
  id: 'm1',
  mediaType: MediaType.photo,
  sourceType: MediaSourceType.mediaStore,
  contentHash: 'hash1',
  remoteUploadedAt: DateTime.utc(2026, 6, 1),
  remoteStoreId: storeId,
  takenAt: DateTime.utc(2026, 6, 1),
  createdAt: DateTime.utc(2026, 6, 1),
  updatedAt: DateTime.utc(2026, 6, 1),
);

/// On a device attached to a media store the runtime watches the resolver
/// registry (its upload pipeline resolves through it), so the registry's
/// own store resolver must reach the runtime without reading it: Riverpod
/// throws CircularDependencyError when a provider reads one that depends on
/// it, even from a closure called long after the build.
void main() {
  final bytes = Uint8List.fromList([1, 2, 3]);
  late ProviderContainer container;
  late Completer<void> runtimeBuilt;

  setUp(() async {
    await setUpTestDatabase();
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    runtimeBuilt = Completer<void>();
    container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        mediaStoreRuntimeProvider.overrideWith((ref) async {
          // What the real runtime does on an attached device.
          ref.watch(mediaSourceResolverRegistryProvider);
          await null;
          if (!runtimeBuilt.isCompleted) runtimeBuilt.complete();
          return MediaStoreRuntime(
            storeId: 'store1',
            store: _Store(),
            resolver: _StoreResolver(bytes),
          );
        }),
      ],
    );
    addTearDown(container.dispose);
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  Future<void> attach() async {
    await container.read(mediaStoreRuntimeProvider.future);
  }

  MediaSourceResolver storeResolver() => container
      .read(mediaSourceResolverRegistryProvider)
      .resolverFor(MediaSourceType.mediaStore);

  test('resolve serves the bytes from the attached store', () async {
    await attach();
    final data = await storeResolver().resolve(_row(storeId: 'store1'));
    expect(data, isA<BytesData>());
    expect((data as BytesData).bytes, bytes);
  });

  test(
    'verify reads a row stamped in the attached store as available',
    () async {
      await attach();
      expect(
        await storeResolver().verify(_row(storeId: 'store1')),
        VerifyResult.available,
      );
    },
  );

  test('verify reads a row stamped in another store as fromOtherDevice, '
      'so the attached store id is read', () async {
    await attach();
    expect(
      await storeResolver().verify(_row(storeId: 'store2')),
      VerifyResult.fromOtherDevice,
    );
  });

  test('a row resolved before the runtime exists builds it and recovers once '
      'it is ready', () async {
    final resolver = storeResolver();
    final early = await resolver.resolve(_row(storeId: 'store1'));
    expect(early, isA<UnavailableData>());
    expect((early as UnavailableData).kind, UnavailableKind.unauthenticated);

    // Nothing but the resolver above asked for the runtime.
    await runtimeBuilt.future.timeout(const Duration(seconds: 5));
    await pumpEventQueue();

    final later = await resolver.resolve(_row(storeId: 'store1'));
    expect(later, isA<BytesData>());
  });
}
