import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/services/storage/shared_scratch_folder.dart';
import 'package:submersion/features/media/data/services/cancellable_transfer.dart';
import 'package:submersion/features/media/domain/value_objects/video_version.dart';
import 'package:submersion/features/species_id/data/services/video_identification_scan.dart';

final _log = LoggerService.forClass(ScanVideoDownloads);

/// A video to download: its bytes, their number when the server says, and
/// the media type it was sent as, when given.
typedef ScanVideoSource = ({
  Stream<List<int>> bytes,
  int? length,
  String? type,
});

/// The extension a file of each video type is opened by: a decoder that
/// picks the format by name reads an MP4 named `.mkv` as a Matroska file.
const _extensionOfType = {
  'video/mp4': '.mp4',
  'video/quicktime': '.mov',
  'video/webm': '.webm',
  'video/x-matroska': '.mkv',
  'video/x-msvideo': '.avi',
  'video/3gpp': '.3gp',
  'video/mp2t': '.ts',
};

/// Videos a scan reads from a file here though they live on a server (an
/// Immich video streams to the player and is never stored on the device).
///
/// A scan reads its video chunk by chunk, each through the same reader, so
/// the video is downloaded on the first read and every later chunk reads
/// that file. The [kept] most recently used videos stay: a scan put back
/// while another video is analysed resumes on its own file, and older ones
/// are removed, so a run of scans costs a few clips' space, never a
/// library's. What an earlier run left (the app was killed before it could
/// tidy) is cleared at the next start ([clearLeftovers]), and in any case
/// before the first download, unless another copy of the app is using the
/// folder. How far a download has got is told through [progressOf] and
/// [changes].
///
/// The original of a video (issue #6158) is kept apart from its smaller
/// copy, so neither ever answers for the other. One stays at a time, as it
/// can be several GB, with any that [inUse] says still wait for their scan.
///
/// The folder is [root]'s answer, asked when the first download starts, so
/// nothing is looked up for a scan that downloads nothing.
class ScanVideoDownloads {
  ScanVideoDownloads({
    required Future<String> Function() root,
    this.kept = 2,
    this.inUse,
  }) : _rootOf = root;

  final Future<String> Function() _rootOf;

  /// The folder, once found. A lookup that failed is not kept: the next
  /// download asks again.
  String? _root;

  /// How many smaller copies stay at a time.
  final int kept;

  /// Whether the original of a media id is still to be scanned, so it is
  /// not removed to make room.
  bool Function(String mediaId)? inUse;

  /// How many originals stay besides those [inUse].
  static const _keptOriginals = 1;

  static const _originalPrefix = 'original:';

  static String _originalKey(String mediaId) => '$_originalPrefix$mediaId';

  /// The videos here, least recently used first.
  final _files = <({String key, String path})>[];

  /// Downloads under way, by key, so chunks asking at once share one.
  final _pending = <String, Future<String?>>{};

  /// The downloads under way, by key.
  final _transfers = <String, CancellableTransfer>{};

  /// Keys whose last download failed.
  final _failed = <String>{};

  /// Shared with any other copy of the app that runs: its videos stay.
  final _folder = SharedScratchFolder();

  /// Clearing what an earlier run left, once, before any download writes.
  Future<void>? _swept;

  final _changes = StreamController<void>.broadcast();

  /// Fires when a download starts, reaches another whole percent, or ends.
  Stream<void> get changes => _changes.stream;

  /// How far the download of [key] has got, 0 to 1. Null when none is under
  /// way, or the server did not say how big the video is.
  double? progressOf(String key) => _transfers[key]?.progress;

  /// As [progressOf], for the original of [mediaId].
  double? originalProgressOf(String mediaId) =>
      progressOf(_originalKey(mediaId));

  /// Whether the last download of [key] failed, so a scan of it read no
  /// file. Cleared by the next download that succeeds.
  bool failedLast(String key) => _failed.contains(key);

  /// A reader over the video [key] names, fetched from [open] when first
  /// read, into a file named with [extension] unless the server says what
  /// type it sent. The reader answers null when the video cannot be
  /// fetched (the server refused it, the connection dropped): a scan reads
  /// that as a file that cannot be opened. A later read tries again.
  VideoFileReader readerFor(
    String key,
    Future<ScanVideoSource> Function() open, {
    String extension = '.mp4',
  }) => <T>(Future<T> Function(String path) read) async {
    final path = await _fileFor(key, open, extension);
    if (path == null) return null;
    return read(path);
  };

  /// The original of [mediaId], fetched from [open] unless it is here;
  /// null when it could not be fetched, or was cancelled.
  Future<String?> fetchOriginal(
    String mediaId,
    Future<ScanVideoSource> Function() open, {
    String extension = '.mp4',
  }) => _fileFor(_originalKey(mediaId), open, extension);

  /// Where the original of [mediaId] is, when it is here; fetches nothing.
  String? originalPathOf(String mediaId) => _here(_originalKey(mediaId));

  /// Ends the download of [mediaId]'s [version] at once: whoever waits on
  /// it gets null, and its partial file goes. Returns whether there was
  /// one.
  bool cancel(String mediaId, {required VideoVersion version}) {
    final transfer =
        _transfers[version == VideoVersion.original
            ? _originalKey(mediaId)
            : mediaId];
    if (transfer == null || transfer.cancelled) return false;
    transfer.cancel();
    return true;
  }

  /// Removes the original of [mediaId], which nothing will scan.
  Future<void> discardOriginal(String mediaId) async {
    final path = _here(_originalKey(mediaId));
    if (path == null) return;
    _files.removeWhere((f) => f.path == path);
    try {
      await File(path).delete();
    } on FileSystemException {
      // Gone with the folder at the latest.
    }
  }

  /// Clears what an earlier run of the app left, which is otherwise done
  /// before the first download: one may never come, and an original can be
  /// several GB. Nothing downloaded since the app started goes.
  Future<void> clearLeftovers() async {
    try {
      final root = await _rootPath();
      await (_swept ??= _folder.join(root));
    } on Object catch (e) {
      _log.debug('Could not clear old videos to scan: ${_reasonOf(e)}');
    }
  }

  /// Removes what no longer has a reason to stay, such as an original that
  /// has been scanned since a newer one arrived.
  Future<void> trim() => _evict();

  /// The file of [key] when it is here, now the last to go.
  String? _here(String key) {
    final at = _files.indexWhere((f) => f.key == key);
    if (at < 0) return null;
    final file = _files.removeAt(at);
    if (!File(file.path).existsSync()) return null;
    _files.add(file);
    return file.path;
  }

  Future<String?> _fileFor(
    String key,
    Future<ScanVideoSource> Function() open,
    String extension,
  ) async {
    if (_here(key) case final here?) return here;
    final pending = _pending[key];
    if (pending != null) {
      if (!(_transfers[key]?.cancelled ?? false)) return pending;
      // Cancelled and still tidying up: its partial file has to be gone
      // before a new download writes one under the same name.
      await pending;
      return _fileFor(key, open, extension);
    }
    final download = _download(key, open, extension);
    _pending[key] = download;
    try {
      return await download;
    } finally {
      unawaited(_pending.remove(key));
    }
  }

  Future<String?> _download(
    String key,
    Future<ScanVideoSource> Function() open,
    String extension,
  ) async {
    // Named for this process too: another copy of the app can be downloading
    // the same video.
    final name = '${key.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_')}_$pid';
    File? part;
    final transfer = _transfers[key] = CancellableTransfer(onProgress: _tell);
    // This attempt answers for itself: an earlier failure no longer counts.
    _failed.remove(key);
    try {
      final root = await _rootPath();
      part = File(p.join(root, '$name.part'));
      await (_swept ??= _folder.join(root));
      await Directory(root).create(recursive: true);
      final source = await transfer.race(
        open().then((source) {
          // Answered after a cancel: nobody reads it, so the connection is
          // let go here.
          if (transfer.cancelled) {
            unawaited(source.bytes.listen(null).cancel());
          }
          return source;
        }),
      );
      final sink = part.openWrite();
      try {
        await sink.addStream(
          transfer.follow(source.bytes, length: source.length),
        );
      } finally {
        await sink.close();
      }
      // A server can answer that all is well and send nothing. Kept, the
      // empty file would stand for the video from then on.
      if (await part.length() == 0) {
        throw http.ClientException('No video: the answer was empty');
      }
      final path = p.join(
        root,
        '$name${_extensionFor(source.type, extension)}',
      );
      await part.rename(path);
      _failed.remove(key);
      _files.add((key: key, path: path));
      await _evict();
      return path;
    } on Object catch (e) {
      // Asked of the transfer: cancelled before its first bytes, the error
      // of closing a file never written takes the place of its own.
      if (transfer.cancelled) {
        _log.debug('A download of a video to scan was cancelled');
      } else {
        _log.warning('Could not download a video to scan: ${_reasonOf(e)}');
        _failed.add(key);
      }
      try {
        if (part != null && await part.exists()) await part.delete();
      } on Object {
        // Gone with the folder at the latest.
      }
      return null;
    } finally {
      _transfers.remove(key);
      if (transfer.progress != null) _tell();
    }
  }

  /// What went wrong in [e], without the address or the key it failed for:
  /// a share's address carries what opens the album, and the text of an
  /// error of the network or of HTTP names it.
  static String _reasonOf(Object e) => switch (e) {
    // Ours says what the server answered, and gives no address.
    http.ClientException(uri: null, :final message) => message,
    FileSystemException(:final osError?) => 'file error ${osError.message}',
    SocketException(:final osError?) => 'no connection, ${osError.message}',
    _ => '${e.runtimeType}',
  };

  /// The extension for what the server sent as [type] (its parameters
  /// aside), else [named].
  static String _extensionFor(String? type, String named) {
    final bare = type?.split(';').first.trim().toLowerCase();
    return _extensionOfType[bare] ?? named;
  }

  /// Removes the least recently used smaller copies past [kept], and the
  /// originals past [_keptOriginals] that no scan waits for.
  Future<void> _evict() async {
    bool isOriginal(({String key, String path}) file) =>
        file.key.startsWith(_originalPrefix);
    bool waited(({String key, String path}) file) =>
        inUse?.call(file.key.substring(_originalPrefix.length)) ?? false;
    final copies = _files.where((f) => !isOriginal(f)).toList();
    final originals = _files.where(isOriginal).toList();
    final gone = [
      ...copies.take(math.max(0, copies.length - kept)),
      // The newest stays whether or not its scan has been asked for yet.
      ...originals
          .take(math.max(0, originals.length - _keptOriginals))
          .where((f) => !waited(f)),
    ];
    for (final file in gone) {
      _files.remove(file);
      try {
        await File(file.path).delete();
      } on FileSystemException {
        // Already gone.
      }
    }
  }

  Future<String> _rootPath() async => _root ??= await _rootOf();

  void _tell() {
    if (!_changes.isClosed) _changes.add(null);
  }

  /// Removes every video downloaded here.
  Future<void> dispose() async {
    final own = [for (final file in _files) file.path];
    _files.clear();
    for (final transfer in _transfers.values) {
      transfer.cancel();
    }
    _failed.clear();
    await _changes.close();
    // A folder never looked up holds nothing of this run's.
    final root = _root;
    if (root == null) return;
    await _swept;
    if (await _folder.leave(root)) return;
    for (final path in own) {
      try {
        await File(path).delete();
      } on FileSystemException {
        // Cleared once no copy of the app uses the folder.
      }
    }
  }
}
