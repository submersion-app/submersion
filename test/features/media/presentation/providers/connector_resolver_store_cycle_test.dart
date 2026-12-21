import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/services/accounts/account_credentials_store.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/accounts/adapters/immich_account_adapter.dart';
import 'package:submersion/core/services/accounts/connected_account.dart';
import 'package:submersion/core/services/media_store/media_store_attach_state.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/presentation/providers/connector_resolver_providers.dart';
import 'package:submersion/features/media/presentation/providers/immich_providers.dart';
import 'package:submersion/features/media/presentation/providers/lightroom_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_resolver_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/test_database.dart';
import '../../../../support/fake_keychain_storage.dart';

/// On a device attached to a media store, the store runtime watches the
/// resolver registry, the connector resolver among it. The connector
/// resolver asking that runtime for its cache was a provider reading one
/// that depends on it: every Immich tile, preview and upload then failed
/// with a CircularDependencyError before a request left the device.
void main() {
  final poster = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3]);
  final account = ConnectedAccount(
    id: 'im1',
    kind: AccountKind.immich,
    label: 'Immich',
    accountIdentifier: 'https://immich.example.com',
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
  );
  final video = MediaItem(
    id: 'm1',
    mediaType: MediaType.video,
    sourceType: MediaSourceType.serviceConnector,
    connectorAccountId: 'im1',
    remoteAssetId: 'asset1',
    takenAt: DateTime.utc(2026),
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
  );

  late ProviderContainer container;
  late _AttachState attachState;
  final asked = <Uri>[];

  setUp(() async {
    await setUpTestDatabase();
    asked.clear();
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final credentials = AccountCredentialsStore(storage: InMemoryKeychain());
    final adapter = ImmichAccountAdapter(
      credentials: credentials,
      httpClient: MockClient((request) async {
        asked.add(request.url);
        return http.Response.bytes(poster, 200);
      }),
    );
    await adapter.saveApiKey('im1', 'key');
    attachState = _AttachState();
    container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        lightroomAccountProvider.overrideWith((ref) async => null),
        immichAccountsProvider.overrideWith((ref) async => [account]),
        immichSignedInIdsProvider.overrideWith((ref) async => {'im1'}),
        immichAccountAdapterProvider.overrideWithValue(adapter),
        mediaStoreAttachStateProvider.overrideWithValue(attachState),
        // As on an attached device: the runtime is built over the registry.
        mediaStoreRuntimeProvider.overrideWith((ref) async {
          ref.watch(mediaSourceResolverRegistryProvider);
          return null;
        }),
      ],
    );
    addTearDown(container.dispose);
    await container.read(immichAccountsProvider.future);
    await container.read(immichSignedInIdsProvider.future);
    await container.read(mediaStoreRuntimeProvider.future);
  });

  tearDown(() async {
    await tearDownTestDatabase();
  });

  test('a tile thumbnail of an Immich video is fetched, not lost to a '
      'cycle through the store runtime', () async {
    final resolver = container.read(connectorMediaResolverProvider);

    final data = await resolver.resolveTileThumbnail(
      video,
      target: const Size(200, 200),
    );

    expect(data, isA<BytesData>());
    expect((data as BytesData).bytes, poster);
    expect(data.isPoster, isTrue);
    expect(asked.single.queryParameters['size'], 'thumbnail');
  });

  test('attached to a store, the tile is still fetched: the cache is '
      'opened here rather than asked of the runtime', () async {
    attachState.attached = 'store1';
    final resolver = container.read(connectorMediaResolverProvider);

    final data = await resolver.resolveTileThumbnail(
      video,
      target: const Size(200, 200),
    );

    // The cache was looked for through the attach state, not the runtime,
    // and a cache that would not open here cost only the caching.
    expect(attachState.asked, greaterThan(0));
    expect(data, isA<BytesData>());
    expect(asked, hasLength(1));
  });

  test('the preview the viewer and the uploads read is fetched too', () async {
    final resolver = container.read(connectorMediaResolverProvider);

    final data = await resolver.resolve(video);

    expect(data, isA<BytesData>());
    expect(asked.single.queryParameters['size'], 'preview');
  });
}

/// Says which store this device is attached to, and counts being asked.
class _AttachState extends MediaStoreAttachState {
  String? attached;
  var asked = 0;

  @override
  Future<String?> attachedStoreId() async {
    asked++;
    return attached;
  }
}
