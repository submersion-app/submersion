import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/data/lake_pack_client.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/services/lake_locator.dart';
import 'package:submersion/features/lake_map/domain/services/lake_pack_extents.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

final _log = LoggerService.forClass(LakePackClient);

/// The longest pause between two tries of a transient failure.
const kLakePackMaxRetryDelay = Duration(minutes: 1);

final lakePackClientProvider = Provider<LakePackClient>((ref) {
  final client = LakePackClient();
  ref.onDispose(client.close);
  return client;
});

/// The published lake pack manifest; null when none is published, its
/// schema is too new or the file is unusable, or on the web (release assets
/// send no CORS headers, issue #1511).
///
/// Only a manifest, or a schema this build does not know, is kept once
/// nothing listens. A network failure stays an error, retried while a
/// screen listens ([lakePackRetry]); it, nothing published (also answered
/// while the pack re-uploads manifest.json to its release) and an unusable
/// file (a proxy's block page, a wrong file at the URL) are dropped with the
/// last listener, so the next screen fetches again instead of finding the
/// pack off until the app restarts. A kept manifest is fetched again when
/// its outlines turn out replaced ([lakeLocatorProvider]).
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
    if (_transient(e)) rethrow;
    keep = e.reason == LakePackFailure.unsupportedFormat;
    _log.warning('Lake pack manifest unusable: $e');
    return null;
  } finally {
    if (!keep) link.close();
  }
}, retry: lakePackRetry);

/// Finds the lake of a point; null without a manifest or usable outlines.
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
      return null;
    }
    _log.warning('Lake outlines unusable: $e');
    return null;
  } finally {
    if (!keep) link.close();
  }
}, retry: lakePackRetry);

/// The locator, for a caller no screen holds, such as the bathymetry
/// source: listens while it reads. A bare `ref.read` lets the autoDispose
/// locator go while it waits for the manifest, and it then answers null,
/// which a caller takes as "no pack". A locator that found its outlines
/// replaced answers null while it fetches the manifest again; the one built
/// again is waited for.
///
/// While the network is down the providers keep retrying and their future
/// stays pending: past [wait] this throws a [TimeoutException], and the
/// listener is let go, so nothing goes on retrying for the caller.
Future<LakeLocator?> readLakeLocator(
  Ref ref, {
  Duration wait = const Duration(seconds: 20),
}) async {
  final sub = ref.listen(lakeLocatorProvider.future, (_, _) {});
  try {
    final first = sub.read();
    final locator = await first.timeout(wait);
    if (locator != null) return locator;
    final again = sub.read();
    return identical(again, first) ? null : await again.timeout(wait);
  } finally {
    sub.close();
  }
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

/// The lake pack water a point (a dive site) lies in or next to.
final lakeAtProvider = FutureProvider.autoDispose.family<LakeWater?, GeoPoint>((
  ref,
  point,
) async {
  final locator = await ref.watch(lakeLocatorProvider.future);
  return locator?.waterAt(point);
});

/// Where the pack has waters, known without the network, so a bathymetry
/// request elsewhere never waits on the manifest: the last manifest read on
/// this device, or release v0's region before any was read. Stored per
/// device; it describes published data, not the diver.
class LakePackExtentsNotifier extends Notifier<LakePackExtents> {
  static const _key = 'lake_pack_extents';

  @override
  LakePackExtents build() =>
      LakePackExtents.decode(
        ref.read(sharedPreferencesProvider).getString(_key),
      ) ??
      LakePackExtents.releaseV0;

  static const _seenKey = 'lake_pack_waters_seen';

  /// Takes the extents of [manifest], for this launch and the next ones,
  /// and returns its waters this device has not yet marked seen: the
  /// bathymetry cache drops older answers there once, so the pack serves
  /// them (a cache-wide generation bump would have dropped every grid).
  List<LakeWater> remember(LakePackManifest manifest) {
    final prefs = ref.read(sharedPreferencesProvider);
    final extents = LakePackExtents.of(manifest);
    state = extents;
    prefs.setString(_key, extents.encode()).ignore();
    final seen = {...?prefs.getStringList(_seenKey)};
    return [
      for (final w in manifest.waters)
        if (!seen.contains(w.id)) w,
    ];
  }

  /// Records [waters] as seen, once their cleanup has run: marked before, a
  /// cleanup that failed would never be tried again.
  void markSeen(Iterable<LakeWater> waters) {
    if (waters.isEmpty) return;
    final prefs = ref.read(sharedPreferencesProvider);
    prefs.setStringList(_seenKey, [
      ...{...?prefs.getStringList(_seenKey), for (final w in waters) w.id},
    ]).ignore();
  }
}

final lakePackExtentsProvider =
    NotifierProvider<LakePackExtentsNotifier, LakePackExtents>(
      LakePackExtentsNotifier.new,
    );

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
