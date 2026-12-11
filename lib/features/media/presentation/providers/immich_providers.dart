import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/providers/account_providers.dart';
import 'package:submersion/core/providers/ref_invalidate_on_change.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/accounts/account_provider_adapter.dart';
import 'package:submersion/core/services/accounts/adapters/immich_account_adapter.dart';
import 'package:submersion/core/services/accounts/connected_account.dart'
    as domain;
import 'package:submersion/core/services/immich/immich_models.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_repository_provider.dart';
import 'package:submersion/features/media/data/services/immich_scan_service.dart';
import 'package:submersion/features/media/data/services/immich_scan_state.dart';
import 'package:submersion/features/media/presentation/providers/media_providers.dart';
import 'package:submersion/features/media/presentation/providers/photo_picker_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_enqueue_provider.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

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

/// The ids of every Immich account in the library, empty while loading.
/// Their `serviceConnector` rows are thumb-only in the media store.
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

/// This device's scan state for an Immich account, keyed by account id.
final immichScanStateProvider = Provider.family<ImmichScanState, String>(
  (ref, accountId) => ImmichScanState(
    prefs: ref.watch(sharedPreferencesProvider),
    accountId: accountId,
  ),
);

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

/// How often the startup auto scan runs per account and device.
const immichAutoScanInterval = Duration(hours: 6);

/// Fire-and-forget startup scan of the last 90 days, for each Immich
/// account signed in on this device, at most every [immichAutoScanInterval].
/// Failures are recorded on the scan state and logged, never surfaced.
final immichAutoScanProvider = FutureProvider<void>((ref) async {
  final accounts = await ref.watch(immichAccountsProvider.future);
  final signedIn = await ref.watch(immichSignedInIdsProvider.future);
  for (final account in accounts) {
    if (!signedIn.contains(account.id)) continue;
    final state = ref.read(immichScanStateProvider(account.id));
    final last = state.lastScanAt();
    if (last != null &&
        DateTime.now().difference(last) < immichAutoScanInterval) {
      continue;
    }
    try {
      await state.record(
        () => ref.read(immichScanServiceProvider).scanRecent(account: account),
      );
    } on Exception catch (e, st) {
      LoggerService.forClass(
        ImmichScanService,
      ).warning('Immich auto scan failed: $e', stackTrace: st);
    }
  }
});
