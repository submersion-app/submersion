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

/// The Immich account the settings page shows: the newest one signed in on
/// this device, else the newest one in the library (which this device can
/// sign in to), else null.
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

/// Recomputes everything read from the Immich API keys on this device. A
/// sign-in or sign-out touches only the keychain, so nothing in the
/// database ticks to do it.
void refreshImmichState(void Function(ProviderOrFamily provider) invalidate) {
  invalidate(immichAccountsProvider);
  invalidate(immichSignedInIdsProvider);
  invalidate(immichPageAccountProvider);
}

/// The Immich user of a signed-in account, read from its server; null
/// without a key here. Fails with the server's error, which the settings
/// page shows.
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

/// Every Immich account in the library (synced rows), signed in here or not.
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

/// The ids of every Immich account in the library, empty while loading:
/// the one way to ask whether a row's account is an Immich one.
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

/// The Immich account among [accounts] that [item] comes from, or null
/// for a row of another source or account.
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

/// The address of [item] in Immich's web app, or null when it is not an
/// Immich row of [accounts].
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

/// The key headers for [uri] when it is an API address of an Immich
/// server this device has a key for, else null. The network video cache
/// asks it, so an Immich video downloads with its account's key (a player
/// sends no headers).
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

/// A local file of [item]'s original when it is an Immich video whose
/// account has its key here, downloaded on first use; null otherwise or
/// when the server cannot be reached.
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
