import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/data/lake_pack_client.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/services/lake_locator.dart';
import 'package:submersion/features/lake_map/domain/services/lake_pack_captions.dart';

final _log = LoggerService.forClass(LakePackClient);

final lakePackClientProvider = Provider<LakePackClient>((ref) {
  final client = LakePackClient();
  ref.onDispose(client.close);
  return client;
});

/// The published lake pack manifest; null when none is published (HTTP 404)
/// or on the web (release assets send no CORS headers, issue #1511).
/// Reading it takes the captions of the pack's sources, so a cached lake
/// grid names its survey without waiting for a resolve.
///
/// A failure stays an error: a network failure is retried, so the pack is
/// not off until the app restarts; a pack that is published but unusable
/// (a schema newer than this build, a broken manifest) is not retried, and
/// the lake pack source then keeps the resolver from caching another
/// source's grid as final for a lake the pack covers. Taken as "no pack",
/// such a grid stayed cached after the pack worked again.
final lakePackManifestProvider = FutureProvider<LakePackManifest?>((ref) async {
  if (kIsWeb) return null;
  try {
    final manifest = await ref.watch(lakePackClientProvider).fetchManifest();
    if (manifest != null) registerLakePackCaptions(manifest);
    return manifest;
  } on LakePackException catch (e) {
    if (!_transient(e)) _log.warning('Lake pack manifest unusable: $e');
    rethrow;
  }
}, retry: lakePackRetry);

/// Finds the lake of a point; null without a manifest. Unusable outlines
/// (a checksum or format failure) are an error that is not retried, as for
/// the manifest.
final lakeLocatorProvider = FutureProvider<LakeLocator?>((ref) async {
  final manifest = await ref.watch(lakePackManifestProvider.future);
  if (manifest == null) return null;
  try {
    final outlines = await ref
        .watch(lakePackClientProvider)
        .fetchOutlines(manifest);
    return LakeLocator(manifest: manifest, outlines: outlines);
  } on LakePackException catch (e) {
    if (!_transient(e)) _log.warning('Lake outlines unusable: $e');
    rethrow;
  }
}, retry: lakePackRetry);

/// Riverpod's retry for the lake pack providers: a network failure is
/// retried as usual, an unusable pack is not (it would fail the same way,
/// downloading the outlines again each time).
Duration? lakePackRetry(int retryCount, Object error) =>
    error is LakePackException && !_transient(error)
    ? null
    : ProviderContainer.defaultRetry(retryCount, error);

/// The lake pack water a point (a dive site) lies in or next to.
final lakeAtProvider = FutureProvider.autoDispose.family<LakeWater?, GeoPoint>((
  ref,
  point,
) async {
  final locator = await ref.watch(lakeLocatorProvider.future);
  return locator?.waterAt(point);
});

bool _transient(LakePackException e) =>
    e.reason == LakePackFailure.network ||
    e.reason == LakePackFailure.httpStatus;
