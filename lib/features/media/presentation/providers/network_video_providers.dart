import 'package:path/path.dart' as p;

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/storage/cache_location.dart';
import 'package:submersion/features/media/data/services/network_video_cache.dart';
import 'package:submersion/features/media/data/synology/synology_share_link.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/presentation/providers/url_tab_providers.dart';

/// The download cache network videos play from.
final networkVideoCacheProvider = Provider<NetworkVideoCache>((ref) {
  final credentials = ref.watch(networkCredentialsServiceProvider);
  return NetworkVideoCache(
    client: ref.watch(httpClientProvider),
    directory: () async => (await cacheLocation()).networkVideos,
    headersFor: credentials.headersFor,
  );
});

/// Whether [item] is a network video this app plays through
/// [networkVideoCacheProvider].
bool isNetworkVideo(MediaItem item) =>
    item.isVideo &&
    (item.url?.isNotEmpty ?? false) &&
    (item.sourceType == MediaSourceType.networkUrl ||
        item.sourceType == MediaSourceType.manifestEntry);

/// Whether [item] is a network photo whose original file may be a motion
/// photo: not a rendition (a shared album's xl thumbnail, which is what a
/// live photo or a view-only share's photo points at, carries no clip).
bool mayBeMotionPhoto(MediaItem item) {
  final raw = item.url;
  if (item.mediaType != MediaType.photo || raw == null || raw.isEmpty) {
    return false;
  }
  if (item.sourceType != MediaSourceType.networkUrl &&
      item.sourceType != MediaSourceType.manifestEntry) {
    return false;
  }
  final uri = Uri.tryParse(raw);
  return uri != null && uri.queryParameters['api'] != 'SYNO.Foto.Thumbnail';
}

/// Whether the network photo at the URL is a motion photo, from the first
/// bytes of its file. False when it could not be read: the still shows as
/// before.
final motionPhotoProbeProvider = FutureProvider.autoDispose
    .family<bool, String>((ref, url) async {
      final cache = ref.read(networkVideoCacheProvider);
      return await cache.isMotionPhoto(Uri.parse(url)) ?? false;
    });

/// Whether [item] plays a conversion that has an original to switch to.
bool hasPlayableOriginal(MediaItem item) {
  final raw = item.url;
  if (!isNetworkVideo(item) || raw == null) return false;
  final uri = Uri.tryParse(raw);
  // A share without downloads refuses the original, so none is offered.
  return uri != null &&
      SynologyShareLink.isStream(uri) &&
      SynologyShareLink.originalFor(uri) != null;
}

/// Keeps the files [cache] has of [item], in either version, until the answer
/// is called: a scan comes back to its file for every chunk, and the player
/// may fetch the other version meanwhile. Null for any other item.
void Function()? holdNetworkVideo(NetworkVideoCache cache, MediaItem item) {
  if (!isNetworkVideo(item)) return null;
  final releases = [
    for (final url in {
      networkVideoUrl(item, original: false),
      networkVideoUrl(item, original: true),
    })
      if (url != null) cache.hold(url),
  ];
  return () {
    for (final release in releases) {
      release();
    }
  };
}

/// The URL [item] plays from: its own, or the original when the diver chose
/// it and there is one.
Uri? networkVideoUrl(MediaItem item, {required bool original}) {
  final raw = item.url;
  if (raw == null) return null;
  final uri = Uri.tryParse(raw);
  if (uri == null) return null;
  if (!original) return uri;
  return SynologyShareLink.originalFor(uri) ?? uri;
}

/// Whether the file at [path] is the original of [item] rather than its
/// conversion, for a reader handed the file the player holds.
bool isOriginalCopy(MediaItem item, String path) {
  if (!hasPlayableOriginal(item)) return false;
  final original = networkVideoUrl(item, original: true)!;
  return p.basename(path) == NetworkVideoCache.fileNameOf(original);
}
