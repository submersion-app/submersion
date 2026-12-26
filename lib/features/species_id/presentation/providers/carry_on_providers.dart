import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'package:submersion/core/constants/feature_flags.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/data/services/asset_resolution_service.dart';
import 'package:submersion/features/media/domain/services/media_location.dart';
import 'package:submersion/features/media/presentation/providers/network_video_providers.dart';
import 'package:submersion/features/media/presentation/providers/photo_picker_providers.dart';
import 'package:submersion/features/media/presentation/providers/resolved_asset_providers.dart';
import 'package:submersion/features/media/presentation/providers/video_color_track_provider.dart';
import 'package:submersion/features/media_store/data/media_cache_store.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media_store/presentation/providers/kept_copies_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';
import 'package:submersion/features/media/presentation/providers/media_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/settings/presentation/providers/sync_providers.dart';
import 'package:submersion/features/species_id/data/services/background_holds.dart';
import 'package:submersion/features/species_id/data/services/media_identification_service.dart';
import 'package:submersion/features/species_id/data/services/run_media_resolvers.dart';
import 'package:submersion/features/species_id/data/services/unfinished_scan_sweep.dart';
import 'package:submersion/features/species_id/data/services/video_identification_scan.dart';
import 'package:submersion/features/species_id/presentation/providers/dive_species_run_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/linux_ffmpeg_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/original_scan_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/scan_video_download_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/species_id_providers.dart';

const _log = LoggerService('CarryOnScans');

/// What the diver is using now that scans carried on in the background wait
/// for (issue #5334). One for the app: an Identify session's own service
/// reads the same one, so the app's service sees the session's hold.
final backgroundHoldsProvider = Provider<BackgroundHolds>((ref) {
  final holds = BackgroundHolds();
  ref.onDispose(holds.dispose);
  return holds;
});

/// The video [item] read from the copy [pathOf] finds on this device, one
/// call at a time through [access]; null when [pathOf] finds none. A scan
/// carried on in the background never starts a download (issue #5334).
Future<VideoFileReader?> storedVideoReaderOf(
  MediaItem item, {
  required Future<String?> Function(MediaItem item) pathOf,
  required Future<T?> Function<T>(
    String path,
    Future<T> Function(String path) read,
  )
  access,
}) async {
  final path = await pathOf(item);
  if (path == null) return null;
  return <T>(Future<T> Function(String path) read) => access<T>(path, read);
}

/// Where a copy of the video [item] is on this device, found only where
/// finding it downloads nothing: a Photos original held here, a local file,
/// a network video played before, or a media store copy already cached.
/// Null otherwise, and on any failure.
Future<String?> onDeviceVideoPathOf(Ref ref, MediaItem item) async {
  try {
    if (item.platformAssetId != null &&
        await ref.read(libraryOriginalHereProvider)(item)) {
      final resolved = await ref
          .read(assetResolutionServiceProvider)
          .resolveAssetId(item);
      final id = resolved.localAssetId;
      if (resolved.status == ResolutionStatus.resolved && id != null) {
        final path = await ref.read(photoPickerServiceProvider).getFilePath(id);
        if (path != null) return path;
      }
    }
    final local = item.localPath;
    if (local != null && await File(local).exists()) return local;
    if (isNetworkVideo(item)) {
      final url = Uri.tryParse(item.url!);
      if (url != null) {
        final file = await ref
            .read(networkVideoCacheProvider)
            .cachedFileOf(url);
        if (await file.exists() && await file.length() > 0) return file.path;
      }
    }
    final kept = await ref
        .read(keptCopiesLookupProvider)
        .find(item, thumbnail: false);
    if (kept is FileData) return kept.file.path;
    final hash = item.contentHash;
    if (hash != null && hash.isNotEmpty) {
      final cache = (await ref.read(mediaStoreRuntimeProvider.future))?.cache;
      final file =
          await cache?.get(hash, MediaCacheKind.original) ??
          (readsStoreRendition(item)
              ? await cache?.get(hash, MediaCacheKind.rendition)
              : null);
      if (file != null) return file.path;
    }
  } on Object catch (e) {
    _log.debug('Could not find a copy of ${item.id} here', error: e);
  }
  return null;
}

/// [storedVideoReaderOf] for the app, through [onDeviceVideoPathOf]; when
/// that finds no copy, a row linked through a security-scoped bookmark (an
/// iOS file from Files keeps no path, and a macOS path may have moved) is
/// read through its bookmark, and one that no longer opens reads as
/// nothing.
///
/// A video scanned from its original carries on only from that (issue
/// #6158), so it is read only where the original is still here.
Future<VideoFileReader?> storedVideoFileOf(Ref ref, MediaItem item) async {
  final originals = ref.read(originalScanRecordProvider);
  if (!originals.isEmpty) {
    final run = await ref
        .read(mediaIdentificationRepositoryProvider)
        .runFor(item.id);
    if (originals.contains(run?.runId)) return originalReaderOf(ref, item);
  }
  // A scan carrying on is not the diver's request: it never mounts a share
  // a bookmark points at (issue #5546).
  final access = ref.read(backgroundVideoFileAccessProvider);
  final found = await storedVideoReaderOf(
    item,
    pathOf: (item) => onDeviceVideoPathOf(ref, item),
    access: <T>(String path, Future<T> Function(String path) read) =>
        access<T>(path: path, bookmarkRef: item.bookmarkRef, read: read),
  );
  if (found != null) return found;
  final bookmark = item.bookmarkRef;
  if (bookmark == null ||
      bookmark.isEmpty ||
      !ref.read(videoBookmarksApplyProvider)) {
    return null;
  }
  return <T>(Future<T> Function(String path) read) =>
      access<T>(bookmarkRef: bookmark, read: read);
}

/// Runs [sweep] each time another logbook opens ([changes] of the database
/// generation), so its unfinished scans carry on (issue #5334). The first
/// logbook is swept by the launch steps.
StreamSubscription<int> sweepOnEachLogbook(
  Stream<int> changes,
  Future<void> Function() sweep,
) => changes.listen((_) => unawaited(sweep()));

/// Holds [sweepOnEachLogbook] for the app, whether or not anything has read
/// the identification service yet; the launch steps start it.
final carryOnLogbookSweepProvider = Provider<void>((ref) {
  final subscription = sweepOnEachLogbook(
    DatabaseService.instance.generationChanges,
    () => resumeUnfinishedScansAtLaunch(ref.container),
  );
  ref.onDispose(subscription.cancel);
});

/// The moment this device first carried scans on ([carryOnCutoff]), worked
/// out once per app session, so sweeps that overlap (the launch's and a
/// logbook opened meanwhile) never write or use different ones.
final carryOnCutoffProvider = FutureProvider<DateTime>(
  (ref) => carryOnCutoff(ref.read(sharedPreferencesProvider), DateTime.now),
);

/// Whether the app is in the foreground now: resumed, or not told yet (at
/// start, before the first lifecycle change).
bool appInForeground() {
  final state = WidgetsBinding.instance.lifecycleState;
  return state == null || state == AppLifecycleState.resumed;
}

/// Where a dive is, as [DivePlaceRepository.placeOf] reads it.
typedef DivePlace = ({bool exists, GeoPoint? site, GeoPoint? entry});

/// Where [item] was taken, as the viewer works it out: its own position,
/// else its dive's site or entry point, else the site it is attached to.
/// The dive's place is read lean, as a Find species run reads it, never the
/// whole dive, and once per [places], which one sweep shares. Never throws:
/// what cannot be read counts as unknown.
Future<GeoPoint?> carryOnLocationOf(
  Ref ref,
  MediaItem item, {
  Map<String, Future<DivePlace>>? places,
}) async {
  try {
    final diveId = item.diveId;
    final place = diveId == null
        ? null
        : await (places ?? {}).putIfAbsent(
            diveId,
            () => ref.read(divePlaceRepositoryProvider).placeOf(diveId),
          );
    final ownSiteId = diveId == null ? item.siteId : null;
    final ownSite = ownSiteId == null
        ? null
        : await ref.read(siteRepositoryProvider).getSiteById(ownSiteId);
    return mediaLocation(
      item,
      siteLocation: place?.site,
      entryLocation: place?.entry,
      ownSiteLocation: ownSite?.location,
    );
  } on Object catch (e) {
    _log.debug('Could not read where ${item.id} was taken', error: e);
    return mediaLocation(item);
  }
}

/// Carries on the video scans this device left unfinished (issue #5334):
/// how many it queued.
final unfinishedScanResumerProvider = Provider<Future<int> Function()>(
  (ref) => () {
    final places = <String, Future<DivePlace>>{};
    return resumeUnfinishedScans(
      databaseGeneration: () => DatabaseService.instance.generation,
      available: () async {
        // On Linux, video scanning waits on ffmpeg, looked for at startup
        // without blocking it; look here too so this runs on the answer.
        if (ref.read(isLinuxPlatformProvider)) {
          await ref.read(ffmpegProbeProvider)();
        }
        return marineLifeIdEnabled &&
            visionVideoRuns(defaultTargetPlatform) &&
            await ref.read(installedSpeciesPackProvider.future) != null;
      },
      deviceId: syncDeviceIdOrNull,
      cutoff: () => ref.read(carryOnCutoffProvider.future),
      unfinished: ref
          .read(mediaIdentificationRepositoryProvider)
          .unfinishedVideoMediaIds,
      mediaByIds: ref.read(mediaRepositoryProvider).getMediaByIds,
      locationOf: (item) => carryOnLocationOf(ref, item, places: places),
      // Read only once there is something to carry on.
      carryOn: (items) =>
          ref.read(mediaIdentificationServiceProvider).carryOn(items),
    );
  },
);

/// Writes the carry-on cutoff on the first launch of this version, whether
/// or not scans can be carried on yet (issue #5334). Never throws.
Future<void> initCarryOnCutoffAtLaunch(ProviderContainer container) async {
  if (!marineLifeIdEnabled) return;
  try {
    await container.read(carryOnCutoffProvider.future);
  } on Object catch (e) {
    _log.debug('Could not keep the carry-on cutoff', error: e);
  }
}

/// Carries on, at app start and in each logbook opened after, the scans
/// left unfinished (issue #5334), once the videos an earlier run downloaded
/// to scan are cleared: an original left behind can be several GB. Never
/// throws.
Future<void> resumeUnfinishedScansAtLaunch(ProviderContainer container) async {
  if (!marineLifeIdEnabled) return;
  // From here each logbook opened later is swept too.
  container.read(carryOnLogbookSweepProvider);
  await container.read(scanVideoDownloadsProvider).clearLeftovers();
  try {
    final queued = await container.read(unfinishedScanResumerProvider)();
    if (queued > 0) _log.info('Carrying on $queued unfinished video scans');
  } on Object catch (e) {
    _log.debug('Could not carry on unfinished scans', error: e);
  }
}
