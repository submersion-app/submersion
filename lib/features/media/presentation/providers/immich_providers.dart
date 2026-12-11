import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderOrFamily;

import 'package:submersion/core/providers/account_providers.dart';
import 'package:submersion/core/providers/ref_invalidate_on_change.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/accounts/account_provider_adapter.dart';
import 'package:submersion/core/services/accounts/adapters/immich_account_adapter.dart';
import 'package:submersion/core/services/accounts/connected_account.dart'
    as domain;
import 'package:submersion/core/services/immich/immich_api_client.dart';
import 'package:submersion/core/services/immich/immich_models.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_repository_provider.dart';
import 'package:submersion/features/media/data/services/immich_scan_service.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart'
    as media;
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/presentation/providers/media_providers.dart';
import 'package:submersion/features/media/presentation/providers/network_video_providers.dart';
import 'package:submersion/features/media/presentation/providers/photo_picker_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_enqueue_provider.dart';

/// The Immich adapter, checked like `lightroomAccountAdapterProvider`.
final immichAccountAdapterProvider = Provider<ImmichAccountAdapter>((ref) {
  final adapter = ref
      .watch(accountProviderRegistryProvider)
      .adapterFor(AccountKind.immich);
  if (adapter is! ImmichAccountAdapter) {
    throw StateError(
      'Expected an ImmichAccountAdapter for AccountKind.immich, '
      'got ${adapter.runtimeType}',
    );
  }
  return adapter;
});

/// The settings page's account: the newest signed in here, else the newest
/// in the library, else null.
final immichPageAccountProvider =
    FutureProvider<({domain.ConnectedAccount account, bool signedIn})?>((
      ref,
    ) async {
      final accounts = [...await ref.watch(immichAccountsProvider.future)]
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      final signedIn = await ref.watch(immichSignedInIdsProvider.future);
      for (final account in accounts) {
        if (signedIn.contains(account.id)) {
          return (account: account, signedIn: true);
        }
      }
      return accounts.isEmpty
          ? null
          : (account: accounts.first, signedIn: false);
    });

/// Sign-in and sign-out touch only the keychain, which no provider
/// watches, so call this after them.
void refreshImmichState(void Function(ProviderOrFamily provider) invalidate) {
  invalidate(immichAccountsProvider);
  invalidate(immichSignedInIdsProvider);
  invalidate(immichPageAccountProvider);
}

/// Null without a key here; fails with the server's error.
final immichUserProvider = FutureProvider.autoDispose
    .family<ImmichUser?, String>((ref, accountId) async {
      final account = await ref
          .watch(connectedAccountsRepositoryProvider)
          .getById(accountId);
      if (account == null) return null;
      final client = await ref
          .watch(immichAccountAdapterProvider)
          .clientFor(account);
      return client?.me();
    });

/// Synced Immich accounts, signed in here or not.
final immichAccountsProvider = FutureProvider<List<domain.ConnectedAccount>>((
  ref,
) async {
  final repository = ref.watch(connectedAccountsRepositoryProvider);
  ref.invalidateSelfWhen(repository.watchAccountsChanges());
  return [
    for (final account in await repository.getAll())
      if (account.kind == AccountKind.immich) account,
  ];
});

/// Empty while loading. A row names its account, not its kind: ask here.
final immichAccountIdsProvider = Provider<Set<String>>(
  (ref) => {
    for (final account
        in ref.watch(immichAccountsProvider).value ??
            const <domain.ConnectedAccount>[])
      account.id,
  },
);

/// The ids of the Immich accounts with an API key on this device.
final immichSignedInIdsProvider = FutureProvider<Set<String>>((ref) async {
  final accounts = await ref.watch(immichAccountsProvider.future);
  final adapter = ref.watch(immichAccountAdapterProvider);
  return {
    for (final account in accounts)
      if (await adapter.status(account) == AccountStatus.signedIn) account.id,
  };
});

domain.ConnectedAccount? immichAccountOf(
  List<domain.ConnectedAccount>? accounts,
  media.MediaItem item,
) {
  final id = item.connectorAccountId;
  if (id == null || item.sourceType != MediaSourceType.serviceConnector) {
    return null;
  }
  for (final account in accounts ?? const <domain.ConnectedAccount>[]) {
    if (account.id == id) return account;
  }
  return null;
}

String? immichWebUrlOf(
  List<domain.ConnectedAccount>? accounts,
  media.MediaItem item,
) {
  final server = normalizeImmichBaseUrl(
    immichAccountOf(accounts, item)?.accountIdentifier ?? '',
  );
  final assetId = item.remoteAssetId;
  if (server == null || assetId == null) return null;
  return ImmichApiClient.assetWebUrl(server, assetId);
}

/// Key headers for an Immich API [uri] this device has a key for. The
/// network video cache uses them, as a player sends no headers.
Future<Map<String, String>?> immichHeadersFor(Ref ref, Uri uri) async {
  final url = uri.toString();
  final adapter = ref.read(immichAccountAdapterProvider);
  for (final account in await ref.read(immichAccountsProvider.future)) {
    final client = await adapter.clientFor(account);
    if (client != null && url.startsWith('${client.baseUrl}/api/')) {
      return client.headers;
    }
  }
  return null;
}

/// The original of an Immich video, downloaded on first use; null without
/// the key here or when the server is out of reach.
Future<String?> immichVideoFile(Ref ref, media.MediaItem item) async {
  final assetId = item.remoteAssetId;
  if (!item.isVideo ||
      item.sourceType != MediaSourceType.serviceConnector ||
      assetId == null) {
    return null;
  }
  final account = immichAccountOf(
    await ref.read(immichAccountsProvider.future),
    item,
  );
  if (account == null) return null;
  final client = await ref
      .read(immichAccountAdapterProvider)
      .clientFor(account);
  if (client == null) return null;
  return ref
      .read(networkVideoCacheProvider)
      .fileFor(client.originalUri(assetId));
}

final immichScanServiceProvider = Provider<ImmichScanService>((ref) {
  final adapter = ref.watch(immichAccountAdapterProvider);
  return ImmichScanService(
    clientFor: adapter.clientFor,
    mediaRepository: ref.watch(mediaRepositoryProvider),
    diveRepository: ref.watch(diveRepositoryProvider),
    enrichmentService: ref.watch(enrichmentServiceProvider),
    enqueueUpload: ref.watch(mediaStoreEnqueueProvider),
  );
});
