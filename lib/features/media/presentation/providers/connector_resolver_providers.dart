import 'package:submersion/core/providers/provider.dart';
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
final connectorMediaResolverProvider = Provider<ConnectorMediaResolver>((ref) {
  final lightroom = ref.watch(lightroomAccountProvider).value;
  final immichAccounts = ref.watch(immichAccountsProvider).value ?? const [];
  return ConnectorMediaResolver(
    lightroomAccountId: lightroom?.id,
    apiClient: () async =>
        lightroom == null ? null : ref.read(lightroomApiClientProvider),
    catalogId: () async => lightroom?.accountIdentifier,
    cache: () => ref
        .read(mediaStoreRuntimeProvider.future)
        .then((runtime) => runtime?.cache),
    immichAccountIds: ref.watch(immichAccountIdsProvider),
    immichSignedInIds: ref.watch(immichSignedInIdsProvider).value ?? const {},
    immichClient: (accountId) async {
      for (final account in immichAccounts) {
        if (account.id == accountId) {
          return ref.read(immichAccountAdapterProvider).clientFor(account);
        }
      }
      return null;
    },
  );
});
