import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'package:submersion/core/models/log_entry.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media_store/data/media_cache_store.dart';

/// On-disk copies of the thumbnails the photo library hands a grid tile
/// (issue #5332).
///
/// Photos library rows were left out of the thumbnail disk cache (issue
/// #3337) because the operating system thumbnails them. But asking for one
/// is two platform channel round trips and, for a video, a poster frame
/// made on the spot, at most four at a time, and its bytes lived only in a
/// small memory cache. Scrolling back over a large library, or opening it
/// after a restart, asked the library for everything again: the tiles
/// flashed their placeholders and the scroll stuttered. A copy here is a
/// file read, and a tile drawn from a file paints on its first frame when
/// it comes back into view (`MediaTileImageMemo`).
///
/// The copies sit in the media cache's thumbnail pool, so they count
/// against the diver's disk cache size and are evicted with everything
/// else there. They are kept at the size each tile asked for: a tile size
/// has its own copy, so no thumbnail is drawn softer than it was before.
///
/// Nothing here throws. This runs while grid tiles render, and a cache that
/// cannot be opened or written must cost the copy, not the tile: every
/// failure is a miss, and the caller serves the library's bytes as before.
class GalleryDiskThumbnails {
  GalleryDiskThumbnails({required Future<MediaCacheStore> Function() store})
    : _store = store;

  /// Looked up per call rather than held: the store captures the cache
  /// database, which a database location change replaces.
  final Future<MediaCacheStore> Function() _store;

  final _log = LoggerService.forClass(
    GalleryDiskThumbnails,
    category: LogCategory.media,
  );

  /// The keys stored or found this session, by media id, which is what
  /// [remove] can reach. A size is part of the key, and the sizes a row was
  /// drawn at are not written down anywhere; a copy no session touches
  /// leaves through the pool's ordinary eviction.
  final Map<String, Set<String>> _keysByItem = {};

  /// The pool key of [item]'s thumbnail at [width] x [height] pixels.
  ///
  /// The asset id is part of it, so a row relinked to another photo does not
  /// find the old one's picture, and the row id, so two rows never share a
  /// copy that one of them may remove. The prefix keeps these apart from the
  /// pool's content-hash keys and from local file thumbnails, and carries a
  /// version so a change of format can leave the old copies behind.
  static String keyFor(MediaItem item, int width, int height) {
    final basis =
        'gallery-thumb-v1\u0000${item.platformAssetId ?? ''}'
        '\u0000${item.id}\u0000${width}x$height';
    return sha256.convert(utf8.encode(basis)).toString();
  }

  /// [item]'s copy at [width] x [height], or null when there is none.
  /// A stat, with no database read.
  Future<File?> cached(MediaItem item, int width, int height) async {
    final key = keyFor(item, width, height);
    try {
      final file = await (await _store()).peekThumb(key);
      if (file != null) _note(item, key);
      return file;
    } on Object catch (e) {
      _log.debug(
        'Gallery thumbnail cache unavailable for ${item.id}',
        error: e,
      );
      return null;
    }
  }

  /// Stores [bytes] as [item]'s copy at [width] x [height] and returns the
  /// file, or null when it could not be written.
  Future<File?> put(
    MediaItem item,
    int width,
    int height,
    Uint8List bytes,
  ) async {
    if (bytes.isEmpty) return null;
    final key = keyFor(item, width, height);
    File? staged;
    try {
      final store = await _store();
      staged = await store.stagingFile();
      await staged.writeAsBytes(bytes, flush: true);
      final file = await store.put(
        key,
        MediaCacheKind.thumb,
        staged,
        extension: MediaCacheStore.thumbExtension,
      );
      _note(item, key);
      return file;
    } on Object catch (e) {
      _log.debug(
        'Could not store the gallery thumbnail of ${item.id}',
        error: e,
      );
      await _discard(staged);
      return null;
    }
  }

  /// Deletes [item]'s copies stored or found this session.
  Future<void> remove(MediaItem item) async {
    final keys = _keysByItem.remove(item.id);
    if (keys == null) return;
    try {
      final store = await _store();
      for (final key in keys) {
        await store.remove(key, MediaCacheKind.thumb);
      }
    } on Object catch (e) {
      _log.debug(
        'Could not remove the gallery thumbnails of ${item.id}',
        error: e,
      );
    }
  }

  void _note(MediaItem item, String key) =>
      (_keysByItem[item.id] ??= <String>{}).add(key);

  Future<void> _discard(File? staged) async {
    if (staged == null) return;
    try {
      if (await staged.exists()) await staged.delete();
    } on FileSystemException {
      // Best-effort: an undeletable staging file is not worth surfacing.
    }
  }
}
