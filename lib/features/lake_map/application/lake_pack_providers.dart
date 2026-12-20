import 'dart:io';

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
/// schema is too new, or on the web (release assets send no CORS headers,
/// issue #1511). Every other failure stays an error, so Riverpod retries it
/// instead of keeping the pack off until the app restarts: a network
/// failure, and a page that is no manifest, which is what a captive portal
/// answers. Turned off for the session, the pack would let other sources'
/// grids be cached as final for its lakes.
final lakePackManifestProvider = FutureProvider<LakePackManifest?>((ref) async {
  if (kIsWeb) return null;
  try {
    return await ref.watch(lakePackClientProvider).fetchManifest();
  } on LakePackException catch (e) {
    if (e.reason != LakePackFailure.unsupportedFormat) rethrow;
    _log.warning('Lake pack manifest unusable: $e');
    return null;
  }
});

/// Finds the lake of a point; null without a manifest or usable outlines.
/// Outlines that match the manifest's checksum but do not parse are broken
/// for good (null); every other failure, a portal's page among them (it
/// fails the checksum), stays an error that Riverpod retries.
final lakeLocatorProvider = FutureProvider<LakeLocator?>((ref) async {
  final manifest = await ref.watch(lakePackManifestProvider.future);
  if (manifest == null) return null;
  try {
    final outlines = await ref
        .watch(lakePackClientProvider)
        .fetchOutlines(manifest);
    return LakeLocator(manifest: manifest, outlines: outlines);
  } on LakePackException catch (e) {
    if (e.reason != LakePackFailure.malformed) rethrow;
    _log.warning('Lake outlines unusable: $e');
    return null;
  }
});

/// Extents of the waters the pack is known to have, read without the
/// network: from every manifest kept on disk (a newer one waiting for its
/// outlines may bring lakes the kept pair lacks), else
/// [lakePackFallbackCoverage]. Read once a session; empty on the web, which
/// reads no lake pack.
final lakeKnownWatersProvider = FutureProvider<List<LakeBbox>>((ref) async {
  if (kIsWeb) return const [];
  final kept = await ref.watch(lakePackClientProvider).keptManifests();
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
