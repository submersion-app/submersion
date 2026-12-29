import 'dart:io';

import 'package:flutter/widgets.dart';

import 'package:submersion/core/platform/app_directories.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/auto_sync_holds.dart';
import 'package:submersion/features/media/data/services/asset_resolution_service.dart';
import 'package:submersion/features/media/data/services/gallery_asset_reader.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/services/media_location.dart';
import 'package:submersion/features/media_store/data/media_cache_store.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media_store/presentation/providers/kept_copies_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_providers.dart';
import 'package:submersion/features/media/presentation/providers/network_video_providers.dart';
import 'package:submersion/features/media/presentation/providers/resolved_asset_providers.dart';
import 'package:submersion/features/media/presentation/providers/video_color_track_provider.dart';
import 'package:submersion/features/species_id/data/repositories/dive_place_repository.dart';
import 'package:submersion/features/species_id/data/services/dive_species_run.dart';
import 'package:submersion/features/species_id/data/services/media_identification_service.dart';
import 'package:submersion/features/species_id/data/services/run_media_resolvers.dart';
import 'package:submersion/features/species_id/data/services/transient_download_journal.dart';
import 'package:submersion/features/species_id/data/services/transient_downloads.dart';
import 'package:submersion/features/species_id/data/services/video_identification_scan.dart';
import 'package:submersion/features/species_id/domain/entities/dive_species_run_state.dart';
import 'package:submersion/features/species_id/presentation/providers/original_scan_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/photo_here.dart';
import 'package:submersion/features/species_id/presentation/providers/species_id_providers.dart';

/// A video's file for a Find species run (issue #4727): resolved the way
/// playing it would, so a video not on this device is downloaded where
/// playing it would put it. The viewer's own scan never does this; a run
/// is the diver's request to look at everything.
Future<VideoFileReader?> runVideoFileOf(Ref ref, MediaItem item) async {
  final path = await ref.read(resolvedFilePathProvider(item).future);
  if (path == null) return null;
  final access = ref.read(videoFileAccessProvider);
  return readerOfVersion(
    item,
    path,
    <T>(Future<T> Function(String path) read) =>
        access<T>(path: path, bookmarkRef: item.bookmarkRef, read: read),
  );
}

/// Whether a photo library item's original is on this device (issue
/// #4727): found in this device's library, with its original held here
/// rather than only in iCloud. Anything else (not found here, no access, a
/// failed check) a run would download, so it counts as not here.
final libraryOriginalHereProvider = Provider<Future<bool> Function(MediaItem)>(
  (ref) => (item) async {
    try {
      final resolved = await ref
          .read(assetResolutionServiceProvider)
          .resolveAssetId(item);
      final id = resolved.localAssetId;
      if (resolved.status != ResolutionStatus.resolved || id == null) {
        return false;
      }
      return await const PhotoManagerAssetReader().originIsLocal(id);
    } on Object {
      return false;
    }
  },
);

/// Where reading an item for a Find species run may download it to
/// ([downloadSpotsOf]): the media store's cache and the network video cache.
final speciesRunDownloadSpotsProvider =
    Provider<Future<List<DownloadSpot>> Function(MediaItem)>(
      (ref) => (item) async {
        final cache = (await ref.read(mediaStoreRuntimeProvider.future))?.cache;
        return downloadSpotsOf(
          item,
          cached: (hash, kind) async =>
              await cache?.contains(hash, kind) ?? false,
          removeCached: (hash, kind) async => cache?.remove(hash, kind),
          networkVideoFile: (item) async {
            if (!isNetworkVideo(item)) return null;
            final url = Uri.tryParse(item.url!);
            return url == null
                ? null
                : ref.read(networkVideoCacheProvider).cachedFileOf(url);
          },
        );
      },
    );

/// The note of the download a run is looking at, kept so a run the app was
/// closed in still removes it at the next start (issue #5127).
final transientDownloadJournalProvider = Provider<TransientDownloadJournal>(
  (ref) => TransientDownloadJournal(
    () async => Directory(await AppDirectories.support()),
  ),
);

/// Notes what reading an item for a Find species run may download, and
/// hands back what deletes what came meanwhile (issue #5127): a copy from
/// the media store's cache, or a network video's file. What was there
/// before, the diver's own copy, stays.
final speciesRunDownloadsProvider =
    Provider<Future<Future<void> Function()> Function(MediaItem)>(
      (ref) =>
          (item) async => holdDownloads(
            await ref.read(speciesRunDownloadSpotsProvider)(item),
            notes: ref.read(transientDownloadJournalProvider),
            mediaId: item.id,
          ),
    );

/// Removes what a run the app was closed in had downloaded only to look,
/// at the app's start (issue #5127). Never throws.
final clearLeftoverSpeciesDownloadProvider = Provider<Future<void> Function()>(
  (ref) => () async {
    try {
      final journal = ref.read(transientDownloadJournalProvider);
      final note = await journal.read();
      if (note == null) return;
      final cleared = await clearLeftoverDownload(
        note: note,
        mediaById: ref.read(mediaRepositoryProvider).getMediaById,
        spotsOf: ref.read(speciesRunDownloadSpotsProvider),
      );
      // Kept for the next start while something is still there.
      if (cleared) await journal.released();
    } on Object {
      // Read again at the next start: removing is safe to repeat, and the
      // resume that follows must not wait on it.
    }
  },
);

/// Whether a copy of [MediaItem] that reading it would use is cached here
/// already, so reading downloads nothing (issue #5127): a cloud-stored
/// original in the media store's cache, its rendition where that is what
/// reading uses ([readsStoreRendition]), or a network video played before.
final mediaCachedHereProvider = Provider<Future<bool> Function(MediaItem)>(
  (ref) => (item) async {
    // An offline copy kept here (issue #5443) reads without a download.
    if (await ref.read(keptCopiesLookupProvider).find(item, thumbnail: false)
        is FileData) {
      return true;
    }
    final hash = item.contentHash;
    if (hash != null && hash.isNotEmpty) {
      final cache = (await ref.read(mediaStoreRuntimeProvider.future))?.cache;
      if (cache != null &&
          (await cache.contains(hash, MediaCacheKind.original) ||
              (readsStoreRendition(item) &&
                  await cache.contains(hash, MediaCacheKind.rendition)))) {
        return true;
      }
    }
    if (!isNetworkVideo(item)) return false;
    final url = Uri.tryParse(item.url!);
    if (url == null) return false;
    final file = await ref.read(networkVideoCacheProvider).cachedFileOf(url);
    return await file.exists() && await file.length() > 0;
  },
);

/// Where a dive is, for a Find species run (issue #4727).
final divePlaceRepositoryProvider = Provider<DivePlaceRepository>(
  (ref) => DivePlaceRepository(),
);

/// Find species runs, by dive (issue #4727). Lives for the app session, so
/// leaving the dive page does not stop a run.
final diveSpeciesRunProvider =
    StateNotifierProvider<DiveSpeciesRun, Map<String, DiveSpeciesRunState>>((
      ref,
    ) {
      final service = ref.watch(mediaIdentificationServiceProvider);
      Future<bool> onDevice(MediaItem item) => isOnDevice(
        item,
        libraryOriginalHere: ref.read(libraryOriginalHereProvider),
        cachedHere: ref.read(mediaCachedHereProvider),
      );
      // Each photo once: held for the viewer, a run's photos would add up.
      Future<IdentificationImage?> imageOf(MediaItem item) =>
          identificationImageOf(ref, item, keepBytes: false);
      final run = DiveSpeciesRun(
        // A missing file is not looked at: its photo, listed again under a
        // new row, is (issue #5404). The dive page still shows it.
        mediaForDive: (diveId) async => [
          for (final m
              in await ref
                  .read(mediaRepositoryProvider)
                  .getMediaForDive(diveId))
            if (!m.isOrphaned) m,
        ],
        // Asked after every item: read lean, not the whole dive.
        diveLocation: ref.read(divePlaceRepositoryProvider).placeOf,
        request: (item, location) => service.requestFromRun(
          item,
          location: location,
          resolveImage: imageOf,
          resolveVideo: (i) => runVideoFileOf(ref, i),
        ),
        requestFresh: (item, location) => service.requestFromRun(
          item,
          location: location,
          resolveImage: imageOf,
          resolveVideo: (i) => runVideoFileOf(ref, i),
          fresh: true,
        ),
        cancel: service.cancelRun,
        upNext: ({required asked, required next, required fresh}) =>
            service.photoUpNext(
              asked: asked,
              next: next,
              fresh: fresh,
              readHere: (item) => identificationImageHere(
                ref,
                item,
                libraryOriginalHere: ref.read(libraryOriginalHereProvider),
              ),
            ),
        applyAll: (items, generation) => ref
            .read(autoApplierProvider)
            .applyAllInScope(items, generation: generation),
        applyAllInto: (items, generation, operationId) => ref
            .read(autoApplierProvider)
            .applyAllInScopeSpecies(
              items,
              generation: generation,
              operationId: operationId,
            ),
        onDevice: onDevice,
        upToDate: (items, where) async {
          final installed = await ref.read(installedSpeciesPackProvider.future);
          if (installed == null) return const {};
          final service = ref.read(mediaIdentificationServiceProvider);
          final current = await service.upToDate(
            items,
            manifest: installed.manifest,
            locationOf: (m) => mediaLocation(
              m,
              siteLocation: where.site,
              entryLocation: where.entry,
            ),
          );
          // A run looks at, and downloads, an item whose divers are still
          // to be found too (issue #5887).
          final divers = await service.diversNeeded([
            for (final m in items)
              if (current.contains(m.id)) m,
          ]);
          return current.difference(divers);
        },
        holdDownloads: (item) => ref.read(speciesRunDownloadsProvider)(item),
        databaseGeneration: () => DatabaseService.instance.generation,
        inForeground: () =>
            WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed,
      );
      final lifecycle = RunLifecycle(run);
      WidgetsBinding.instance.addObserver(lifecycle);
      // Auto sync waits while any dive's run is going (issue #5406).
      final hold = AutoSyncHoldSwitch(ref.read(autoSyncHoldsProvider));
      final removeListener = run.addListener(
        (runs) => hold.set(runs.values.any((r) => r.holdsAutoSync)),
      );
      ref.onDispose(() {
        WidgetsBinding.instance.removeObserver(lifecycle);
        removeListener();
        hold.dispose();
      });
      return run;
    });

/// Pauses a run while the app is in the background, where the models may
/// not run, and carries on when it is back.
@visibleForTesting
class RunLifecycle with WidgetsBindingObserver {
  RunLifecycle(this._run);

  final DiveSpeciesRun _run;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Only paused: a Mac window minimised or covered is hidden, and the
    // models run fine there; iOS reaches paused when it goes to the
    // background, where they may not.
    switch (state) {
      case AppLifecycleState.paused:
        _run.appPaused();
      case AppLifecycleState.resumed:
        _run.appResumed();
      case _:
        break;
    }
  }
}
