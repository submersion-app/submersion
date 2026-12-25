import 'dart:io';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/value_objects/video_version.dart';
import 'package:submersion/features/media/presentation/providers/network_video_providers.dart';
import 'package:submersion/features/media/presentation/providers/video_version_providers.dart';
import 'package:submersion/features/species_id/data/services/original_scan_record.dart';
import 'package:submersion/features/species_id/data/services/video_identification_scan.dart';
import 'package:submersion/features/species_id/presentation/providers/scan_video_download_providers.dart';
import 'package:submersion/features/species_id/presentation/providers/species_id_providers.dart';

/// Which scans on this device read a server video's original (issue
/// #6158). Kept for this session only until `rootProviderOverrides` gives
/// it the stored list.
final originalScanRecordProvider = Provider<OriginalScanRecord>((ref) {
  final record = OriginalScanRecord.unstored();
  ref.onDispose(record.dispose);
  return record;
});

/// Whether what is stored for the media with this id was found in the
/// original of a server video, by a scan here.
final scannedFromOriginalProvider = FutureProvider.autoDispose
    .family<bool, String>((ref, mediaId) async {
      final repository = ref.watch(mediaIdentificationRepositoryProvider);
      final record = ref.watch(originalScanRecordProvider);
      ref.invalidateSelfWhen(repository.watchChanges());
      record.addListener(ref.invalidateSelf);
      ref.onDispose(() => record.removeListener(ref.invalidateSelf));
      if (record.isEmpty) return false;
      return record.contains((await repository.runFor(mediaId))?.runId);
    });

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
