import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/services/accounts/account_credentials_store.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/accounts/adapters/immich_account_adapter.dart';
import 'package:submersion/core/services/accounts/connected_account.dart';
import 'package:submersion/core/services/lightroom/adobe_ims_auth_manager.dart';
import 'package:submersion/core/services/lightroom/lightroom_api_client.dart';
import 'package:submersion/core/services/media_store/media_store_attach_state.dart';
import 'package:submersion/features/media/data/resolvers/connector_media_resolver.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/presentation/providers/connector_resolver_providers.dart';
import 'package:submersion/features/media/presentation/providers/immich_providers.dart';
import 'package:submersion/features/media/presentation/providers/lightroom_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../support/fake_keychain_storage.dart';

/// Issue #6292: the resolver outlives the provider build that made it. An
/// upload in flight, or a tile still loading, goes on using the one it was
/// handed after an account refresh has built another, and every closure that
/// went back to the provider's ref then threw "Cannot use the Ref ... after
/// it has been disposed", which read as a failed download.
void main() {
  final poster = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3]);

  ConnectedAccount account(String id, AccountKind kind, String identifier) =>
      ConnectedAccount(
        id: id,
        kind: kind,
        label: id,
        accountIdentifier: identifier,
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      );

  MediaItem photo(String accountId) => MediaItem(
    id: 'm-$accountId',
    mediaType: MediaType.photo,
    sourceType: MediaSourceType.serviceConnector,
    connectorAccountId: accountId,
    remoteAssetId: 'asset1',
    takenAt: DateTime.utc(2026),
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
  );

  late ProviderContainer container;
  late _AttachState attachState;
  late _Lightroom lightroom;
  late List<ConnectedAccount> immichAccounts;
  Completer<void>? signedInHold;

  setUp(() async {
    signedInHold = null;
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final adapter = ImmichAccountAdapter(
      credentials: AccountCredentialsStore(storage: InMemoryKeychain()),
      httpClient: MockClient((_) async => http.Response.bytes(poster, 200)),
    );
    await adapter.saveApiKey('im1', 'key');
    attachState = _AttachState();
    lightroom = _Lightroom(poster);
    immichAccounts = [
      account('im1', AccountKind.immich, 'https://immich.example.com'),
    ];
    container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        lightroomAccountProvider.overrideWith(
          (ref) async => account('lr1', AccountKind.adobeLightroom, 'cat1'),
        ),
        lightroomApiClientProvider.overrideWithValue(lightroom),
        immichAccountsProvider.overrideWith((ref) async => immichAccounts),
        immichSignedInIdsProvider.overrideWith((ref) async {
          await signedInHold?.future;
          return {'im1'};
        }),
        immichAccountAdapterProvider.overrideWithValue(adapter),
        mediaStoreAttachStateProvider.overrideWithValue(attachState),
      ],
    );
    addTearDown(container.dispose);
    await container.read(lightroomAccountProvider.future);
    await container.read(immichAccountsProvider.future);
    await container.read(immichSignedInIdsProvider.future);
  });

  /// The resolver an upload holds, and an account refresh that has since
  /// built another in its place.
  Future<ConnectorMediaResolver> supersededResolver() async {
    final sub = container.listen(connectorMediaResolverProvider, (_, _) {});
    addTearDown(sub.close);
    final held = sub.read();
    immichAccounts = [
      ...immichAccounts,
      account('im2', AccountKind.immich, 'https://other.example.com'),
    ];
    container.invalidate(immichAccountsProvider);
    await container.read(immichAccountsProvider.future);
    await container.pump();
    expect(
      sub.read(),
      isNot(same(held)),
      reason: 'the refresh must have built a new resolver',
    );
    return held;
  }

  test(
    'an Immich photo is still fetched once the accounts refreshed',
    () async {
      final held = await supersededResolver();

      final data = await held.resolve(photo('im1'));

      expect(data, isA<BytesData>());
      expect((data as BytesData).bytes, poster);
    },
  );

  test('a Lightroom photo is still fetched too', () async {
    final held = await supersededResolver();

    final data = await held.resolve(photo('lr1'));

    expect(data, isA<BytesData>());
    expect((data as BytesData).bytes, poster);
  });

  // Each new resolver replaces the media store runtime and its worker.
  test('a refresh still loading builds no resolver', () async {
    final sub = container.listen(connectorMediaResolverProvider, (_, _) {});
    addTearDown(sub.close);
    final held = sub.read();
    signedInHold = Completer<void>();

    container.invalidate(immichSignedInIdsProvider);
    await container.pump();

    expect(container.read(immichSignedInIdsProvider).isLoading, isTrue);
    expect(sub.read(), same(held));
    signedInHold!.complete();
  });

  // A cache that cannot open costs only the caching, so a dead ref here was
  // silent: the renditions stopped being cached and nothing said so.
  test('the cache is still looked for', () async {
    final held = await supersededResolver();

    await held.resolve(photo('im1'));

    expect(attachState.asked, 1);
  });
}

class _AttachState extends MediaStoreAttachState {
  var asked = 0;

  @override
  Future<String?> attachedStoreId() async {
    asked++;
    return null;
  }
}

class _Lightroom extends LightroomApiClient {
  _Lightroom(this.bytes) : super(auth: AdobeImsAuthManager());

  final Uint8List bytes;

  @override
  Future<Uint8List> getRendition({
    required String catalogId,
    required String assetId,
    required String size,
  }) async => bytes;
}
