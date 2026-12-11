import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/providers/account_providers.dart';
import 'package:submersion/core/providers/ref_invalidate_on_change.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/accounts/account_provider_adapter.dart';
import 'package:submersion/core/services/accounts/adapters/immich_account_adapter.dart';
import 'package:submersion/core/services/accounts/connected_account.dart'
    as domain;
import 'package:submersion/core/services/immich/immich_models.dart';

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
      final repository = ref.watch(connectedAccountsRepositoryProvider);
      ref.invalidateSelfWhen(repository.watchAccountsChanges());
      final adapter = ref.watch(immichAccountAdapterProvider);
      final accounts =
          (await repository.getAll())
              .where((a) => a.kind == AccountKind.immich)
              .toList()
            ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      for (final account in accounts) {
        if (await adapter.status(account) == AccountStatus.signedIn) {
          return (account: account, signedIn: true);
        }
      }
      return accounts.isEmpty
          ? null
          : (account: accounts.first, signedIn: false);
    });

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
