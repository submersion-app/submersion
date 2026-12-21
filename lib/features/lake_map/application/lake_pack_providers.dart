import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/storage/cache_location.dart';
import 'package:submersion/features/lake_map/data/lake_pack_client.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/services/lake_locator.dart';
import 'package:submersion/features/lake_map/domain/services/lake_pack_captions.dart';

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
/// pack off until the app restarts. So is the copy kept on disk that the
/// client answers with when the fetch fails ([LakePackClient.isKeptCopy]):
/// back online, the next screen gets the published pack. A kept manifest
/// is fetched again when its outlines turn out replaced
/// ([lakeLocatorProvider]).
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
  final client = ref.watch(lakePackClientProvider);
  try {
    final manifest = await client.fetchManifest();
    if (manifest != null) rememberLakePackCaptions(manifest);
    keep = manifest != null && !client.isKeptCopy(manifest);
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
/// request more, not a loop; its verified outlines kept on disk still place
/// the sites then (a file URL that moved). A locator from the manifest the
/// client read from disk is not kept either.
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
    keep = !client.isKeptCopy(manifest);
    return LakeLocator(manifest: manifest, outlines: outlines);
  } on LakePackException catch (e) {
    if (_transient(e)) rethrow;
    if (LakePackClient.replacedOrGone(e)) {
      if (await _publishedManifestDiffers(client, manifest)) {
        if (!ref.mounted) return null;
        _log.info('Lake pack manifest changed; fetching it again');
        ref.invalidate(lakePackManifestProvider);
        return null;
      }
      final kept = await client.keptOutlines(manifest);
      if (kept != null) {
        keep = !client.isKeptCopy(manifest);
        return LakeLocator(manifest: manifest, outlines: kept);
      }
    }
    _log.warning('Lake outlines unusable: $e');
    return null;
  } finally {
    if (!keep) link.close();
  }
}, retry: lakePackRetry);

/// Whether the pack now publishes a manifest other than [kept]. A network
/// failure is rethrown, to be retried; an unusable answer is no reason to
/// drop the manifest that works, and neither is the copy the client read
/// from disk, which says nothing about what is published.
Future<bool> _publishedManifestDiffers(
  LakePackClient client,
  LakePackManifest kept,
) async {
  try {
    final published = await client.fetchManifest();
    if (published != null && client.isKeptCopy(published)) return false;
    return published != kept;
  } on LakePackException catch (e) {
    if (_transient(e)) rethrow;
    return e.reason == LakePackFailure.unsupportedFormat;
  }
}

/// The lake locator from the manifest and outlines kept on disk by the last
/// fetch, without the network: what the bathymetry source decides with while
/// [lakeLocatorProvider] is still waiting for the release endpoint. Null
/// when nothing usable is kept, and on the web.
final lakeKeptLocatorProvider = FutureProvider<LakeLocator?>((ref) async {
  if (kIsWeb) return null;
  final kept = await ref.watch(lakePackClientProvider).kept();
  if (kept == null) return null;
  final (manifest, outlines) = kept;
  rememberLakePackCaptions(manifest);
  return LakeLocator(manifest: manifest, outlines: outlines);
});

/// The lake locator to decide with right now, never waiting for the
/// network: the published pack once it has loaded with a locator, else the
/// copy kept on disk (null without one, or when it cannot be read).
/// Rebuilds when the pack loads, so what depends on it answers again with
/// the published pack. Held only while something uses it, like the pack
/// itself: kept for good, it would hold an answer of "nothing published"
/// until the app restarts.
final lakeLocatorNowProvider = FutureProvider.autoDispose<LakeLocator?>((
  ref,
) async {
  // Watched as a state, not awaited: a pack still loading must not hold up
  // the answer. A pack that gives no locator (outlines unusable, a changed
  // manifest being fetched again) leaves the kept copy to answer.
  final live = ref.watch(lakeLocatorProvider).value;
  if (live != null) return live;
  try {
    return await ref.watch(lakeKeptLocatorProvider.future);
  } on Object catch (e) {
    _log.warning('Kept lake pack unreadable', error: e);
    return null;
  }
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
