import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/data/lake_pack_client.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/services/lake_locator.dart';

final _log = LoggerService.forClass(LakePackClient);

final lakePackClientProvider = Provider<LakePackClient>(
  (ref) => LakePackClient(),
);

/// The published lake pack manifest; null when none is published, offline,
/// or on the web (release assets send no CORS headers, issue #1511).
final lakePackManifestProvider = FutureProvider<LakePackManifest?>((ref) async {
  if (kIsWeb) return null;
  try {
    return await ref.watch(lakePackClientProvider).fetchManifest();
  } on LakePackException catch (e) {
    _log.warning('Lake pack manifest unavailable: $e');
    return null;
  }
});

/// Finds the lake of a point; null without a manifest or outlines.
final lakeLocatorProvider = FutureProvider<LakeLocator?>((ref) async {
  final manifest = await ref.watch(lakePackManifestProvider.future);
  if (manifest == null) return null;
  try {
    final outlines = await ref
        .watch(lakePackClientProvider)
        .fetchOutlines(manifest);
    return LakeLocator(manifest: manifest, outlines: outlines);
  } on LakePackException catch (e) {
    _log.warning('Lake outlines unavailable: $e');
    return null;
  }
});

/// The lake pack water a point (a dive site) lies in or next to.
final lakeAtProvider = FutureProvider.family<LakeWater?, GeoPoint>((
  ref,
  point,
) async {
  final locator = await ref.watch(lakeLocatorProvider.future);
  return locator?.waterAt(point);
});
