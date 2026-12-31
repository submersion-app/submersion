import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/bathymetry/application/bathymetry_providers.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/application/lake_tile_providers.dart';
import 'package:submersion/features/lake_map/data/lake_pack_client.dart';
import 'package:submersion/features/lake_map/data/lake_pack_source.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_offline_store.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_tile_repository.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';

const _log = LoggerService('lakeOffline');

/// How a lake is kept for offline use.
enum LakeOfflineState {
  /// The current revision is on the device.
  current,

  /// An older revision is on the device: it still serves the lake offline,
  /// and a download updates it.
  outdated,
}

/// The lakes the offline section lists: the lake pack's, or, while this
/// device knows no coverage (a release this build cannot read or reach, a
/// withdrawn pack), the lakes downloaded here, read from the entries kept
/// beside their archives, so their space can still be given back (review on
/// #5739). Fails only when the release could not be reached and there are
/// none.
final lakeOfflineListProvider = FutureProvider<LakePackManifest?>((ref) async {
  try {
    final pack = await ref.watch(lakePackManifestProvider.future);
    if (pack != null) return pack;
  } on Object {
    final here = await ref.watch(offlineLakesProvider.future);
    if (here == null) rethrow;
    return here;
  }
  return ref.watch(offlineLakesProvider.future);
}, retry: noLakePackRetry);

/// The lakes kept for offline use, by id; lakes without a copy are absent.
/// Empty without a manifest or an offline store.
final lakeOfflineLakesProvider = FutureProvider<Map<String, LakeOfflineState>>((
  ref,
) async {
  final manifest = await ref.watch(lakeOfflineListProvider.future);
  final store = await ref.watch(lakeOfflineStoreProvider.future);
  if (manifest == null || store == null) return const {};
  // Settled by now: the list waits for it.
  final pack = ref.watch(lakePackManifestProvider).value;
  // Copies of lakes the pack no longer has, and stopped downloads of replaced
  // revisions, would have no row to be removed from: they go here, before the
  // rows are listed. Only against the pack itself: the lakes on the device
  // are not a list of what is published.
  if (pack != null && pack.waters.isNotEmpty) {
    await store.removeUnknown(pack.waters);
  }
  return _offlineStates(manifest, store);
}, retry: noLakePackRetry);

/// Bytes of each lake's unfinished download, by id, so the settings can
/// resume it or remove it; lakes without one are absent.
final lakePartialDownloadsProvider = FutureProvider<Map<String, int>>((
  ref,
) async {
  final manifest = await ref.watch(lakeOfflineListProvider.future);
  final store = await ref.watch(lakeOfflineStoreProvider.future);
  if (manifest == null || store == null) return const {};
  return _partialBytes(manifest, store);
}, retry: noLakePackRetry);

/// How each lake of [manifest] with a copy in [store] is kept.
Future<Map<String, LakeOfflineState>> _offlineStates(
  LakePackManifest manifest,
  LakeOfflineStore store,
) async {
  final here = await store.lakesHere();
  final states = <String, LakeOfflineState>{};
  for (final water in manifest.waters) {
    if (!here.contains(water.id)) continue;
    if (await store.fileFor(water) != null) {
      states[water.id] = LakeOfflineState.current;
    } else if (await store.hasArchive(water)) {
      states[water.id] = LakeOfflineState.outdated;
    }
  }
  return states;
}

/// Bytes of each unfinished download in [store] of a lake of [manifest].
Future<Map<String, int>> _partialBytes(
  LakePackManifest manifest,
  LakeOfflineStore store,
) async {
  final here = await store.lakesHere();
  return {
    for (final water in manifest.waters)
      if (here.contains(water.id))
        if (await store.partialBytes(water) case final bytes when bytes > 0)
          water.id: bytes,
  };
}

/// [lakeOfflineLakesProvider], read against the coverage this device
/// already knows and nothing else; empty while none is known.
///
/// For a row in a list the diver did not open to see lakes: a search of
/// the whole site catalogue lists the lakes it finds, and a diver looking
/// for a dive site has not asked for the lake pack. [lakeOfflineLakesProvider]
/// reads the pack's manifest, and reading that starts a due check of the
/// published release; this one starts none. A download or a removal still
/// checks, and reads this again when it ends.
final lakeKnownOfflineLakesProvider =
    FutureProvider.autoDispose<Map<String, LakeOfflineState>>((ref) async {
      // Both watched before anything is awaited.
      final located = ref.watch(lakeLocatorProvider.future);
      final opened = ref.watch(lakeOfflineStoreProvider.future);
      final manifest = (await located)?.manifest;
      final store = await opened;
      if (manifest == null || store == null) return const {};
      return _offlineStates(manifest, store);
    }, retry: noLakePackRetry);

/// [lakePartialDownloadsProvider], read as [lakeKnownOfflineLakesProvider]
/// reads: against the known coverage, starting no check.
final lakeKnownPartialDownloadsProvider =
    FutureProvider.autoDispose<Map<String, int>>((ref) async {
      final located = ref.watch(lakeLocatorProvider.future);
      final opened = ref.watch(lakeOfflineStoreProvider.future);
      final manifest = (await located)?.manifest;
      final store = await opened;
      if (manifest == null || store == null) return const {};
      return _partialBytes(manifest, store);
    }, retry: noLakePackRetry);

/// Bytes the lake map keeps on this device: tiles cached while viewing, and
/// whole lakes downloaded for offline use (partial downloads included).
typedef LakeStorageUsage = ({int cacheBytes, int offlineBytes});

final lakeStorageUsageProvider = FutureProvider<LakeStorageUsage>((ref) async {
  final cache = await ref.watch(lakeTileCacheProvider.future);
  final store = await ref.watch(lakeOfflineStoreProvider.future);
  return (
    cacheBytes: await cache?.sizeBytes() ?? 0,
    offlineBytes: await store?.sizeBytes() ?? 0,
  );
});

/// One running lake download: bytes on disk of the archive's total.
class LakeDownloadProgress {
  const LakeDownloadProgress(this.received, this.total);

  final int received;
  final int total;

  /// 0..1, or null while the size is unknown.
  double? get fraction =>
      total <= 0 ? null : (received / total).clamp(0.0, 1.0).toDouble();
}

/// The running offline downloads by lake id, and the actions on offline
/// lakes and the tile cache (issue #5327). Downloads go on when the
/// settings page closes; the state lives as long as the app.
class LakeDownloadsNotifier
    extends Notifier<Map<String, LakeDownloadProgress>> {
  final Set<String> _cancelled = {};

  @override
  Map<String, LakeDownloadProgress> build() => const {};

  /// Downloads [water] for offline use. Returns null when done, or why it
  /// failed ([LakeDownloadFailure.cancelled] after [cancel]).
  Future<LakeDownloadFailure?> download(LakeWater water) async {
    if (state.containsKey(water.id)) return null; // already running
    _cancelled.remove(water.id);
    _set(water.id, LakeDownloadProgress(0, water.asset.size));
    try {
      try {
        final store = await openLakeOfflineStore(ref);
        if (store == null) return LakeDownloadFailure.storage;
        // The manifest the water was listed from: its entry is kept beside
        // the archive, so the lake opens on a cold start offline.
        final manifest = await ref.read(lakePackManifestProvider.future);
        if (manifest == null) return LakeDownloadFailure.network;
        await store.download(
          water,
          manifest: manifest,
          onProgress: (received, total) {
            // A step per half percent: a chunk arrives every few kilobytes,
            // and a rebuild for each would keep the page busy for nothing.
            final shown = state[water.id]?.received ?? 0;
            if (received - shown >= total / 200 || received >= total) {
              _set(water.id, LakeDownloadProgress(received, total));
            }
          },
          cancelled: () => _cancelled.contains(water.id),
        );
        await _useNewCopy(water, store);
        return null;
      } on LakeDownloadException catch (e) {
        return e.reason;
      } on LakePackException {
        // No manifest to list the lake under: the connection is down.
        return LakeDownloadFailure.network;
      } on Object catch (e) {
        // Anything else (the folder unreadable, ...) is still reported to
        // the diver rather than escaping the button's handler.
        _log.warning('Lake download failed', error: e);
        return LakeDownloadFailure.storage;
      }
    } finally {
      _cancelled.remove(water.id);
      state = {
        for (final e in state.entries)
          if (e.key != water.id) e.key: e.value,
      };
      _readAgain();
    }
  }

  /// What is on the device changed: every read of it is made again.
  void _readAgain() {
    ref
      ..invalidate(lakeOfflineLakesProvider)
      ..invalidate(lakePartialDownloadsProvider)
      ..invalidate(lakeKnownOfflineLakesProvider)
      ..invalidate(lakeKnownPartialDownloadsProvider)
      ..invalidate(lakeStorageUsageProvider)
      ..invalidate(offlineLakeCopyProvider)
      ..invalidate(offlineLakesProvider);
  }

  /// Stops the download of lake [waterId] at its next chunk; what is on disk
  /// stays, so a new download resumes from there.
  void cancel(String waterId) {
    if (state.containsKey(waterId)) _cancelled.add(waterId);
  }

  /// Removes the offline copy of [water]; the lake is read over the network
  /// again. False when a file could not be removed (held open by another
  /// program on Windows, say): what is left stays listed and counted, and
  /// the diver can try again.
  Future<bool> remove(LakeWater water) async {
    var removed = true;
    try {
      final store = await openLakeOfflineStore(ref);
      if (store != null) {
        // No reader may hold the file while it goes: a file in use cannot be
        // deleted on Windows.
        await _withoutReaders(water, () => store.remove(water));
      }
    } on Object catch (e) {
      _log.warning('Could not remove an offline lake', error: e);
      removed = false;
    }
    // Even after a partial removal: the rows show what is left.
    await _dropStaleGrids();
    _readAgain();
    return removed;
  }

  /// Reads the lake from its new copy from now on, and removes the older
  /// revisions the download could not delete while they were in use. Best
  /// effort: the download itself is done.
  Future<void> _useNewCopy(LakeWater water, LakeOfflineStore store) async {
    try {
      await _withoutReaders(water, () => store.removeStale(water));
    } on Object catch (e) {
      _log.warning('Could not tidy up after a lake download', error: e);
    }
    await _dropStaleGrids();
  }

  /// Runs [change] on [water]'s offline files with no reader of the lake
  /// open (see [LakeTileRepository.whileClosed]).
  Future<void> _withoutReaders(
    LakeWater water,
    Future<void> Function() change,
  ) async {
    LakeTileRepository? repository;
    try {
      repository = await ref.read(lakeTileRepositoryProvider.future);
    } on Object {
      repository = null; // nothing open to close
    }
    if (repository == null) return change();
    return repository.whileClosed(water, change);
  }

  /// Drops cached bathymetry grids of lake revisions no longer current, the
  /// rows and what is held in memory: a grid read from an outdated offline
  /// copy is cached under that copy's revision, and once the current archive
  /// is on the device, or the copy is gone, every view reads the lake afresh
  /// (review on #5739). Best effort: the sweep on the next coverage change
  /// catches what this misses. Against the coverage known on the device,
  /// which is the newest release this device fetched, as the repository's own
  /// sweep is.
  Future<void> _dropStaleGrids() async {
    try {
      final manifest = await ref.read(lakePackManifestProvider.future);
      final grids = ref.read(bathymetryRepositoryProvider);
      if (manifest == null || grids == null) return;
      await grids.clearStaleLakePackRows(
        LakePackSource.gridSourceIds(manifest),
      );
      // After the rows, or a view would read its old grid back from them.
      ref
        ..invalidate(bathymetryGridProvider)
        ..invalidate(mapBathymetryGridProvider)
        ..invalidate(bathymetryPatchGridProvider);
    } on Object catch (e) {
      _log.warning('Could not drop stale lake grids', error: e);
    }
  }

  /// Removes every tile cached while viewing lakes. False when some could
  /// not be removed (in use, or no storage folder); what is left stays
  /// counted.
  Future<bool> clearCache() async {
    try {
      final cache = await openLakeTileCache(ref);
      await cache?.clear();
      return true;
    } on Object catch (e) {
      _log.warning('Could not clear the lake tile cache', error: e);
      return false;
    } finally {
      ref.invalidate(lakeStorageUsageProvider);
    }
  }

  void _set(String waterId, LakeDownloadProgress progress) {
    state = {...state, waterId: progress};
  }
}

final lakeDownloadsProvider =
    NotifierProvider<LakeDownloadsNotifier, Map<String, LakeDownloadProgress>>(
      LakeDownloadsNotifier.new,
    );
