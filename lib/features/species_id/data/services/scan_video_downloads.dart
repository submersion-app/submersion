import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:submersion/core/services/logger_service.dart';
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
/// tidy) is cleared before the first download. How far a download has got
/// is told through [progressOf] and [changes].
///
/// The folder is [root]'s answer, asked when the first download starts, so
/// nothing is looked up for a scan that downloads nothing.
class ScanVideoDownloads {
  ScanVideoDownloads({required Future<String> Function() root, this.kept = 2})
    : _rootOf = root;

  final Future<String> Function() _rootOf;

  /// The folder, once found. A lookup that failed is not kept: the next
  /// download asks again.
  String? _root;

  /// How many downloaded videos stay at a time.
  final int kept;

  /// The videos here, least recently used first.
  final _files = <({String key, String path})>[];

  /// Downloads under way, by key, so chunks asking at once share one.
  final _pending = <String, Future<String?>>{};

  /// How far each download under way has got, 0 to 1, by key.
  final _progress = <String, double>{};

  /// Keys whose last download failed.
  final _failed = <String>{};

  /// Clearing what an earlier run left, once, before any download writes.
  Future<void>? _swept;

  final _changes = StreamController<void>.broadcast();

  /// Fires when a download starts, reaches another whole percent, or ends.
  Stream<void> get changes => _changes.stream;

  /// How far the download of [key] has got, 0 to 1. Null when none is under
  /// way, or the server did not say how big the video is.
  double? progressOf(String key) => _progress[key];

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

  Future<String?> _fileFor(
    String key,
    Future<ScanVideoSource> Function() open,
    String extension,
  ) async {
    final at = _files.indexWhere((f) => f.key == key);
    if (at >= 0) {
      final file = _files.removeAt(at);
      if (File(file.path).existsSync()) {
        // Used now: the last to go.
        _files.add(file);
        return file.path;
      }
    }
    final pending = _pending[key];
    if (pending != null) return pending;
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
    final name = key.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
    File? part;
    // This attempt answers for itself: an earlier failure no longer counts.
    _failed.remove(key);
    try {
      final root = await _rootPath();
      part = File(p.join(root, '$name.part'));
      await (_swept ??= _sweep(root));
      await Directory(root).create(recursive: true);
      final source = await open();
      final length = source.length;
      final sink = part.openWrite();
      try {
        if (length == null || length <= 0) {
          await sink.addStream(source.bytes);
        } else {
          var received = 0;
          var told = -1;
          void tell() {
            final fraction = (received / length).clamp(0.0, 1.0);
            final percent = (fraction * 100).floor();
            if (percent == told) return;
            told = percent;
            _progress[key] = fraction;
            _tell();
          }

          tell();
          await sink.addStream(
            source.bytes.map((piece) {
              received += piece.length;
              tell();
              return piece;
            }),
          );
        }
      } finally {
        await sink.close();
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
      // Names neither the server nor the key: the error says only what
      // went wrong.
      _log.warning('Could not download a video to scan: $e');
      _failed.add(key);
      try {
        if (part != null && await part.exists()) await part.delete();
      } on Object {
        // Gone with the folder at the latest.
      }
      return null;
    } finally {
      if (_progress.remove(key) != null) _tell();
    }
  }

  /// The extension for what the server sent as [type] (its parameters
  /// aside), else [named].
  static String _extensionFor(String? type, String named) {
    final bare = type?.split(';').first.trim().toLowerCase();
    return _extensionOfType[bare] ?? named;
  }

  /// Removes the least recently used videos past [kept].
  Future<void> _evict() async {
    while (_files.length > kept) {
      final oldest = _files.removeAt(0);
      try {
        await File(oldest.path).delete();
      } on FileSystemException {
        // Already gone.
      }
    }
  }

  Future<String> _rootPath() async => _root ??= await _rootOf();

  /// Clears [root] of what an earlier run left.
  static Future<void> _sweep(String root) async {
    try {
      final folder = Directory(root);
      if (await folder.exists()) await folder.delete(recursive: true);
    } on FileSystemException {
      // Cleared at the next run's first download.
    }
  }

  void _tell() {
    if (!_changes.isClosed) _changes.add(null);
  }

  /// Removes every video downloaded here.
  Future<void> dispose() async {
    _files.clear();
    _progress.clear();
    _failed.clear();
    await _changes.close();
    // A folder never looked up holds nothing of this run's.
    final root = _root;
    if (root != null) await _sweep(root);
  }
}
