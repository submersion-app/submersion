import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/application/lake_tile_providers.dart';
import 'package:submersion/features/lake_map/data/lake_pack_client.dart';
import 'package:submersion/features/lake_map/data/tiles/lake_offline_store.dart';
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
/// Copies of waters the published manifest renamed or dropped are removed:
/// the lake map opens the published lakes only, so nothing else would ever
/// remove them. Only against a manifest from the network, never the copy
/// read from disk, and best effort: the list must not fail because the
/// sweep did.
final lakeOfflineLakesProvider =
    FutureProvider.autoDispose<Map<String, LakeOfflineState>>((ref) async {
      // Taken before the first await: a list read once may be disposed
      // before it finishes, and its ref is unusable then.
      final client = ref.watch(lakePackClientProvider);
      final repositoryLater = ref.read(lakeTileRepositoryProvider.future)
        ..ignore();
      final manifest = await ref.watch(lakePackManifestProvider.future);
      if (manifest == null) return const {};
      final store = await ref.watch(lakeOfflineStoreProvider.future);
      if (store == null) return const {};
      // Read from the store, not offlineLakesProvider: a folder that cannot
      // be listed would leave that provider retrying, and the list waiting.
      final LakePackManifest? offline;
      try {
        offline = await store.offlineManifest();
      } on FileSystemException catch (e) {
        _log.warning('Could not list the offline lakes', error: e);
        return const {};
      }
      final published = {for (final w in manifest.waters) w.id: w};
      final states = <String, LakeOfflineState>{};
      final orphans = <LakeWater>[];
      for (final copy in offline?.waters ?? const <LakeWater>[]) {
        final water = published[copy.id];
        if (water == null) {
          orphans.add(copy);
        } else {
          states[copy.id] = copy.asset.sha256 == water.asset.sha256
              ? LakeOfflineState.current
              : LakeOfflineState.outdated;
        }
      }
      if (orphans.isNotEmpty && !client.isKeptCopy(manifest)) {
        final repository = await repositoryLater;
        for (final orphan in orphans) {
          try {
            await repository?.removeOffline(orphan);
          } on Object catch (e) {
            _log.warning(
              'Could not remove an offline lake no longer published',
              error: e,
            );
          }
        }
        if (ref.mounted) ref.invalidate(offlineLakesProvider);
      }
      return states;
    });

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
    final repository = await ref.read(lakeTileRepositoryProvider.future);
    final store = await ref.read(lakeOfflineStoreProvider.future);
    if (repository == null || store == null) {
      return LakeDownloadFailure.storage;
    }
    _cancelled.remove(water.id);
    _set(water.id, LakeDownloadProgress(0, water.asset.size));
    try {
      final LakePackManifest? manifest;
      try {
        manifest = await ref.read(lakePackManifestProvider.future);
      } on Object {
        return LakeDownloadFailure.network;
      }
      // The lake is downloaded with its manifest entry, which a published
      // manifest has.
      if (manifest == null) return LakeDownloadFailure.network;
      // The outlines place the diver's sites in the lake: without a kept
      // copy, a lake opened offline has its terrain but no site markers and
      // no site list. Kept and verified first, so a lake never shows as
      // offline without them.
      final outlinesFailure = await _keepOutlines(manifest);
      if (outlinesFailure != null) return outlinesFailure;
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

  /// Fetches [manifest]'s outlines and makes sure a verified copy is kept
  /// on disk for use offline. Returns null when it is, or why not.
  Future<LakeDownloadFailure?> _keepOutlines(LakePackManifest manifest) async {
    final client = ref.read(lakePackClientProvider);
    try {
      await client.fetchOutlines(manifest);
    } on LakePackException catch (e) {
      // Gone or replaced at the URL, while a verified copy for this manifest
      // is on disk: that copy places the sites offline as well.
      if (LakePackClient.replacedOrGone(e) &&
          await client.keepsOutlines(manifest)) {
        return null;
      }
      return switch (e.reason) {
        LakePackFailure.network => LakeDownloadFailure.network,
        LakePackFailure.httpStatus ||
        LakePackFailure.missing => LakeDownloadFailure.httpStatus,
        _ => LakeDownloadFailure.checksumMismatch,
      };
    }
    // Keeping is best effort in the client; offline it has to be there.
    if (!await client.keepsOutlines(manifest)) {
      return LakeDownloadFailure.storage;
    }
    // A locator that could not read the outlines before can place the
    // diver's sites now. One nobody has read yet is left alone.
    for (final locator in [lakeLocatorProvider, lakeKeptLocatorProvider]) {
      if (ref.exists(locator) && ref.read(locator).value == null) {
        ref.invalidate(locator);
      }
    }
    return null;
  }

  /// Stops the download of lake [waterId] at its next chunk; what is on disk
  /// stays, so a new download resumes from there.
  void cancel(String waterId) {
    if (state.containsKey(waterId)) _cancelled.add(waterId);
  }

  /// Removes the offline copy of [water] (every revision); the lake is read
  /// over the network again. False when a file could not be deleted (in
  /// use); it goes with a later removal.
  Future<bool> remove(LakeWater water) async {
    try {
      final repository = await ref.read(lakeTileRepositoryProvider.future);
      await repository?.removeOffline(water);
      return true;
    } on LakeDownloadException catch (e) {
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
      ..invalidate(offlineLakesProvider)
      ..invalidate(lakeOfflineLakesProvider)
      ..invalidate(lakeStorageUsageProvider);
  }

  /// Removes every tile cached while viewing lakes. False when some could
  /// not be removed (in use); what is left stays counted.
  Future<bool> clearCache() async {
    try {
      final cache = await ref.read(lakeTileCacheProvider.future);
      await cache?.clear();
      return true;
    } on FileSystemException {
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
