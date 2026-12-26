import 'package:http/http.dart' as http;

import 'package:submersion/core/platform/device_capabilities.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/media/data/services/video_size_probe.dart';
import 'package:submersion/features/media/data/synology/synology_share_link.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/media/domain/services/video_version_rules.dart';
import 'package:submersion/features/media/domain/value_objects/video_version.dart';
import 'package:submersion/features/media/presentation/providers/immich_providers.dart';
import 'package:submersion/features/media/presentation/providers/network_video_providers.dart';
import 'package:submersion/features/media/presentation/providers/url_tab_providers.dart';
import 'package:submersion/features/media/presentation/providers/video_quality_settings_providers.dart';

/// Where both versions of a video on a server are, the headers each wants
/// (a key, a share's cookie: never logged), and the client to ask with.
typedef ServerVideo = ({
  Uri smaller,
  Uri original,
  Future<Map<String, String>> Function(Uri url) headersFor,
  http.Client client,
});

/// Whether [item] may have two versions on a server, told without asking
/// one: [serverVideoOf] knows. A Lightroom video counts here too, though it
/// has none.
bool mayHaveVersions(MediaItem item) =>
    item.isVideo &&
    (item.sourceType == MediaSourceType.serviceConnector
        ? item.remoteAssetId != null
        : hasPlayableOriginal(item));

/// Both versions of [item] (issue #6158), or null when it has no choice of
/// version: not a video on an Immich server or in a Synology shared album,
/// no key here, a share with downloads off, a row linked to a file here, or
/// a browser, whose player sends no headers.
Future<ServerVideo?> serverVideoOf(Ref ref, MediaItem item) async {
  if (!item.isVideo || ref.read(deviceCapabilitiesProvider).isBrowser) {
    return null;
  }
  if (await immichVideoOf(ref, item) case (:final client, :final assetId)) {
    return (
      smaller: client.playbackUri(assetId),
      original: client.originalUri(assetId),
      headersFor: (_) async => client.headers,
      client: client.httpClient,
    );
  }
  final raw = item.url;
  if (raw == null || !hasPlayableOriginal(item)) return null;
  if ((item.localPath ?? '').isNotEmpty ||
      (item.bookmarkRef ?? '').isNotEmpty) {
    return null;
  }
  final smaller = Uri.parse(raw);
  final credentials = ref.read(networkCredentialsServiceProvider);
  return (
    smaller: smaller,
    original: SynologyShareLink.originalFor(smaller)!,
    headersFor: (url) async =>
        await credentials.headersFor(url) ?? const <String, String>{},
    client: ref.read(httpClientProvider),
  );
}

/// Whether a video has a choice of version, told without asking its server
/// anything: known at once, where [videoVersionSizesProvider] can take as
/// long as the server does.
final videoHasVersionsProvider = FutureProvider.autoDispose
    .family<bool, MediaItem>(
      (ref, item) async => await serverVideoOf(ref, item) != null,
      retry: (_, _) => null,
    );

/// The lengths servers gave this session, by address: a video's length does
/// not change while the app runs, and asking costs a request.
class VideoLengths {
  final _known = <Uri, int>{};

  int? operator [](Uri url) => _known[url];

  void operator []=(Uri url, int length) => _known[url] = length;
}

final videoLengthsProvider = Provider<VideoLengths>((ref) => VideoLengths());

/// How long each version of a video is, asked when the video comes on
/// screen; null when it has no choice of version. Nothing waits on it: a
/// video plays and scans before the answer.
final videoVersionSizesProvider = FutureProvider.autoDispose
    .family<VideoVersionSizes?, MediaItem>((ref, item) async {
      final video = await serverVideoOf(ref, item);
      if (video == null) return null;
      final known = ref.read(videoLengthsProvider);

      Future<SizeProbe> ask(Uri url) async {
        final length = known[url];
        if (length != null) return (length: length, refused: false);
        try {
          final probe = await probeVideoSize(
            video.client,
            url,
            headers: await video.headersFor(url),
          );
          if (probe.length case final length?) known[url] = length;
          return probe;
        } on Object {
          // The share could not be signed in to: no length, no refusal.
          return (length: null, refused: false);
        }
      }

      final (smaller, original) = await (
        ask(video.smaller),
        ask(video.original),
      ).wait;
      return VideoVersionSizes(
        smaller: smaller.length,
        original: original.length,
        originalRefused: original.refused,
      );
    }, retry: (_, _) => null);

/// The version chosen by hand for a video, by media id; null follows the
/// default. For this viewing only: the video's page in the viewer watches
/// it while it is built, so the choice lasts while the diver pages nearby
/// and ends with the viewer.
final chosenVideoVersionProvider = StateProvider.family<VideoVersion?, String>(
  (ref, mediaId) => null,
  isAutoDispose: true,
);

/// The version of a video the player has open, by media id; null while it
/// has none. What reads the file the player holds (share, export, an
/// automatic scan) follows this, never the default: nothing but the player
/// fetches an original because of one.
final openVideoVersionProvider = StateProvider.family<VideoVersion?, String>(
  (ref, mediaId) => null,
  isAutoDispose: true,
);

/// The version [item] plays: the diver's choice, else the default, read as
/// the video opens. A new choice asks again; a new default or network does
/// not, as the video on screen stays as it is.
final playVersionProvider = FutureProvider.autoDispose
    .family<VideoVersion, MediaItem>(playVersionOf, retry: (_, _) => null);

/// [playVersionProvider]'s answer.
Future<VideoVersion> playVersionOf(Ref ref, MediaItem item) async {
  final chosen = ref.watch(chosenVideoVersionProvider(item.id));
  final setting = ref.read(playOriginalsProvider);
  // No original wanted: the smaller copy plays with nothing looked up.
  if (chosen == VideoVersion.smaller ||
      (chosen == null && setting == PlayOriginals.never)) {
    return VideoVersion.smaller;
  }
  final needsNetwork = chosen == null && setting == PlayOriginals.onWifi;
  final network = needsNetwork ? ref.read(networkKindProvider) : null;
  bool hasOriginal;
  try {
    hasOriginal = await serverVideoOf(ref, item) != null;
  } on Object {
    // Versions that cannot be looked up never keep a video from playing.
    hasOriginal = false;
  }
  return versionToPlay(
    hasOriginal: hasOriginal,
    chosen: chosen,
    setting: setting,
    network: network == null ? null : await network(),
  );
}
