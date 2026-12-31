import 'dart:io';

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media_store/data/media_cache_store.dart';

const _log = LoggerService('TransientDownloads');

/// One place where reading an item for species ID may leave a download on
/// this device: how to tell it is there, and how to take it away.
class DownloadSpot {
  const DownloadSpot({
    required this.exists,
    required this.remove,
    this.key = '',
  });

  final Future<bool> Function() exists;
  final Future<void> Function() remove;

  /// Names the spot among an item's ([downloadSpotsOf]), so a note of the
  /// empty ones can find them again after a restart.
  final String key;
}

/// Where [holdDownloads] notes the spots an item's look may fill, so what a
/// run the app was closed in downloaded is still removed at the next start
/// ([TransientDownloadJournal]).
abstract interface class DownloadNotes {
  /// The spots of [mediaId] named [keys] were empty when it was asked.
  Future<void> held(String mediaId, List<String> keys);

  /// The item was looked at and what came was removed.
  Future<void> released();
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
///
/// With [notes] and [mediaId], the empty spots are noted before the item is
/// asked and the note dropped once they are cleared: a run the app was
/// closed in never reaches the release, and the next start reads the note.
Future<Future<void> Function()> holdDownloads(
  List<DownloadSpot> spots, {
  DownloadNotes? notes,
  String? mediaId,
}) async {
  final before = <bool>[];
  for (final spot in spots) {
    try {
      before.add(await spot.exists());
    } on Object catch (e) {
      _log.debug('Could not tell whether a download is here', error: e);
      before.add(true);
    }
  }
  final empty = [
    for (final (index, spot) in spots.indexed)
      if (!before[index]) spot.key,
  ];
  final noting = notes != null && mediaId != null && empty.isNotEmpty;
  if (noting) await _orLog(() => notes.held(mediaId, empty));
  return () async {
    var cleared = true;
    for (final (index, spot) in spots.indexed) {
      if (before[index]) continue;
      try {
        if (await spot.exists()) await spot.remove();
      } on Object catch (e) {
        cleared = false;
        _log.debug('Could not remove a download for species ID', error: e);
      }
    }
    // Kept while something could not be removed (a file held open): the
    // next start tries again.
    if (noting && cleared) await _orLog(notes.released);
  };
}

/// Removes what a run the app was closed in left of the item [note] names
/// (issue #5127): its spots noted as empty that hold something now. Returns
/// whether all of it is gone (or there was nothing, or the item is gone),
/// so the caller drops the note only then and tries again at the next
/// start otherwise. Never throws.
Future<bool> clearLeftoverDownload({
  required TransientDownloadNote? note,
  required Future<MediaItem?> Function(String mediaId) mediaById,
  required Future<List<DownloadSpot>> Function(MediaItem item) spotsOf,
}) async {
  if (note == null) return true;
  try {
    final item = await mediaById(note.mediaId);
    if (item == null) return true;
    var cleared = true;
    for (final spot in await spotsOf(item)) {
      if (!note.keys.contains(spot.key)) continue;
      try {
        if (await spot.exists()) await spot.remove();
      } on Object catch (e) {
        cleared = false;
        _log.debug('Could not remove a leftover download', error: e);
      }
    }
    return cleared;
  } on Object catch (e) {
    _log.debug('Could not remove a leftover download', error: e);
    return false;
  }
}

/// An item whose spots [keys] were empty when it was asked for species ID.
typedef TransientDownloadNote = ({String mediaId, List<String> keys});

Future<void> _orLog(Future<void> Function() write) async {
  try {
    await write();
  } on Object catch (e) {
    _log.debug('Could not note a download for species ID', error: e);
  }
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
          key: 'cache_${kind.name}',
        ),
  ];
  final file = await networkVideoFile(item);
  if (file != null) {
    spots.add(
      DownloadSpot(exists: file.exists, remove: file.delete, key: 'video'),
    );
  }
  return spots;
}
