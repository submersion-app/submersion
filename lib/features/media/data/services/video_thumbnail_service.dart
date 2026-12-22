import 'dart:convert';
import 'dart:io';
import 'dart:math' show Random;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/features/media/data/services/local_bookmark_storage.dart';
import 'package:submersion/features/media/data/services/local_media_platform.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';

/// Produces and caches OS-generated poster frames for local-file videos.
///
/// A poster is looked up by where the video is ([keyFor]: its path and
/// bookmark), never by reading it (issue #5546). The first key stat'ed the
/// source for its mtime and size, so a video on a network share that was
/// unmounted, or mounted but slow, could not find its own poster: the stat
/// failed, or waited on the share, on every tile render.
///
/// The cost is that a file replaced in place keeps its old poster until
/// `LocalFileResolver`'s once-a-session check on the original notices the
/// newer modification time and calls [remove]. Photo thumbnails make the same
/// trade (`LocalThumbnailCache.keyFor`).
///
/// Each video's posters share a folder, one file per requested size, so
/// [remove] drops all of them at once.
///
/// Nothing here throws: this runs while grid tiles render, and a failure
/// costs a poster (a null), never a tile.
class VideoThumbnailService {
  VideoThumbnailService({
    required LocalMediaPlatform platform,
    required LocalBookmarkStorage bookmarkStorage,
    required Future<Directory> Function() cacheDir,
  }) : _platform = platform,
       _bookmarkStorage = bookmarkStorage,
       _cacheDir = cacheDir;

  final LocalMediaPlatform _platform;
  final LocalBookmarkStorage _bookmarkStorage;
  final Future<Directory> Function() _cacheDir;
  Directory? _resolvedDir;
  static final _random = Random();

  /// [item]'s poster at [maxDimension] if one has been made, without
  /// touching the video itself. Null on a miss, or for a row with no path
  /// (only those get posters, see [generate]).
  Future<File?> cached(MediaItem item, {int maxDimension = 512}) async {
    final file = await _posterFile(item, maxDimension);
    if (file == null) return null;
    try {
      // Empty is the debris of a write cut short. Serving it would draw a
      // broken tile on every render; a miss makes a new one.
      if (await file.exists() && await file.length() > 0) return file;
    } on FileSystemException {
      // Unreadable entry: a miss.
    }
    return null;
  }

  /// Makes [item]'s poster at [maxDimension] from the video, caches it and
  /// returns its bytes. Null when no poster can be produced, leaving the
  /// caller to fall back to the raw-video placeholder.
  ///
  /// This reads the video, so on a volume that may be offline the caller
  /// checks the volume first: the native side no longer mounts a share to
  /// make a poster.
  Future<Uint8List?> generate(MediaItem item, {int maxDimension = 512}) async {
    final path = item.localPath;
    if (path == null || path.isEmpty) return null;

    // A bookmark we cannot read is not fatal: fall through with a null blob so
    // the native side can still try the plain path. LocalBookmarkStorage.read
    // base64-decodes the stored value (FormatException on a corrupt or legacy
    // entry) after a secure-storage read that can raise a PlatformException -
    // a keychain error on macOS, for instance. Letting either escape would
    // break this class's "null on failure" contract mid-render.
    Uint8List? blob;
    final ref = item.bookmarkRef;
    if (ref != null && ref.isNotEmpty) {
      try {
        blob = await _bookmarkStorage.read(ref);
      } on Object {
        blob = null;
      }
    }

    final bytes = await _platform.generateVideoThumbnail(
      path: path,
      bookmarkBlob: blob,
      maxDimension: maxDimension,
    );
    if (bytes == null) return null;

    final file = await _posterFile(item, maxDimension);
    if (file != null) {
      final source = await _statOf(path);
      final recorded = await _recordedSource(file.parent);
      // Posters already here were made from a different file: they go, so
      // the record below speaks for every poster that stays.
      if (source != null && recorded != null && recorded != source) {
        await remove(item);
      }
      await _write(file, bytes);
      if (source != null) await _record(file.parent, source);
    }
    return bytes;
  }

  /// Whether [item]'s video is no longer the file [poster] was made from.
  ///
  /// Compared with the modification time and size recorded when the posters
  /// were made, for equality: a clip copied over the old one by Finder or
  /// from a camera card keeps its own, older date, so "modified after the
  /// poster" alone would miss it. A poster with no record (one made where
  /// the video could not be stat'ed) falls back to that test. False when the
  /// video cannot be stat'ed: nothing to compare.
  Future<bool> sourceChanged(MediaItem item, File poster) async {
    final path = item.localPath;
    if (path == null || path.isEmpty) return false;
    final source = await _statOf(path);
    if (source == null) return false;
    final recorded = await _recordedSource(poster.parent);
    if (recorded != null) return recorded != source;
    try {
      final made = await poster.lastModified();
      return DateTime.fromMillisecondsSinceEpoch(source.$1).isAfter(made);
    } on FileSystemException {
      return false;
    }
  }

  /// The video's modification time (ms) and size, or null when it cannot be
  /// stat'ed.
  Future<(int, int)?> _statOf(String path) async {
    try {
      final stat = await File(path).stat();
      if (stat.type == FileSystemEntityType.notFound) return null;
      return (stat.modified.millisecondsSinceEpoch, stat.size);
    } on FileSystemException {
      return null;
    }
  }

  static const _sourceRecord = 'source';

  Future<(int, int)?> _recordedSource(Directory folder) async {
    try {
      final file = File(p.join(folder.path, _sourceRecord));
      if (!await file.exists()) return null;
      final parts = (await file.readAsString()).trim().split(' ');
      if (parts.length != 2) return null;
      final mtime = int.tryParse(parts[0]);
      final size = int.tryParse(parts[1]);
      return mtime == null || size == null ? null : (mtime, size);
    } on FileSystemException {
      return null;
    }
  }

  Future<void> _record(Directory folder, (int, int) source) => _write(
    File(p.join(folder.path, _sourceRecord)),
    Uint8List.fromList(utf8.encode('${source.$1} ${source.$2}')),
  );

  /// Drops every poster of [item], at every size. Best-effort.
  Future<void> remove(MediaItem item) async {
    final folder = await _itemFolder(item);
    if (folder == null) return;
    try {
      if (await folder.exists()) await folder.delete(recursive: true);
    } on FileSystemException {
      // Left for the scratch sweep, which ages these out.
    }
  }

  /// Writes [bytes] beside [file] and renames it into place, so a reader
  /// never sees a poster half written.
  Future<void> _write(File file, Uint8List bytes) async {
    // Its own staging name: two rows on one video can miss together, and
    // two writes into one staging file would publish a mixed poster.
    final staged = File(
      '${file.path}.${DateTime.now().microsecondsSinceEpoch}'
      '-${_random.nextInt(1 << 31)}.part',
    );
    try {
      await file.parent.create(recursive: true);
      await staged.writeAsBytes(bytes, flush: true);
      await staged.rename(file.path);
    } on FileSystemException {
      // Caching is best-effort; the caller still gets the fresh bytes.
      try {
        if (await staged.exists()) await staged.delete();
      } on FileSystemException {
        // Debris for the scratch sweep.
      }
    }
  }

  // Format-agnostic extension: the cache stores whatever encoded bytes the
  // platform returned (JPEG from macOS QuickLook, PNG from the Windows shell
  // and ffmpegthumbnailer). Nothing decodes by filename - images sniff the
  // container - so naming these .jpg would misdescribe most of them.
  Future<File?> _posterFile(MediaItem item, int maxDimension) async {
    final folder = await _itemFolder(item);
    return folder == null
        ? null
        : File(p.join(folder.path, '$maxDimension.img'));
  }

  Future<Directory?> _itemFolder(MediaItem item) async {
    final path = item.localPath;
    if (path == null || path.isEmpty) return null;
    final dir = await _resolveCacheDir();
    return dir == null ? null : Directory(p.join(dir.path, keyFor(item)));
  }

  /// Resolves (and memoises) the cache directory, or null when it cannot be
  /// determined.
  ///
  /// [_cacheDir] asks path_provider for a directory, which can throw (a
  /// `MissingPluginException` where path_provider has no implementation, or
  /// a `PlatformException` if the platform cannot supply the path). Letting
  /// that escape would break this class's "null on failure" contract and
  /// surface as an error tile during grid rendering. Instead we degrade to
  /// generating posters without a cache: slower on repeat views, but the
  /// thumbnails still appear.
  Future<Directory?> _resolveCacheDir() async {
    final cached = _resolvedDir;
    if (cached != null) return cached;
    try {
      return _resolvedDir = await _cacheDir();
    } on Object {
      return null;
    }
  }

  /// The folder name of [item]'s posters: a hash of where its video is.
  ///
  /// Built from the row alone, so finding a poster never touches the video.
  /// Both pointers count, as in `LocalThumbnailCache.keyFor`: two rows on
  /// one path with different bookmarks do not resolve to the same file.
  ///
  /// The version prefix leaves the posters cached under the first key (path,
  /// mtime, size and size requested, flat in the folder) unread; the scratch
  /// sweep ages them out.
  ///
  /// Also what `LocalFileResolver` coalesces poster requests by, so two
  /// tiles of one video share one request (issue #5587).
  static String keyFor(MediaItem item) {
    final basis =
        'video-poster-v2\u0000${item.localPath ?? ''}'
        '\u0000${item.bookmarkRef ?? ''}';
    return sha256.convert(utf8.encode(basis)).toString();
  }
}
