import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/storage/cache_location.dart';
import 'package:submersion/features/media/data/services/send_within.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/value_objects/video_version.dart';
import 'package:submersion/features/media/presentation/providers/immich_providers.dart';
import 'package:submersion/features/media/presentation/providers/video_version_providers.dart';
import 'package:submersion/features/species_id/data/services/scan_video_downloads.dart';
import 'package:submersion/features/species_id/data/services/video_identification_scan.dart';

/// The videos scans the diver asked for have downloaded (the two most
/// recently used), in the app's own regenerable cache folder: never the
/// system's shared temporary one, which a hardened macOS build is denied
/// (issue #509) and other users of a Linux machine share. Removed with the
/// app's providers, and what a killed app left at the next start.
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

/// The extension a scan's download of [item] is named with, unless the
/// server says what it sent.
String scanVideoExtension(MediaItem item) {
  final named = p.extension(item.originalFilename ?? '').toLowerCase();
  return named.isEmpty ? '.mp4' : named;
}

/// How long a download may go without sending before it counts as failed.
const _stallTimeout = Duration(seconds: 60);

/// The [version] of [video] to download for a scan (issue #6158), from
/// either kind of server. Throws when the server refuses it, or answers
/// with an error page in place of a video.
Future<ScanVideoSource> serverVideoSourceOf(
  ServerVideo video,
  VideoVersion version,
) async {
  final url = switch (version) {
    VideoVersion.smaller => video.smaller,
    VideoVersion.original => video.original,
  };
  final request = http.Request('GET', url)
    ..headers.addAll(await video.headersFor(url));
  final response = await sendWithin(video.client, request, _stallTimeout);
  final type = response.headers['content-type'];
  if (response.statusCode < 200 ||
      response.statusCode >= 300 ||
      (type != null && (type.contains('json') || type.contains('html')))) {
    // Unread, the answer would hold its connection.
    letGoUnread(response);
    // Without the address, which on a share carries what opens it.
    throw http.ClientException('No video: HTTP ${response.statusCode}, $type');
  }
  return (
    bytes: response.stream.timeout(_stallTimeout),
    length: response.contentLength,
    type: type,
  );
}

/// The reader a scan of [item] reads when it is an Immich video: Immich's
/// playback copy (its encoded video when it made one, else the original),
/// downloaded on the first read and kept for every chunk. Null for any
/// other item, in a browser, or without the account's key here.
Future<VideoFileReader?> immichScanVideoReaderOf(
  Ref ref,
  MediaItem item,
) async {
  final video = await immichVideoOf(ref, item);
  if (video == null) return null;
  final (:client, :assetId) = video;
  // Keyed by the media row, which the labels read the progress by.
  return ref
      .read(scanVideoDownloadsProvider)
      .readerFor(
        item.id,
        () => client.playbackDownload(assetId),
        extension: scanVideoExtension(item),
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
