import 'dart:async';

import 'package:path/path.dart' as p;

import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/storage/cache_location.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/presentation/providers/immich_providers.dart';
import 'package:submersion/features/species_id/data/services/scan_video_downloads.dart';
import 'package:submersion/features/species_id/data/services/video_identification_scan.dart';

/// The videos scans the diver asked for have downloaded (the two most
/// recently used), in the app's own regenerable cache folder: never the
/// system's shared temporary one, which a hardened macOS build is denied
/// (issue #509) and other users of a Linux machine share. Removed with the
/// app's providers, and what a killed app left at the next run's first
/// download.
final scanVideoDownloadsProvider = Provider<ScanVideoDownloads>((ref) {
  final downloads = ScanVideoDownloads(
    root: () async => (await cacheLocation()).scanVideos.path,
  );
  ref.onDispose(() => unawaited(downloads.dispose()));
  return downloads;
});

/// Whether Analyse can scan [item] as an Immich video: one of an account
/// with its key on this device, outside a browser (which keeps no file to
/// read frames from). A Lightroom video is only its poster here.
bool immichVideoScannable(WidgetRef ref, MediaItem item) =>
    item.isVideo &&
    item.sourceType == MediaSourceType.serviceConnector &&
    item.remoteAssetId != null &&
    !ref.watch(deviceCapabilitiesProvider).isBrowser &&
    (ref
            .watch(immichSignedInIdsProvider)
            .value
            ?.contains(item.connectorAccountId) ??
        false);

/// The reader a scan of [item] reads when it is an Immich video: Immich's
/// playback copy (its encoded video when it made one, else the original),
/// downloaded on the first read and kept for every chunk. Null for any
/// other item, in a browser, or without the account's key here.
Future<VideoFileReader?> immichScanVideoReaderOf(
  Ref ref,
  MediaItem item,
) async {
  final assetId = item.remoteAssetId;
  if (!item.isVideo ||
      item.sourceType != MediaSourceType.serviceConnector ||
      assetId == null ||
      ref.read(deviceCapabilitiesProvider).isBrowser) {
    return null;
  }
  final account = immichAccountOf(
    await ref.read(immichAccountsProvider.future),
    item,
  );
  if (account == null) return null;
  final client = await ref
      .read(immichAccountAdapterProvider)
      .clientFor(account);
  if (client == null) return null;
  final named = p.extension(item.originalFilename ?? '').toLowerCase();
  // Keyed by the media row, which the labels read the progress by.
  return ref
      .read(scanVideoDownloadsProvider)
      .readerFor(
        item.id,
        () => client.playbackDownload(assetId),
        extension: named.isEmpty ? '.mp4' : named,
      );
}

/// How far the download of the video of media [mediaId] has got for a
/// scan, 0 to 1; null when none is under way or its size is not known.
final scanVideoDownloadProgressProvider = StreamProvider.autoDispose
    .family<double?, String>((ref, mediaId) {
      // Taken as the provider builds: a stream body runs only once it is
      // listened to, by when a provider read once and let go is disposed.
      final downloads = ref.watch(scanVideoDownloadsProvider);
      Stream<double?> follow() async* {
        yield downloads.progressOf(mediaId);
        yield* downloads.changes.map((_) => downloads.progressOf(mediaId));
      }

      return follow();
    });
