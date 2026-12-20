import 'dart:io';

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
/// schema is too new or broken, or on the web (release assets send no CORS
/// headers, issue #1511). Network failures stay errors, so Riverpod retries
/// them instead of keeping the pack off until the app restarts.
final lakePackManifestProvider = FutureProvider<LakePackManifest?>((ref) async {
  if (kIsWeb) return null;
  try {
    final manifest = await ref.watch(lakePackClientProvider).fetchManifest();
    if (manifest != null) rememberLakePackCaptions(manifest);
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
/// network: the published pack once it has loaded, else the copy kept on
/// disk (null without one, or when it cannot be read). Rebuilds when the
/// pack loads, so what depends on it answers again with the published pack.
final lakeLocatorNowProvider = FutureProvider<LakeLocator?>((ref) async {
  // Watched as a state, not awaited: a pack still loading must not hold up
  // the answer.
  final live = ref.watch(lakeLocatorProvider);
  if (live.hasValue) return live.value;
  try {
    return await ref.watch(lakeKeptLocatorProvider.future);
  } on Object catch (e) {
    _log.warning('Kept lake pack unreadable', error: e);
    return null;
  }
});

bool _transient(LakePackException e) =>
    e.reason == LakePackFailure.network ||
    e.reason == LakePackFailure.httpStatus;
