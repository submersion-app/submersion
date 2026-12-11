import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/features/media/data/resolvers/connector_media_resolver.dart';
import 'package:submersion/features/media/presentation/providers/immich_providers.dart';
import 'package:submersion/features/media/presentation/providers/lightroom_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';

/// The `serviceConnector` slot of the resolver registry.
///
/// Watches the accounts' loaded values on purpose: the registry (and with
/// it this resolver) rebuilds when they resolve, flipping it from its
/// initial "no account" state. Devices without an account (or without the
/// Immich key) keep a declining resolver, which routes their display
/// through the media store fallback and keeps the upload pipeline from
/// enqueueing work it cannot materialize.
final connectorMediaResolverProvider = Provider<ConnectorMediaResolver>((ref) {
  final lightroom = ref.watch(lightroomAccountProvider).value;
  final immichAccounts = ref.watch(immichAccountsProvider).value ?? const [];
  return ConnectorMediaResolver(
    hasLightroomAccount: lightroom != null,
    apiClient: () async =>
        lightroom == null ? null : ref.read(lightroomApiClientProvider),
    catalogId: () async => lightroom?.accountIdentifier,
    cache: () => ref
        .read(mediaStoreRuntimeProvider.future)
        .then((runtime) => runtime?.cache),
    accountKinds: {
      for (final account in immichAccounts) account.id: AccountKind.immich,
    },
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
