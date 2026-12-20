import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/data/lake_pack_client.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/services/lake_locator.dart';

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
/// Only a result that will not change on its own is kept once nothing
/// listens: a manifest, nothing published, or a schema this build does not
/// know. A network failure stays an error, retried while a screen listens
/// ([lakePackRetry]); it and an unusable file (a proxy's block page, a wrong
/// file at the URL) are dropped with the last listener, so the next screen
/// fetches again instead of finding the pack off until the app restarts.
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
    keep = true;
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
    _log.warning('Lake outlines unusable: $e');
    return null;
  } finally {
    if (!keep) link.close();
  }
}, retry: lakePackRetry);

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
