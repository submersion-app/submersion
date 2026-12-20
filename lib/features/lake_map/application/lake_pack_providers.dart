import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/data/lake_pack_client.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/services/lake_locator.dart';

final _log = LoggerService.forClass(LakePackClient);

final lakePackClientProvider = Provider<LakePackClient>((ref) {
  final client = LakePackClient();
  ref.onDispose(client.close);
  return client;
});

/// How long to wait before asking for the lake pack again after a failure
/// worth retrying (no connection, a server error); null to give up.
///
/// Riverpod's own policy stops after ten tries, about 40 seconds, and these
/// providers live as long as the app, so a diver who opened it on a boat
/// with no signal would keep no lake pack after the signal came back.
/// Transient failures are retried for as long as they last, at most a
/// minute apart; anything else is not retried.
@visibleForTesting
Duration? lakePackRetry(int retryCount, Object error) {
  if (error is! LakePackException || !_transient(error)) return null;
  return retryCount < 9
      ? Duration(milliseconds: 200 << retryCount)
      : const Duration(minutes: 1);
}

/// The published lake pack manifest; null when none is published, its
/// schema is too new or broken, or on the web (release assets send no CORS
/// headers, issue #1511). Network failures stay errors and are retried by
/// [lakePackRetry], so the pack turns up once a connection does.
final lakePackManifestProvider = FutureProvider<LakePackManifest?>((ref) async {
  if (kIsWeb) return null;
  try {
    return await ref.watch(lakePackClientProvider).fetchManifest();
  } on LakePackException catch (e) {
    if (_transient(e)) rethrow;
    _log.warning('Lake pack manifest unusable: $e');
    return null;
  }
}, retry: lakePackRetry);

/// Finds the lake of a point; null without a manifest or usable outlines.
final lakeLocatorProvider = FutureProvider<LakeLocator?>((ref) async {
  final manifest = await ref.watch(lakePackManifestProvider.future);
  if (manifest == null) return null;
  try {
    final outlines = await ref
        .watch(lakePackClientProvider)
        .fetchOutlines(manifest);
    return LakeLocator(manifest: manifest, outlines: outlines);
  } on LakePackException catch (e) {
    if (_transient(e)) rethrow;
    _log.warning('Lake outlines unusable: $e');
    return null;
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

bool _transient(LakePackException e) =>
    e.reason == LakePackFailure.network ||
    e.reason == LakePackFailure.httpStatus;
