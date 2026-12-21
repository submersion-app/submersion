import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/storage/cache_location.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/data/lake_pack_client.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/services/lake_coverage.dart';
import 'package:submersion/features/lake_map/domain/services/lake_locator.dart';

final _log = LoggerService.forClass(LakePackClient);

/// The longest pause between two tries of a transient failure.
const kLakePackMaxRetryDelay = Duration(minutes: 1);

final lakePackClientProvider = Provider<LakePackClient>((ref) {
  // Kept beside the offline lakes, which need them without a connection.
  final client = LakePackClient(
    store: () async =>
        Directory(p.join((await cacheLocation()).lakeOffline.path, 'pack')),
  );
  ref.onDispose(client.close);
  return client;
});

/// The published lake pack manifest; null when its schema is too new, or on
/// the web (release assets send no CORS headers, issue #1511).
///
/// Every other failure stays an error, never null: a null manifest turns
/// the pack off, and the pack off would let other sources' grids be cached
/// as final for its lakes. A network failure is retried while a screen
/// listens ([lakePackRetry]); it, nothing published with no copy kept (a
/// 404 also comes while the pack re-uploads manifest.json) and an unusable file
/// (a captive portal's or a proxy's page, a wrong file at the URL) are
/// dropped with the last listener, so the next screen or lookup fetches
/// again instead of finding the pack off until the app restarts. Only a
/// manifest, or a schema this build does not know, is kept once nothing
/// listens. A kept manifest is fetched again when its outlines turn out
/// replaced ([lakeLocatorProvider]).
///
/// A fetch that is running is kept until it ends, so a screen closed during
/// a slow download does not throw the download away.
final lakePackManifestProvider = FutureProvider.autoDispose<LakePackManifest?>((
  ref,
) async {
  if (kIsWeb) {
    ref.keepAlive();
    return null;
  }
  final link = ref.keepAlive();
  var keep = false;
  try {
    final manifest = await ref.watch(lakePackClientProvider).fetchManifest();
    keep = manifest != null;
    return manifest;
  } on LakePackException catch (e) {
    keep = e.reason == LakePackFailure.unsupportedFormat;
    if (!keep) rethrow;
    _log.warning('Lake pack manifest unusable: $e');
    return null;
  } finally {
    if (!keep) link.close();
  }
}, retry: lakePackRetry);

/// Finds the lake of a point; null without a manifest or usable outlines.
/// Outlines that match the manifest's checksum but do not parse are broken
/// for good (null); every other failure, a portal's page among them (it
/// fails the checksum), stays an error, for the reason the manifest's does.
/// Kept only once the outlines have loaded. Without a manifest it is not:
/// watching the manifest, a kept locator would keep an unusable one too,
/// and building it again from a kept manifest costs nothing.
///
/// Like the manifest, a download of the outlines that is running is kept
/// until it ends. The wait for the manifest is not: the manifest keeps its
/// own fetch.
///
/// The pack updates its release in place, so outlines that are missing or
/// do not match may mean the kept manifest is out of date: the manifest is
/// fetched once more, and when the pack now publishes a different one, the
/// kept one is replaced and the locator built again from it. An unchanged
/// manifest is left as it is, so a file that is really missing costs one
/// request more, not a loop.
final lakeLocatorProvider = FutureProvider.autoDispose<LakeLocator?>((
  ref,
) async {
  final client = ref.watch(lakePackClientProvider);
  final manifest = await ref.watch(lakePackManifestProvider.future);
  if (manifest == null || !ref.mounted) return null;
  final link = ref.keepAlive();
  var keep = false;
  try {
    final outlines = await client.fetchOutlines(manifest);
    keep = true;
    return LakeLocator(manifest: manifest, outlines: outlines);
  } on LakePackException catch (e) {
    if (_transient(e)) rethrow;
    if ((e.reason == LakePackFailure.missing ||
            e.reason == LakePackFailure.checksumMismatch) &&
        await _publishedManifestDiffers(client, manifest) &&
        ref.mounted) {
      _log.info('Lake pack manifest changed; fetching it again');
      ref.invalidate(lakePackManifestProvider);
      // Still an error, not null, until the locator is built again from the
      // new manifest: null would let other grids be cached as final.
      rethrow;
    }
    if (e.reason != LakePackFailure.malformed) rethrow;
    _log.warning('Lake outlines unusable: $e');
    return null;
  } finally {
    if (!keep) link.close();
  }
}, retry: lakePackRetry);

/// The lake locator for a caller that does not watch it, such as the
/// bathymetry resolver. [lakeLocatorProvider] disposes itself once nothing
/// listens, and one disposed while it waits for the manifest answers null,
/// which the resolver would take as no pack and cache another source's grid
/// as final: a listener holds it here until it settles.
///
/// An error whose retry is pending is thrown at once, the manifest's too
/// (the locator waits on the manifest's future, which stays pending while
/// the manifest retries), so a lookup fails as unreachable instead of
/// waiting out retries that run for as long as someone listens.
Future<LakeLocator?> readLakeLocator(ProviderContainer container) {
  final settled = Completer<LakeLocator?>();
  void fail(AsyncValue<Object?> value) {
    if (!settled.isCompleted) {
      settled.completeError(value.error!, value.stackTrace);
    }
  }

  final manifest = container.listen<AsyncValue<LakePackManifest?>>(
    lakePackManifestProvider,
    (_, next) {
      if (next.hasError && (next.retrying || !next.isLoading)) fail(next);
    },
    fireImmediately: true,
  );
  final locator = container.listen<AsyncValue<LakeLocator?>>(
    lakeLocatorProvider,
    (_, next) {
      if (settled.isCompleted || (next.isLoading && !next.retrying)) return;
      if (next.hasError) {
        fail(next);
      } else {
        settled.complete(next.value);
      }
    },
    fireImmediately: true,
  );
  return settled.future.whenComplete(() {
    locator.close();
    manifest.close();
  });
}

/// Whether the pack now publishes a manifest other than [kept]. A network
/// failure is rethrown, to be retried; an unusable answer is no reason to
/// drop the manifest that works.
Future<bool> _publishedManifestDiffers(
  LakePackClient client,
  LakePackManifest kept,
) async {
  try {
    return await client.fetchManifest() != kept;
  } on LakePackException catch (e) {
    if (_transient(e)) rethrow;
    return e.reason == LakePackFailure.unsupportedFormat;
  }
}

/// Extents of the waters the pack is known to have, read without the
/// network: from every manifest kept on disk (a newer one waiting for its
/// outlines may bring lakes the kept pair lacks), else
/// [lakePackFallbackCoverage]. Read again whenever a new manifest arrives
/// from the network, so a lake a release adds outside the old extents is
/// reached from its sites at once; it never fetches one itself. Empty on the
/// web, which reads no lake pack.
final lakeKnownWatersProvider = FutureProvider<List<LakeBbox>>((ref) async {
  if (kIsWeb) return const [];
  final client = ref.watch(lakePackClientProvider);
  final sub = client.liveManifests.listen((_) => ref.invalidateSelf());
  ref.onDispose(sub.cancel);
  final kept = await client.keptManifests();
  if (kept.isEmpty) return lakePackFallbackCoverage;
  return {
    for (final manifest in kept)
      for (final w in manifest.waters) w.bbox,
  }.toList();
});

/// The lake pack water a point (a dive site) lies in or next to.
final lakeAtProvider = FutureProvider.autoDispose.family<LakeWater?, GeoPoint>((
  ref,
  point,
) async {
  final locator = await ref.watch(lakeLocatorProvider.future);
  return locator?.waterAt(point);
});

/// How long to wait before trying a failed lake pack provider again, or
/// null not to. A transient failure is tried again for as long as a screen
/// listens, with a pause that doubles up to [kLakePackMaxRetryDelay]:
/// Riverpod's default gives up after ten tries, which on a diver's patchy
/// connection is well before the signal comes back. Anything else, a
/// missing or unusable file included, will not change by asking again.
@visibleForTesting
Duration? lakePackRetry(int retryCount, Object error) {
  if (error is! LakePackException || !_transient(error)) return null;
  final delay =
      const Duration(milliseconds: 200) * math.pow(2, math.min(retryCount, 20));
  return delay > kLakePackMaxRetryDelay ? kLakePackMaxRetryDelay : delay;
}

/// A failure that may pass by itself: no connection, or a server error or
/// rate limit. A 4xx such as 403 or 410 will not.
bool _transient(LakePackException e) => switch (e.reason) {
  LakePackFailure.network => true,
  LakePackFailure.httpStatus => switch (e.statusCode) {
    null || 408 || 429 => true,
    final code => code >= 500,
  },
  _ => false,
};
