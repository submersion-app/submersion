// Adapted from plan `docs/design/plans/2026-04-28-media-source-extension-phase3c.md`
// Task 5. Deviations from the plan code:
//
// - The plan imports `domain/entities/manifest_subscription.dart` and
//   `domain/entities/network_credential_host.dart`. Those files do not
//   exist: `ManifestSubscription` is exported from
//   `data/repositories/manifest_subscription_repository.dart` (already
//   imported), and `NetworkCredentialHost` is the Drift dataclass
//   exported from `core/database/database.dart`. Imports updated
//   accordingly.
// - The plan calls `NetworkCredentialsService.listHosts()` for
//   `savedHostsProvider`. The method on the service is `list()` (Phase 3a
//   Task 6). We call `list()`.
// - The plan calls `ManifestSubscriptionRepository.listAll()` for
//   `manifestSubscriptionsProvider`. The repository (Phase 3b) exposes
//   `listAllActive()` (returns every active subscription regardless of
//   `nextPollAt`). The Settings card surfaces every active subscription
//   the user has saved, so we use `listAllActive()`.
// - `networkCredentialsServiceProvider` and `manifestSubscriptionRepositoryProvider`
//   live in `url_tab_providers.dart` and `media_resolver_providers.dart`
//   respectively (Phase 3a / 3b). We import from those.
// - The plan's import list includes `subscription_poller.dart`, but Task 5
//   does not actually create a `subscriptionPollerProvider` (that lives in
//   `media_resolver_providers.dart` already). Dropped to avoid an unused
//   import.
import 'dart:typed_data';

import 'package:submersion/core/providers/provider.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/media/data/repositories/manifest_subscription_repository.dart';
import 'package:submersion/features/media/data/services/cached_network_image_bytes.dart';
import 'package:submersion/features/media/data/services/cached_network_image_diagnostics.dart';
import 'package:submersion/features/media/data/services/host_rate_limiter.dart';
import 'package:submersion/features/media/data/services/network_credentials_service.dart';
import 'package:submersion/features/media/data/services/network_scan_service.dart';
import 'package:submersion/features/media/data/synology/synology_share_link.dart';
import 'package:submersion/features/media/presentation/providers/media_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_resolver_providers.dart';
import 'package:submersion/features/media/presentation/providers/url_tab_providers.dart';

/// Singleton [HostRateLimiter] used by [NetworkScanService]. Configured for
/// the polite defaults specified in
/// `2026-04-25-media-source-extension-design.md` deliverable 8: max 4
/// concurrent requests per host, min 250 ms gap between same-host requests.
final hostRateLimiterProvider = Provider<HostRateLimiter>(
  (ref) => HostRateLimiter(
    maxConcurrentPerHost: 4,
    minSpacing: const Duration(milliseconds: 250),
  ),
);

/// Singleton [CachedNetworkImageDiagnostics]. Test code overrides this to
/// inject a stub directory + clear callback.
final cachedNetworkImageDiagnosticsProvider =
    Provider<CachedNetworkImageDiagnostics>(
      (ref) => CachedNetworkImageDiagnostics(),
    );

/// Reads a web photo's stored copy ([cachedNetworkImageBytes]). Overridden
/// in tests, where the cache has no platform folder to live in.
final cachedNetworkImageBytesProvider =
    Provider<Future<Uint8List?> Function(Uri url)>(
      (ref) => cachedNetworkImageBytes,
    );

/// Singleton [NetworkScanService] wired to all dependencies.
final networkScanServiceProvider = Provider<NetworkScanService>(
  (ref) => NetworkScanService(
    repository: ref.watch(mediaRepositoryProvider),
    credentials: ref.watch(networkCredentialsServiceProvider),
    subscriptions: ref.watch(manifestSubscriptionRepositoryProvider),
    rateLimiter: ref.watch(hostRateLimiterProvider),
  ),
);

/// Saved per-host credentials displayed in the Saved hosts card.
/// `ref.invalidate` after writes (save / delete / edit / test) to refresh.
final savedHostsProvider = FutureProvider<List<NetworkCredentialHost>>(
  (ref) => ref.watch(networkCredentialsServiceProvider).list(),
);

/// The album name of each saved share password row, keyed by the row's
/// hostname ([NetworkCredentialsService.synologyShareKey]), from the
/// subscription that reads the share. A row whose share has no named
/// subscription is absent. Empty when the subscriptions cannot be read: a
/// name is a convenience, the list must show without it.
final savedHostAlbumNamesProvider = FutureProvider<Map<String, String>>((
  ref,
) async {
  try {
    // Every subscription, paused ones too: pausing a feed keeps its saved
    // password row, which must keep its album name.
    final repository = ref.watch(manifestSubscriptionRepositoryProvider);
    ref.invalidateSelfWhen(repository.watchSubscriptionsChanges());
    final subs = await repository.listAll();
    return {
      for (final s in subs)
        if (s.displayName != null && s.displayName!.isNotEmpty)
          if (SynologyShareLink.tryParseShareUrl(s.manifestUrl)
              case final link?)
            NetworkCredentialsService.synologyShareKey(link): s.displayName!,
    };
  } on Object {
    return const {};
  }
});

/// The share link each saved share password row stands for, keyed by the
/// row's hostname ([NetworkCredentialsService.synologyShareKey]), from the
/// subscription that reads the share. The key drops the share's path
/// prefix (`/photo` behind some reverse proxies), and the subscription's
/// own link keeps it. Empty when the subscriptions cannot be read.
final savedHostShareLinksProvider =
    FutureProvider<Map<String, SynologyShareLink>>((ref) async {
      try {
        final repository = ref.watch(manifestSubscriptionRepositoryProvider);
        ref.invalidateSelfWhen(repository.watchSubscriptionsChanges());
        final links = [
          for (final s in await repository.listAll())
            SynologyShareLink.tryParseShareUrl(s.manifestUrl),
        ].nonNulls;
        return {
          for (final link in links)
            NetworkCredentialsService.synologyShareKey(link): link,
        };
      } on Object {
        return const {};
      }
    });

/// Whether this device holds the secret of the saved host row named by the
/// argument; see [NetworkCredentialsService.hasSecret]. Recomputed with the
/// saved hosts, so saving a password clears the mark. A keychain that cannot
/// be read is not reported as missing.
final savedHostHasSecretProvider = FutureProvider.autoDispose
    .family<bool, String>((ref, hostname) async {
      ref.watch(savedHostsProvider);
      try {
        return await ref
            .watch(networkCredentialsServiceProvider)
            .hasSecret(hostname);
      } on Object {
        return true;
      }
    });

/// Manifest subscriptions displayed in the Manifest subscriptions card.
/// Surfaces every active subscription regardless of `nextPollAt`.
final manifestSubscriptionsProvider =
    FutureProvider<List<ManifestSubscription>>((ref) {
      final repository = ref.watch(manifestSubscriptionRepositoryProvider);
      ref.invalidateSelfWhen(repository.watchSubscriptionsChanges());
      return repository.listAllActive();
    });

/// Current cache size in bytes. Refresh by invalidating after Clear cache.
final cacheSizeProvider = FutureProvider<int>(
  (ref) => ref.watch(cachedNetworkImageDiagnosticsProvider).cacheSize(),
);
