import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/storage/cache_location.dart';
import 'package:submersion/core/services/storage/device_storage_service.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_offline_store.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_cache.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_repository.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';

const _log = LoggerService('lakeTiles');

/// Lake tiles fetched over the network, on disk (issue #1511); null on the
/// web, which reads no lake pack.
///
/// Not retried in the background, nor are the store and the repository
/// below: a retried failure counts as loading, so the lake screens would
/// show a spinner in place of their own retry.
final lakeTileCacheProvider = FutureProvider<LakeTileCache?>((ref) async {
  if (kIsWeb) return null;
  return LakeTileCache((await cacheLocation()).lakeTiles);
}, retry: (_, _) => null);

/// Lakes downloaded for offline use (issue #1511); null on the web.
///
/// Opening it makes sure the root exists and is excluded from device
/// backups: an archive can be hundreds of megabytes, and it is downloaded
/// again on a new device.
final lakeOfflineStoreProvider = FutureProvider<LakeOfflineStore?>((ref) async {
  if (kIsWeb) return null;
  final root = (await cacheLocation()).lakeOffline;
  try {
    await root.create(recursive: true);
  } on FileSystemException catch (e) {
    // No offline lakes here; network tiles still work.
    _log.warning('Offline lakes unavailable', error: e);
    return null;
  }
  await ref.read(deviceStorageServiceProvider).excludeFromBackup(root.path);
  final store = LakeOfflineStore(root);
  ref.onDispose(store.close);
  return store;
}, retry: (_, _) => null);

/// The lakes downloaded on this device and the sources they credit, read
/// without the network (issue #1511): the published manifest needs a
/// connection, so a cold start offline finds its lakes here. Null on the web
/// or with none downloaded; invalidate it after a download or a removal.
final offlineLakesProvider = FutureProvider<LakePackManifest?>((ref) async {
  final store = await ref.watch(lakeOfflineStoreProvider.future);
  return store?.offlineManifest();
});

/// The copy of one lake downloaded on this device, by lake id (issue #1511);
/// null without one, or on the web. Invalidate it after a download or a
/// removal.
///
/// A lake is read from its copy, drawn with the copy's own box, zoom range
/// and reference level, even when the published release has moved on: the
/// copy is there without a connection, and the settings offer the update.
/// So a view waits for this answer before it picks the archive to read.
final offlineLakeCopyProvider = FutureProvider.family<LakeWater?, String>((
  ref,
  waterId,
) async {
  final store = await ref.watch(lakeOfflineStoreProvider.future);
  return store?.copyOf(waterId);
});

/// Reads lake tiles from the cache, an offline copy or the network; null on
/// the web.
final lakeTileRepositoryProvider = FutureProvider<LakeTileRepository?>((
  ref,
) async {
  final cache = await ref.watch(lakeTileCacheProvider.future);
  if (cache == null) return null;
  final offline = await ref.watch(lakeOfflineStoreProvider.future);
  final repository = LakeTileRepository(cache: cache, offline: offline);
  ref.onDispose(repository.close);
  return repository;
}, retry: (_, _) => null);
