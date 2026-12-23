import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/application/lake_tile_providers.dart';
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

/// The lakes kept for offline use, by id; lakes without a copy are absent.
/// A copy is told apart by the manifest entry kept beside it
/// ([LakeOfflineStore.offlineManifest]): of the published revision it is
/// current, of another one outdated (it still serves the lake offline until
/// a download updates it). Empty without a manifest or an offline store.
/// Held only while a screen shows it, so it does not hold the manifest for
/// the rest of the session.
///
/// Copies of waters the published manifest renamed or dropped are removed,
/// and so are their stopped downloads: the lake map and the offline list
/// show the published lakes only, so nothing else would ever remove them.
/// Only against a release fetched in this run of the app
/// ([LakeCoverageNotifier.isFetched]), never the coverage kept from an
/// earlier one, and best effort: the list must not fail because the sweep
/// did.
final lakeOfflineLakesProvider =
    FutureProvider.autoDispose<Map<String, LakeOfflineState>>((ref) async {
      // Taken before the first await: a list read once may be disposed
      // before it finishes, and its ref is unusable then.
      final coverage = ref.read(lakeLocatorProvider.notifier);
      final repositoryLater = ref.read(lakeTileRepositoryProvider.future)
        ..ignore();
      final manifest = await ref.watch(lakeScreenManifestProvider.future);
      if (manifest == null) return const {};
      final store = await ref.watch(lakeOfflineStoreProvider.future);
      if (store == null) return const {};
      // Read from the store, not through a provider: a folder that cannot be
      // listed would leave that provider retrying, and the list waiting.
      final LakePackManifest? offline;
      try {
        offline = await store.offlineManifest();
      } on FileSystemException catch (e) {
        _log.warning('Could not list the offline lakes', error: e);
        return const {};
      }
      final copies = offline?.waters ?? const <LakeWater>[];
      final published = {for (final w in manifest.waters) w.id: w};
      if (coverage.isFetched(manifest)) {
        final orphans = {
          for (final copy in copies) copy.id,
          ...await _partialLakes(store),
        }.difference(published.keys.toSet());
        if (orphans.isNotEmpty) {
          await _removeOrphans(await repositoryLater, orphans);
          if (ref.mounted) ref.invalidate(offlineLakeCopyProvider);
        }
      }
      return {
        for (final copy in copies)
          if (published[copy.id] case final water?)
            copy.id: copy.asset.sha256 == water.asset.sha256
                ? LakeOfflineState.current
                : LakeOfflineState.outdated,
      };
    });

/// The lakes with a stopped download in [store]; none when they cannot be
/// listed.
Future<Set<String>> _partialLakes(LakeOfflineStore store) async {
  try {
    return (await store.partialBytes()).keys.toSet();
  } on FileSystemException catch (e) {
    _log.warning('Could not list the partial lake downloads', error: e);
    return const {};
  }
}

/// Removes what is kept of the lakes [ids], which are no longer published.
/// Best effort: what is left goes with a later sweep.
Future<void> _removeOrphans(
  LakeTileRepository? repository,
  Set<String> ids,
) async {
  for (final id in ids) {
    try {
      await repository?.removeOfflineLake(id);
    } on Object catch (e) {
      _log.warning(
        'Could not remove an offline lake no longer published',
        error: e,
      );
    }
  }
}

/// Bytes kept of lake downloads that stopped before their end, by lake id
/// (see [LakeOfflineStore.partialBytes]): hundreds of megabytes at worst, so
/// the list shows them and lets the diver delete them. Empty when they cannot
/// be listed.
final lakePartialDownloadsProvider =
    FutureProvider.autoDispose<Map<String, int>>((ref) async {
      final store = await ref.watch(lakeOfflineStoreProvider.future);
      try {
        return await store?.partialBytes() ?? const {};
      } on FileSystemException catch (e) {
        _log.warning('Could not list the partial lake downloads', error: e);
        return const {};
      }
    });

/// Bytes the lake map keeps on this device: tiles cached while viewing, and
/// whole lakes downloaded for offline use (partial downloads included).
typedef LakeStorageUsage = ({int cacheBytes, int offlineBytes});

/// Held only while a screen shows it: viewing a lake adds tiles without
/// telling, so each opening of the page measures again.
final lakeStorageUsageProvider = FutureProvider.autoDispose<LakeStorageUsage>((
  ref,
) async {
  // Both watched before the first await: a usage read once may be disposed
  // before it finishes, and its ref is unusable then.
  final cacheLater = ref.watch(lakeTileCacheProvider.future);
  final storeLater = ref.watch(lakeOfflineStoreProvider.future)..ignore();
  final cache = await cacheLater;
  final store = await storeLater;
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
    // Shown before the storage is opened, which may take a while to fail.
    _set(water.id, LakeDownloadProgress(0, water.asset.size));
    try {
      final LakeTileRepository? repository;
      final LakeOfflineStore? store;
      try {
        repository = await ref.read(lakeTileRepositoryProvider.future);
        store = await ref.read(lakeOfflineStoreProvider.future);
      } on Object catch (e) {
        _log.warning('Lake storage unavailable', error: e);
        return LakeDownloadFailure.storage;
      }
      if (repository == null || store == null) {
        return LakeDownloadFailure.storage;
      }
      final LakePackManifest? manifest;
      try {
        manifest = await ref.read(lakeScreenManifestProvider.future);
      } on Object {
        return LakeDownloadFailure.network;
      }
      // The lake is downloaded with its manifest entry, which a published
      // manifest has. Its outlines, which place the diver's sites in the
      // lake offline, are kept with the coverage (LakePackCoverageStore).
      if (manifest == null) return LakeDownloadFailure.network;
      // Reading moves over to the copy, and older revisions go.
      await repository.downloadOffline(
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
      return null;
    } on LakeDownloadException catch (e) {
      return e.reason;
    } finally {
      _cancelled.remove(water.id);
      state = {
        for (final e in state.entries)
          if (e.key != water.id) e.key: e.value,
      };
      _invalidateOffline();
    }
  }

  /// Stops the download of lake [waterId] at its next chunk; what is on disk
  /// stays, so a new download resumes from there.
  void cancel(String waterId) {
    if (state.containsKey(waterId)) _cancelled.add(waterId);
  }

  /// Removes the offline copy of [water] (every revision); the lake is read
  /// over the network again. Takes a partial download with it. False when a
  /// file could not be deleted (in use) or the storage could not be opened;
  /// it goes with a later removal.
  Future<bool> remove(LakeWater water) async {
    try {
      final repository = await ref.read(lakeTileRepositoryProvider.future);
      await repository?.removeOffline(water);
      return true;
    } on Object catch (e) {
      _log.warning('Could not remove an offline lake', error: e);
      return false;
    } finally {
      _invalidateOffline();
    }
  }

  /// What a download or a removal changes: the offline entries, the lakes
  /// listed as offline and the bytes they take.
  void _invalidateOffline() {
    ref
      ..invalidate(offlineLakeCopyProvider)
      ..invalidate(lakeOfflineLakesProvider)
      ..invalidate(lakePartialDownloadsProvider)
      ..invalidate(lakeStorageUsageProvider);
  }

  /// Removes every tile cached while viewing lakes. False when some could
  /// not be removed (in use, or the cache could not be opened); what is left
  /// stays counted.
  Future<bool> clearCache() async {
    try {
      final cache = await ref.read(lakeTileCacheProvider.future);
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
