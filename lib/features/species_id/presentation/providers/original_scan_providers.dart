import 'dart:async';
import 'dart:io';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/value_objects/video_version.dart';
import 'package:submersion/features/media/presentation/providers/media_providers.dart';
import 'package:submersion/features/media/presentation/providers/network_video_providers.dart';
import 'package:submersion/features/media/presentation/providers/video_version_providers.dart';
import 'package:submersion/features/species_id/data/services/media_identification_service.dart';
import 'package:submersion/features/species_id/data/services/original_scan_lane.dart';
import 'package:submersion/features/species_id/data/services/original_scan_record.dart';
import 'package:submersion/features/species_id/data/services/video_identification_scan.dart';
import 'package:submersion/features/species_id/domain/entities/original_scan_state.dart';
import 'package:submersion/features/species_id/presentation/providers/scan_video_download_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/species_id_providers.dart';

/// Which scans on this device read a server video's original (issue
/// #6158). Kept for this session only until `rootProviderOverrides` gives
/// it the stored list.
final originalScanRecordProvider = Provider<OriginalScanRecord>(
  (ref) => OriginalScanRecord.unstored(),
);

/// [reader] over the file at [path], marked when that file is the original
/// of [item] (a Synology video the player has switched to it).
VideoFileReader readerOfVersion(
  MediaItem item,
  String path,
  VideoFileReader reader,
) => isOriginalCopy(item, path) ? markOriginalReader(reader) : reader;

/// The original of [item] where it is on this device already: downloaded
/// for a scan, or by the player. Null otherwise: nothing is downloaded.
Future<String?> originalHereOf(Ref ref, MediaItem item) async {
  final scanned = ref.read(scanVideoDownloadsProvider).originalPathOf(item.id);
  if (scanned != null || !hasPlayableOriginal(item)) return scanned;
  final played = await ref
      .read(networkVideoCacheProvider)
      .cachedFileOf(networkVideoUrl(item, original: true)!);
  return await played.exists() && await played.length() > 0
      ? played.path
      : null;
}

/// Whether the original of a video is on this device already, so having it
/// scanned downloads nothing.
final originalHereProvider = FutureProvider.autoDispose.family<bool, MediaItem>(
  (ref, item) async => await originalHereOf(ref, item) != null,
  retry: (_, _) => null,
);

/// [smallerCopyReaderOf], for what outlives the widget that asks.
final smallerCopyReaderProvider = Provider<VideoResolver>(
  (ref) =>
      (item) => smallerCopyReaderOf(ref, item),
);

/// Reads the original of [item] from [originalHereOf]; null when it is not
/// here.
Future<VideoFileReader?> originalReaderOf(Ref ref, MediaItem item) async {
  final path = await originalHereOf(ref, item);
  if (path == null) return null;
  return markOriginalReader(
    <T>(Future<T> Function(String path) read) => read(path),
  );
}

/// Reads the smaller copy of [item], for "Analyse smaller copy" picked by
/// name: whatever the player holds, and downloaded when it is not here.
/// Null when [item] has no choice of version.
Future<VideoFileReader?> smallerCopyReaderOf(Ref ref, MediaItem item) async {
  final immich = await immichScanVideoReaderOf(ref, item);
  if (immich != null) return immich;
  final video = await serverVideoOf(ref, item);
  if (video == null) return null;
  final File played = await ref
      .read(networkVideoCacheProvider)
      .cachedFileOf(video.smaller);
  if (await played.exists() && await played.length() > 0) {
    return <T>(Future<T> Function(String path) read) => read(played.path);
  }
  return ref
      .read(scanVideoDownloadsProvider)
      .readerFor(
        item.id,
        () => serverVideoSourceOf(video, VideoVersion.smaller),
        extension: scanVideoExtension(item),
      );
}

/// The scan service as [OriginalScanLane] uses it, read when it is needed.
class _ScanService implements OriginalScanTarget {
  _ScanService(this._ref);

  final Ref _ref;

  MediaIdentificationService get _service =>
      _ref.read(mediaIdentificationServiceProvider);

  @override
  void awaitOriginal(String mediaId) => _service.awaitOriginal(mediaId);

  @override
  void originalAbandoned(String mediaId) => _service.originalAbandoned(mediaId);

  @override
  bool scansOriginal(String mediaId) => _service.scansOriginal(mediaId);

  @override
  Future<void> scan(
    MediaItem item, {
    GeoPoint? location,
    required bool again,
    required bool onScreen,
  }) async {
    final service = _service;
    // The scan comes back to its file for every chunk, and may wait its turn
    // first. One the player downloaded stays in the player's cache till then.
    final release = hasPlayableOriginal(item)
        ? _ref
              .read(networkVideoCacheProvider)
              .hold(networkVideoUrl(item, original: true)!)
        : null;
    try {
      await service.requestOriginal(
        item,
        location: location,
        again: again,
        onScreen: onScreen,
        resolveVideo: (item) => originalReaderOf(_ref, item),
      );
      await service.originalScanOver(item.id);
    } finally {
      release?.call();
    }
  }
}

/// Downloads the originals the diver asked to have scanned (issue #6158).
/// Held for the life of the app: a download goes on when the diver leaves
/// the video.
final originalScanLaneProvider =
    StateNotifierProvider<OriginalScanLane, Map<String, OriginalScanState>>((
      ref,
    ) {
      final lane = OriginalScanLane(
        target: _ScanService(ref),
        downloads: ref.watch(scanVideoDownloadsProvider),
        isHere: (item) async {
          // The player may be downloading this very file: it is waited for
          // rather than fetched twice.
          if (hasPlayableOriginal(item)) {
            await ref
                .read(networkVideoCacheProvider)
                .finished(networkVideoUrl(item, original: true)!);
          }
          return await originalHereOf(ref, item) != null;
        },
        open: (item) async {
          final video = await serverVideoOf(ref, item);
          if (video == null) throw StateError('No server has this video');
          return serverVideoSourceOf(video, VideoVersion.original);
        },
        extensionOf: scanVideoExtension,
        stillHere: (id) async =>
            (await ref.read(mediaRepositoryProvider).getMediaByIds([
              id,
            ])).isNotEmpty,
        databaseGeneration: () => DatabaseService.instance.generation,
      );
      // A video deleted, or another logbook opened, ends its download.
      // Followed only while there is one.
      StreamSubscription<void>? rows;
      void follow() {
        unawaited(rows?.cancel());
        rows = ref
            .read(mediaRepositoryProvider)
            .watchMediaChanges()
            .listen((_) => unawaited(lane.recheck()));
      }

      final states = lane.addListener((state) {
        if (state.isEmpty) {
          unawaited(rows?.cancel());
          rows = null;
        } else if (rows == null) {
          follow();
        }
      });
      final logbooks = DatabaseService.instance.generationChanges.listen((_) {
        if (rows != null) follow();
        unawaited(lane.recheck());
      });
      ref.onDispose(() {
        states();
        unawaited(rows?.cancel());
        unawaited(logbooks.cancel());
      });
      return lane;
    });
