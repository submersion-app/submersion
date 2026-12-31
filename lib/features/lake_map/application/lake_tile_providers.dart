import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/storage/cache_location.dart';
import 'package:submersion/core/services/storage/device_storage_service.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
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
/// show a spinner in place of their own retry. They keep a failure until it
/// is asked for again; what has no retry of its own opens them with
/// [openLakeTileCache], [openLakeOfflineStore] and [openLakeTileRepository].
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

/// The copy of one lake downloaded on this device, by lake id (issue #1511),
/// as the manifest entry kept with it: that one water and the sources its
/// data credits. Null without one, or on the web. Invalidate it after a
/// download or a removal.
///
/// A lake is read from its copy even when the published release has moved on:
/// the copy is there without a connection, and the settings offer the update.
/// An older archive is drawn with the copy's own box, zoom range and reference
/// level. So a view waits for this answer before it picks the archive to read.
///
/// The entry follows what is published for the copy's archive, such as a
/// corrected water level, for as long as that archive is the published one.
final offlineLakeCopyProvider =
    FutureProvider.family<LakePackManifest?, String>((ref, waterId) async {
      final store = await ref.watch(lakeOfflineStoreProvider.future);
      if (store == null) return null;
      // The coverage known on the device: never a wait on the pack host.
      final pack = (await ref.watch(lakeLocatorProvider.future))?.manifest;
      final published = pack?.waterById(waterId);
      if (pack != null && published != null) {
        await store.refreshEntry(published, manifest: pack);
      }
      return store.copyEntryOf(waterId);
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

/// [lakeTileRepositoryProvider] for a caller without a retry of its own (a
/// depth grid): a failure left by an earlier read, such as one bad moment
/// while the storage folder was looked up at start, is not answered again
/// for the rest of the session.
Future<LakeTileRepository?> openLakeTileRepository(Ref ref) {
  _forgetFailures(ref);
  return ref.read(lakeTileRepositoryProvider.future);
}

/// [lakeTileCacheProvider], opened again after a failure like
/// [openLakeTileRepository].
Future<LakeTileCache?> openLakeTileCache(Ref ref) {
  _forgetFailures(ref);
  return ref.read(lakeTileCacheProvider.future);
}

/// [lakeOfflineStoreProvider], opened again after a failure like
/// [openLakeTileRepository].
Future<LakeOfflineStore?> openLakeOfflineStore(Ref ref) {
  _forgetFailures(ref);
  return ref.read(lakeOfflineStoreProvider.future);
}

void _forgetFailures(Ref ref) {
  for (final provider in [
    lakeTileCacheProvider,
    lakeOfflineStoreProvider,
    lakeTileRepositoryProvider,
  ]) {
    if (!ref.exists(provider)) continue;
    // One being opened again keeps its old error meanwhile: another caller
    // already waits on it.
    final AsyncValue<Object?> state = ref.read(provider);
    if (state.hasError && !state.isLoading) ref.invalidate(provider);
  }
}
