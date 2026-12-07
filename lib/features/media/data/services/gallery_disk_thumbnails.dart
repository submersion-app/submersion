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

  /// The pool key of [item]'s thumbnail at [width] x [height] pixels: the
  /// row's [prefixFor], a hash of the photo it points at, then the size.
  ///
  /// The photo is part of it, so a row relinked to another photo does not
  /// find the old one's picture. It follows the prefix, so [remove] still
  /// finds the old photo's copies by the row alone: every size, every photo
  /// the row has pointed at, whichever session stored them.
  static String keyFor(MediaItem item, int width, int height) =>
      '${prefixFor(item)}${_assetPart(item)}${width}x$height';

  /// The first part of every key of [item]'s copies: a hash of the row.
  ///
  /// The row id, so two rows never share a copy that one of them may
  /// remove. The hashed basis keeps these apart from the pool's content-hash
  /// keys and from local file thumbnails, and carries a version so a change
  /// of format can leave the old copies behind. Hex, so it holds nothing a
  /// prefix match could read as a pattern.
  static String prefixFor(MediaItem item) =>
      _hex('gallery-thumb-v3\u0000${item.id}');

  /// Sixteen hex characters of the photo [item] points at: enough to tell
  /// one row's photos apart.
  static String _assetPart(MediaItem item) =>
      _hex('asset\u0000${item.platformAssetId ?? ''}').substring(0, 16);

  static String _hex(String basis) =>
      sha256.convert(utf8.encode(basis)).toString();

  /// [item]'s copy at [width] x [height], or null when there is none.
  /// A stat, with no database read.
  Future<File?> cached(MediaItem item, int width, int height) async {
    final key = keyFor(item, width, height);
    try {
      return await (await _store()).peekThumb(key);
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

  /// Deletes every copy of [item]'s row: every size, and every photo the row
  /// has pointed at.
  Future<void> remove(MediaItem item) async {
    try {
      await (await _store()).removeWithPrefix(
        prefixFor(item),
        MediaCacheKind.thumb,
      );
    } on Object catch (e) {
      _log.debug(
        'Could not remove the gallery thumbnails of ${item.id}',
        error: e,
      );
    }
  }

  /// Deletes [item]'s copy at [width] x [height], if there is one.
  Future<void> removeCopy(MediaItem item, int width, int height) async {
    try {
      await (await _store()).remove(
        keyFor(item, width, height),
        MediaCacheKind.thumb,
      );
    } on Object catch (e) {
      _log.debug(
        'Could not remove a gallery thumbnail of ${item.id}',
        error: e,
      );
    }
  }

  Future<void> _discard(File? staged) async {
    if (staged == null) return;
    try {
      if (await staged.exists()) await staged.delete();
    } on FileSystemException {
      // Best-effort: an undeletable staging file is not worth surfacing.
    }
  }
}
