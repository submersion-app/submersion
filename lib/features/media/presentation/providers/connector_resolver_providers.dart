import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/media/data/resolvers/connector_media_resolver.dart';
import 'package:submersion/features/media/presentation/providers/immich_providers.dart';
import 'package:submersion/features/media/presentation/providers/lightroom_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';

/// The `serviceConnector` slot of the resolver registry.
///
/// Watches the accounts' loaded values so the registry rebuilds once they
/// resolve. Devices without an account or Immich key keep a declining
/// resolver: display falls back to the media store, and the upload
/// pipeline enqueues nothing it cannot materialize.
///
/// Everything the resolver reaches for is taken here, while the provider
/// builds, and none of its closures touch `ref`. The resolver outlives the
/// build: an upload or a tile goes on using the one it was handed after an
/// account refresh has built another, and a ref from a finished build throws
/// on every use, which read as a failed download (issue #6292).
final connectorMediaResolverProvider = Provider<ConnectorMediaResolver>((ref) {
  // Only the values: a refresh or a retry passes through loading states with
  // the accounts unchanged, and each rebuild here replaces the media store
  // runtime and stops its upload worker.
  final lightroom = ref.watch(lightroomAccountProvider.select((a) => a.value));
  final immichAccounts =
      ref.watch(immichAccountsProvider.select((a) => a.value)) ?? const [];
  final lightroomApi = lightroom == null
      ? null
      : ref.watch(lightroomApiClientProvider);
  final immichAdapter = immichAccounts.isEmpty
      ? null
      : ref.watch(immichAccountAdapterProvider);
  final isBrowser = ref.watch(deviceCapabilitiesProvider).isBrowser;
  final attachState = ref.watch(mediaStoreAttachStateProvider);
  final cachePrefs = mediaCachePrefsOrNull(ref);
  return ConnectorMediaResolver(
    lightroomAccountId: lightroom?.id,
    apiClient: () async => lightroomApi,
    catalogId: () async => lightroom?.accountIdentifier,
    // The cache the store runtime would hand over, opened here: the runtime
    // is built over the registry, this resolver among it, so asking it is a
    // provider reading one that depends on it, and Riverpod refuses every
    // such read with a CircularDependencyError. As with the runtime's, only
    // on a device attached to a store, and never in a browser. A cache that
    // cannot open only costs the caching: the fetch goes ahead without it.
    cache: () async {
      if (isBrowser) return null;
      try {
        if (await attachState.attachedStoreId() == null) return null;
        return await openMediaCacheStore(cachePrefs);
      } on Object {
        return null;
      }
    },
    immichAccountIds: ref.watch(immichAccountIdsProvider),
    immichSignedInIds:
        ref.watch(immichSignedInIdsProvider.select((a) => a.value)) ?? const {},
    immichClient: (accountId) async {
      for (final account in immichAccounts) {
        if (account.id == accountId) return immichAdapter?.clientFor(account);
      }
      return null;
    },
  );
});

/// How long [connectorAccountsLoaded] waits. The accounts come from this
/// device's database and keychain, so a longer wait is a failing one, and
/// the store's photos are not shown until it ends.
final connectorAccountsWaitProvider = Provider<Duration>(
  (ref) => const Duration(seconds: 3),
);

/// Waits for the accounts [connectorMediaResolverProvider] decides by, and
/// says whether they loaded.
///
/// Until they have, its resolver knows no account and declines every
/// connector row, which is no answer about the row: an upload worker built
/// over it would call the row ineligible and finish it unsent (issue #6292).
///
/// Bounded, because the future of a provider that keeps failing (a keychain
/// still locked) does not settle while it is being retried. Once Riverpod has
/// given up on one, it is started afresh here: nothing else would read it
/// again before the app restarts.
Future<bool> connectorAccountsLoaded(Ref ref) async {
  if (!ref.mounted) return false;
  try {
    void restartIfGivenUp<T>(FutureProvider<T> provider) {
      final state = ref.read(provider);
      if (state.hasError && !state.isLoading) ref.invalidate(provider);
    }

    restartIfGivenUp(lightroomAccountProvider);
    restartIfGivenUp(immichAccountsProvider);
    restartIfGivenUp(immichSignedInIdsProvider);
    await Future.wait([
      ref.read(lightroomAccountProvider.future),
      ref.read(immichSignedInIdsProvider.future),
    ]).timeout(ref.read(connectorAccountsWaitProvider));
    return true;
  } on Object catch (e) {
    LoggerService.forClass(
      ConnectorMediaResolver,
    ).warning('Connector accounts did not load: $e');
    return false;
  }
}
