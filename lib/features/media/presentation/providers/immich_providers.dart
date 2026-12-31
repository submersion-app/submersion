import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderOrFamily;

import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/providers/account_providers.dart';
import 'package:submersion/core/providers/ref_invalidate_on_change.dart';
import 'package:submersion/core/services/accounts/account_kind.dart';
import 'package:submersion/core/services/accounts/account_provider_adapter.dart';
import 'package:submersion/core/services/accounts/adapters/immich_account_adapter.dart';
import 'package:submersion/core/services/accounts/connected_account.dart'
    as domain;
import 'package:submersion/core/services/immich/immich_api_client.dart';
import 'package:submersion/core/services/immich/immich_models.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_log/presentation/providers/dive_repository_provider.dart';
import 'package:submersion/features/media/data/services/connector_relink_finder.dart';
import 'package:submersion/features/media/data/services/connector_relink_service.dart';
import 'package:submersion/features/media/data/services/connector_scan_state.dart';
import 'package:submersion/features/media/data/services/immich_scan_service.dart';
import 'package:submersion/features/media/data/streaming/video_playback_plan.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart'
    as media;
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/domain/value_objects/video_version.dart';
import 'package:submersion/features/media/presentation/providers/media_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_repair_providers.dart';
import 'package:submersion/features/media/presentation/providers/photo_picker_providers.dart';
import 'package:submersion/features/media/presentation/providers/resolved_asset_providers.dart';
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

/// An Immich account as its settings page shows it: signed in here (its
/// scan settings) or not (the sign-in form, on its server).
typedef ImmichPageAccount = ({domain.ConnectedAccount account, bool signedIn});

/// The settings page's account: the newest signed in here, else the newest
/// in the library, else null.
final immichPageAccountProvider = FutureProvider<ImmichPageAccount?>((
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
  return accounts.isEmpty ? null : (account: accounts.first, signedIn: false);
});

/// One account's settings page, opened from that account's own page: the
/// default page shows only the newest signed in here, so a second account
/// signed in here is reached this way. Null once the library has none.
final immichAccountPageProvider =
    FutureProvider.family<ImmichPageAccount?, String>((ref, accountId) async {
      final accounts = await ref.watch(immichAccountsProvider.future);
      final signedIn = await ref.watch(immichSignedInIdsProvider.future);
      for (final account in accounts) {
        if (account.id == accountId) {
          return (account: account, signedIn: signedIn.contains(accountId));
        }
      }
      return null;
    });

/// Sign-in and sign-out touch only the keychain, which no provider
/// watches, so call this after them.
void refreshImmichState(void Function(ProviderOrFamily provider) invalidate) {
  invalidate(immichAccountsProvider);
  invalidate(immichSignedInIdsProvider);
  invalidate(immichPageAccountProvider);
  invalidate(immichAccountPageProvider);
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

/// The users who share their library with the account (Immich partner
/// sharing). Empty without a key here, or for a key without `partner.read`:
/// the settings page then offers no partner choice, and scans still read
/// what Immich's timeline search returns.
final immichPartnersProvider = FutureProvider.autoDispose
    .family<List<ImmichPartner>, String>((ref, accountId) async {
      final account = await ref
          .watch(connectedAccountsRepositoryProvider)
          .getById(accountId);
      if (account == null) return const [];
      final client = await ref
          .watch(immichAccountAdapterProvider)
          .clientFor(account);
      if (client == null) return const [];
      try {
        return await client.partners();
      } on ImmichApiException catch (e) {
        LoggerService.forClass(
          ImmichScanService,
        ).info('Immich partners not read: ${e.kind.name}');
        return const [];
      }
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

/// The client and asset of the Immich video [item], or null for anything
/// else, without the key here, or in a browser, whose player sends no
/// request headers and so no key.
Future<({ImmichApiClient client, String assetId})?> immichVideoOf(
  Ref ref,
  media.MediaItem item,
) async {
  final assetId = item.remoteAssetId;
  if (!item.isVideo ||
      item.sourceType != MediaSourceType.serviceConnector ||
      assetId == null ||
      ref.read(deviceCapabilitiesProvider).isBrowser) {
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
  return client == null ? null : (client: client, assetId: assetId);
}

/// An Immich video streamed from the server with the account's key; null
/// for anything else ([immichVideoOf]). Its original has the playback copy
/// behind it, for a key that may not download it or a player that cannot
/// decode it (issue #6158).
Future<StreamPlayback?> immichStreamPlayback(
  Ref ref,
  media.MediaItem item, {
  required VideoVersion version,
}) async {
  final video = await immichVideoOf(ref, item);
  if (video == null) return null;
  final (:client, :assetId) = video;
  StreamCandidate candidate(ServedTier tier, Uri url) => StreamCandidate(
    tier: tier,
    open: () async => url,
    close: (_) {},
    headers: client.headers,
  );
  return StreamPlayback([
    if (version == VideoVersion.original)
      candidate(ServedTier.original, client.originalUri(assetId)),
    candidate(ServedTier.rendition, client.playbackUri(assetId)),
  ]);
}

/// Per-account scan state (album choice, auto-poll, last poll, last
/// error), as for Lightroom.
final immichConnectorStateProvider =
    Provider.family<ImmichConnectorState, String>(
      (ref, accountId) => ImmichConnectorState(
        prefs: ref.watch(sharedPreferencesProvider),
        accountId: accountId,
      ),
    );

/// How long a poll stays fresh: a start within it polls nothing.
const Duration immichPollInterval = Duration(hours: 6);

/// Fire-and-forget startup poll of every Immich account with its key on
/// this device and auto-poll on, at most once per [immichPollInterval].
/// A failure is kept as the account's last error and logged; it never
/// stops the other accounts. Not where media is read-only (a browser).
///
/// Reads the accounts once: watching them would poll again at every account
/// refresh (a sync, a sign-in elsewhere), behind a poll still running or
/// after one that failed, which leaves no poll time to wait on.
final immichAutoPollProvider = FutureProvider<void>((ref) async {
  if (!ref.read(deviceCapabilitiesProvider).mediaAttach) return;
  final accounts = await ref.read(immichAccountsProvider.future);
  final signedIn = await ref.read(immichSignedInIdsProvider.future);
  final service = ref.read(immichScanServiceProvider);
  for (final account in accounts) {
    if (!signedIn.contains(account.id)) continue;
    final state = ref.read(immichConnectorStateProvider(account.id));
    if (!await state.autoPollEnabled()) continue;
    final last = await state.lastPollAt();
    if (last != null && DateTime.now().difference(last) < immichPollInterval) {
      continue;
    }
    try {
      await service.poll(account: account, state: state);
      await state.setLastError(null);
    } on Object catch (e, st) {
      // Any throw, an Error too: one account's odd answer must never leave
      // the accounts after it unchecked.
      await state.setLastError(e.toString());
      LoggerService.forClass(
        ImmichScanService,
      ).warning('Immich auto-poll failed: $e', stackTrace: st);
    }
  }
  ref.invalidate(immichPollProblemsProvider);
});

/// The first Immich account signed in here whose last check on this
/// device was refused its key, and the first whose last check failed
/// otherwise, by name (null when none). Device-local, like the errors.
/// Whatever changes an account's last error invalidates this.
final immichPollProblemsProvider =
    FutureProvider.autoDispose<({String? keyRejected, String? failing})>((
      ref,
    ) async {
      final accounts = await ref.watch(immichAccountsProvider.future);
      final signedIn = await ref.watch(immichSignedInIdsProvider.future);
      String? keyRejected;
      String? failing;
      for (final account in accounts) {
        if (!signedIn.contains(account.id)) continue;
        final error = await ref
            .read(immichConnectorStateProvider(account.id))
            .lastError();
        if (error == null || error.isEmpty) continue;
        if (immichKeyRejectedMessage(error)) {
          keyRejected ??= account.displayName;
        } else {
          failing ??= account.displayName;
        }
      }
      return (keyRejected: keyRejected, failing: failing);
    });

final immichScanServiceProvider = Provider<ImmichScanService>((ref) {
  final adapter = ref.watch(immichAccountAdapterProvider);
  return ImmichScanService(
    clientFor: adapter.clientFor,
    mediaRepository: ref.watch(mediaRepositoryProvider),
    diveRepository: ref.watch(diveRepositoryProvider),
    enrichmentService: ref.watch(enrichmentServiceProvider),
    enqueueUpload: ref.watch(mediaStoreEnqueueProvider),
    relinkFinder: ConnectorRelinkFinder(
      galleryNameOf: ref.watch(galleryTitlesProvider).ofRow,
    ),
  );
});

/// Relinks photos already on their dives to the assets a scan found for
/// them (issue #6293).
final connectorRelinkServiceProvider = Provider<ConnectorRelinkService>(
  (ref) => ConnectorRelinkService(
    mediaRepository: ref.watch(mediaRepositoryProvider),
    enqueueUpload: ref.watch(mediaStoreEnqueueProvider),
    log: ref.watch(mediaRepairLogRepositoryProvider),
    assetCache: ref.watch(localAssetCacheRepositoryProvider),
  ),
);

/// The server's small thumbnail of an asset no row links yet; null without
/// the key here, or when the server does not give it.
final immichThumbnailProvider = FutureProvider.autoDispose
    .family<Uint8List?, ({String accountId, String assetId})>((ref, key) async {
      final accounts = await ref.watch(immichAccountsProvider.future);
      final adapter = ref.watch(immichAccountAdapterProvider);
      for (final account in accounts) {
        if (account.id != key.accountId) continue;
        try {
          final client = await adapter.clientFor(account);
          return await client?.thumbnail(key.assetId);
        } on Exception {
          return null;
        }
      }
      return null;
    });
