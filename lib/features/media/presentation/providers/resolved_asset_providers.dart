import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:submersion/core/models/log_entry.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/media/data/resolvers/local_file_resolver.dart'
    show kLocalResolveConcurrency, kVolumeProbeTtl;
import 'package:submersion/features/media/data/repositories/connector_link_repository.dart';
import 'package:submersion/features/media/data/repositories/local_asset_cache_repository.dart';
import 'package:submersion/features/media/data/services/asset_resolution_service.dart';
import 'package:submersion/features/media/data/services/cloud_identifier_source.dart';
import 'package:submersion/features/media/data/services/gallery_titles.dart';
import 'package:submersion/features/media/data/services/linked_gallery_assets.dart';
import 'package:submersion/features/media/data/services/picked_media_gallery_link.dart';
import 'package:submersion/features/media/data/services/single_flight.dart';
import 'package:submersion/features/media/data/services/volume_status.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';
import 'package:submersion/features/media/presentation/providers/media_byte_retention.dart';
import 'package:submersion/features/media/presentation/providers/network_video_providers.dart';
import 'package:submersion/features/media/presentation/providers/video_version_providers.dart';
import 'package:submersion/features/media/domain/value_objects/video_version.dart';
import 'package:submersion/features/media/presentation/providers/photo_picker_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/kept_copies_providers.dart';
import 'package:submersion/features/media_store/presentation/providers/media_store_providers.dart';

const _log = LoggerService('ResolvedAssets', category: LogCategory.media);

/// Whether a linked file's volume (a network share, an external disk) is
/// mounted now, asked before its file is touched (#1182). Memoized per
/// mount root for [kVolumeProbeTtl], as `LocalFileResolver` does.
final linkedVolumeOnlineProvider = Provider<Future<bool> Function(String)>(
  (ref) => VolumeStatus().newExpiringProbe(ttl: kVolumeProbeTtl),
);

/// How long [resolvedFilePathProvider] waits on a linked file's volume and
/// stat before it takes the file as out of reach (issue #5492): a share
/// that dropped without unmounting can leave both waiting for good.
final linkedFileStatTimeoutProvider = Provider<Duration>(
  (ref) => const Duration(seconds: 30),
);

/// One volume probe and stat per linked file at a time: dart:io cannot
/// cancel a stat blocked on a share, so an open that gave up on one leaves
/// it running, and the next open of that file waits on it rather than
/// adding another. At most [kLocalResolveConcurrency] run at once, as in
/// `LocalFileResolver`: distinct files on a share that stopped answering
/// would otherwise hold a pool thread each.
final linkedFileStatsProvider = Provider<SingleFlight<bool>>(
  (ref) => SingleFlight<bool>(maxRunning: kLocalResolveConcurrency),
);

/// Provider for the local asset resolution cache (singleton).
final localAssetCacheRepositoryProvider = Provider<LocalAssetCacheRepository>(
  (ref) => LocalAssetCacheRepository(),
);

/// Provider for the asset resolution service (singleton).
final assetResolutionServiceProvider = Provider<AssetResolutionService>((ref) {
  return AssetResolutionService(
    cacheRepository: ref.watch(localAssetCacheRepositoryProvider),
    photoPickerService: ref.watch(photoPickerServiceProvider),
    cloudIdentifiers: const PhotoManagerCloudIdentifierSource(),
  );
});

/// The names of photos in this device's library that came without one. See
/// [GalleryTitles].
final galleryTitlesProvider = Provider<GalleryTitles>((ref) {
  return GalleryTitles(
    picker: ref.watch(photoPickerServiceProvider),
    library: const PhotoManagerTitleLookup(),
    resolve: ref.watch(assetResolutionServiceProvider).resolveAssetId,
  );
});

/// Recognises gallery assets already linked to a dive or site, as this
/// device knows them. See [LinkedGalleryAssets].
// no-tick: holds a function, not its answer: the accounts are read afresh by
// each scan that asks.
final linkedGalleryAssetsProvider = Provider<LinkedGalleryAssets>((ref) {
  return LinkedGalleryAssets(
    resolve: ref.watch(assetResolutionServiceProvider).resolveAssetId,
    titles: ref.watch(galleryTitlesProvider),
    accountIds: () => ConnectorLinkRepository().accountIds(),
  );
});

/// Result type for resolved asset loading.
/// Wraps either loaded bytes or an unavailable status.
class ResolvedAssetResult {
  final Uint8List? bytes;
  final ResolutionStatus status;

  const ResolvedAssetResult({this.bytes, required this.status});

  bool get isAvailable => status == ResolutionStatus.resolved && bytes != null;
  bool get isUnavailable => status == ResolutionStatus.unavailable;
}

/// Resolved thumbnail provider for displaying already-linked media.
///
/// Resolves the media item's asset ID on the current device via
/// AssetResolutionService, then loads the thumbnail.
/// Use this instead of assetThumbnailProvider for display contexts.
// no-tick: the only repository call is clearEntry, a cache EVICTION performed
// when resolution fails. There is no read whose result could go stale, and a
// tick would re-run resolution every time the eviction itself wrote a row.
final resolvedThumbnailProvider =
    FutureProvider.family<ResolvedAssetResult, MediaItem>((ref, item) async {
      // Auto-disposing with a window rather than caching forever: this family
      // holds decoded thumbnail bytes per item, and before #1175 every item
      // ever displayed kept its buffer for the process lifetime.
      retainFor(ref, thumbnailRetention);
      final service = ref.watch(assetResolutionServiceProvider);
      final resolution = await service.resolveAssetId(item);

      if (resolution.status == ResolutionStatus.unavailable ||
          resolution.localAssetId == null) {
        return const ResolvedAssetResult(status: ResolutionStatus.unavailable);
      }

      final pickerService = ref.watch(photoPickerServiceProvider);
      final bytes = await pickerService.getThumbnail(resolution.localAssetId!);

      // If cached ID no longer loads, the photo was deleted — clear cache
      if (bytes == null) {
        await ref.read(localAssetCacheRepositoryProvider).clearEntry(item.id);
        return const ResolvedAssetResult(status: ResolutionStatus.unavailable);
      }

      return ResolvedAssetResult(
        bytes: bytes,
        status: ResolutionStatus.resolved,
      );
    }, isAutoDispose: true);

/// Resolved full-resolution provider for photo viewer.
///
/// Same pattern as resolvedThumbnailProvider but loads full-res bytes.
// no-tick: as resolvedThumbnailProvider -- the only repository call is a
// clearEntry cache eviction, not a read.
final resolvedFullResolutionProvider =
    FutureProvider.family<ResolvedAssetResult, MediaItem>((ref, item) async {
      // A FULL-RESOLUTION buffer per item, which is megabytes each. Kept only
      // long enough to serve a swipe back to the photo just left (#1175).
      retainFor(ref, fullResolutionRetention);
      final service = ref.watch(assetResolutionServiceProvider);
      final resolution = await service.resolveAssetId(item);

      if (resolution.status == ResolutionStatus.unavailable ||
          resolution.localAssetId == null) {
        return const ResolvedAssetResult(status: ResolutionStatus.unavailable);
      }

      final pickerService = ref.watch(photoPickerServiceProvider);
      final bytes = await pickerService.getFileBytes(resolution.localAssetId!);

      if (bytes == null) {
        await ref.read(localAssetCacheRepositoryProvider).clearEntry(item.id);
        return const ResolvedAssetResult(status: ResolutionStatus.unavailable);
      }

      return ResolvedAssetResult(
        bytes: bytes,
        status: ResolutionStatus.resolved,
      );
    }, isAutoDispose: true);

/// Resolved file path provider for video playback.
///
/// Resolution order: gallery asset (when the item carries an asset id) ->
/// the item's own localPath, when its volume is mounted and the file exists
/// within [linkedFileStatTimeoutProvider]'s limit (issue #5492) -> a network
/// video downloaded with its source's headers -> the media store fallback
/// (downloads the original into the content-addressed cache; design spec
/// section 10) -> null. The last two are [offDeviceFilePath].
///
/// Disposes as soon as it has answered, so the next open asks again: the
/// answer does not stay true. A cached original can be evicted, or purged by
/// the OS with the app running, and an original missed offline can be found
/// later. It is held while it resolves because its readers make one-off reads,
/// which keep no listener, and the ref is used after the first await.
///
/// It never retries a failure. Nothing would be listening for a second attempt,
/// the next open is one, and a retry in progress would keep the failure from
/// reaching the reader.
final resolvedFilePathProvider = FutureProvider.family<String?, MediaItem>(
  (ref, item) async {
    final resolving = ref.keepAlive();
    try {
      return await _resolveFilePath(ref, item);
    } finally {
      resolving.close();
    }
  },
  isAutoDispose: true,
  retry: (_, _) => null,
);

Future<String?> _resolveFilePath(Ref ref, MediaItem item) async {
  // Gallery fast path.
  if (item.platformAssetId != null) {
    final service = ref.watch(assetResolutionServiceProvider);
    final resolution = await service.resolveAssetId(item);
    if (resolution.status != ResolutionStatus.unavailable &&
        resolution.localAssetId != null) {
      final pickerService = ref.watch(photoPickerServiceProvider);
      final path = await pickerService.getFilePath(resolution.localAssetId!);
      if (path != null) return path;
    }
  }

  // Device-local file (localFile source rows).
  final localPath = item.localPath;
  if (localPath != null && await _linkedFileStands(ref, localPath)) {
    return localPath;
  }

  return offDeviceFilePath(ref, item);
}

/// The copy of [item] that does not depend on a file this device links to:
/// a network video downloaded with its source's headers, or the media
/// store's original, fetched into the cache when it is not there yet. Null
/// when there is neither. Video playback asks for it directly when the
/// linked file is out of reach or will not open (issue #5492).
Future<String?> offDeviceFilePath(Ref ref, MediaItem item) async {
  // A network video (a shared album's, a video link): downloaded with the
  // source's headers and played from disk, since a player sends none. The
  // version the player has open, never one the default asks for: a share or
  // an export must not fetch an original on its own (issue #6158).
  if (isNetworkVideo(item)) {
    final originalOpen = ref.watch(
      openVideoVersionProvider(
        item.id,
      ).select((version) => version == VideoVersion.original),
    );
    final cache = ref.read(networkVideoCacheProvider);
    // Only while it is here: the cache may have let go of a file the player
    // still has open, and it can be several GB.
    if (originalOpen) {
      final url = networkVideoUrl(item, original: true);
      final path = url == null ? null : await cache.pathIfHere(url);
      if (path != null) return path;
    }
    final url = networkVideoUrl(item, original: false);
    final path = url == null ? null : await cache.fileFor(url);
    if (path != null) return path;
  }

  // This device's offline copy (issue #5443), which needs no store.
  final kept = await ref
      .read(keptCopiesLookupProvider)
      .find(item, thumbnail: false);
  if (kept is FileData) return kept.file.path;

  // Media store fallback: play from the cached (or freshly downloaded)
  // original. The viewer's loading state covers the download.
  // Watched rather than read: a runtime that failed to build retries only
  // while something listens, so a read could wait on it forever.
  final runtime = await ref.watch(mediaStoreRuntimeProvider.future);
  final data = await runtime?.resolver.tryResolveRemote(item, thumbnail: false);
  if (data is FileData) return data.file.path;
  return null;
}

/// Whether the linked file at [path] is there to play: its volume is
/// mounted and the file exists, asked within [linkedFileStatTimeoutProvider]'s
/// time. Out of reach otherwise, so the row plays from the store instead of
/// waiting on a share that dropped. A volume probe that throws is taken as
/// online, leaving the answer to the file itself, as `LocalFileResolver`
/// does. A stat still running from an earlier open is waited on, not
/// repeated ([linkedFileStatsProvider]).
Future<bool> _linkedFileStands(Ref ref, String path) async {
  final volumeOnline = ref.read(linkedVolumeOnlineProvider);
  Future<bool> stands() async {
    var online = true;
    try {
      online = await volumeOnline(path);
    } on FileSystemException catch (e) {
      _log.debug('Volume probe failed for "$path"; assuming online', error: e);
    }
    return online && await File(path).exists();
  }

  try {
    return await ref
        .read(linkedFileStatsProvider)
        .run(path, stands)
        .timeout(ref.read(linkedFileStatTimeoutProvider));
  } on TimeoutException {
    _log.warning('A linked file did not answer in time: "$path"');
    return false;
  }
}
