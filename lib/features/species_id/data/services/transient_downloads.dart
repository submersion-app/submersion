import 'dart:io';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media_store/data/media_cache_store.dart';

const _log = LoggerService('TransientDownloads');

/// One place where reading an item for species ID may leave a download on
/// this device: how to tell it is there, and how to take it away.
class DownloadSpot {
  const DownloadSpot({required this.exists, required this.remove});

  final Future<bool> Function() exists;
  final Future<void> Function() remove;
}

/// Notes which of [spots] hold something now, and returns what to call once
/// the item was looked at: it removes what came meanwhile and leaves what
/// was there before, a copy the diver had already, alone (issue #5127).
///
/// A spot that cannot be asked about counts as held before, so nothing of
/// the diver's is ever taken on a guess. Never throws.
///
/// It compares before with after, so a copy the diver's own viewing put in
/// a spot while the item was looked at goes too: the cache fetches it again
/// when it is next shown. Telling the run's download from the viewer's
/// would need the resolvers to report who fetched what, for a cache miss.
Future<Future<void> Function()> holdDownloads(List<DownloadSpot> spots) async {
  final before = <bool>[];
  for (final spot in spots) {
    try {
      before.add(await spot.exists());
    } on Object catch (e) {
      _log.debug('Could not tell whether a download is here', error: e);
      before.add(true);
    }
  }
  return () async {
    for (final (index, spot) in spots.indexed) {
      if (before[index]) continue;
      try {
        if (await spot.exists()) await spot.remove();
      } on Object catch (e) {
        _log.debug('Could not remove a download for species ID', error: e);
      }
    }
  };
}

/// Where reading [item] for species ID may download it to:
///
/// - the media store's cache, for a copy stored in the cloud: its original
///   and its smaller rendition, by the item's content hash;
/// - the video cache, for a video played from a URL or a manifest: the file
///   [networkVideoFile] names, null for any other item.
///
/// A photo read from a URL is held in memory only, and a photo library
/// original is kept by the system's library, out of the app's reach: neither
/// has a spot.
Future<List<DownloadSpot>> downloadSpotsOf(
  MediaItem item, {
  required Future<bool> Function(String hash, MediaCacheKind kind) cached,
  required Future<void> Function(String hash, MediaCacheKind kind) removeCached,
  required Future<File?> Function(MediaItem item) networkVideoFile,
}) async {
  final hash = item.contentHash;
  final spots = <DownloadSpot>[
    if (hash != null && hash.isNotEmpty)
      for (final kind in const [
        MediaCacheKind.original,
        MediaCacheKind.rendition,
      ])
        DownloadSpot(
          exists: () => cached(hash, kind),
          remove: () => removeCached(hash, kind),
        ),
  ];
  final file = await networkVideoFile(item);
  if (file != null) {
    spots.add(DownloadSpot(exists: file.exists, remove: file.delete));
  }
  return spots;
}
