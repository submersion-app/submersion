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

/// The published lake pack manifest; null when none is published, its
/// schema is too new or broken, or on the web (release assets send no CORS
/// headers, issue #1511). Network failures stay errors, so Riverpod retries
/// them instead of keeping the pack off until the app restarts. Reading it
/// takes the captions of the pack's sources, so a cached lake grid names
/// its survey without waiting for a resolve.
final lakePackManifestProvider = FutureProvider<LakePackManifest?>((ref) async {
  if (kIsWeb) return null;
  try {
    final manifest = await ref.watch(lakePackClientProvider).fetchManifest();
    if (manifest != null) registerLakePackCaptions(manifest);
    return manifest;
  } on LakePackException catch (e) {
    if (_transient(e)) rethrow;
    _log.warning('Lake pack manifest unusable: $e');
    return null;
  }
});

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
});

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
