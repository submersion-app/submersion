import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/storage/cache_location.dart';
import 'package:submersion/core/services/storage/device_storage_service.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_offline_store.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_cache.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_repository.dart';

const _log = LoggerService('lakeTiles');

/// Lake tiles fetched over the network, on disk (issue #1511); null on the
/// web, which reads no lake pack.
final lakeTileCacheProvider = FutureProvider<LakeTileCache?>((ref) async {
  if (kIsWeb) return null;
  return LakeTileCache((await cacheLocation()).lakeTiles);
});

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
});
