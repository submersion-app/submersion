import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/species_id/data/services/video_identification_scan.dart';

final _log = LoggerService.forClass(ScanVideoDownloads);

/// A video to download: its bytes, and their number when the server says.
typedef ScanVideoSource = ({Stream<List<int>> bytes, int? length});

/// Videos a scan reads from a file here though they live on a server (an
/// Immich video streams to the player and is never stored on the device).
///
/// A scan reads its video chunk by chunk, each through the same reader, so
/// the video is downloaded on the first read and every later chunk reads
/// that file. One video is kept at a time: downloading another removes the
/// last, so a scan of a long clip costs its size once, never a library's.
/// How far a download has got is told through [progressOf] and [changes].
class ScanVideoDownloads {
  ScanVideoDownloads({required String root}) : _root = root;

  final String _root;

  /// The key of the video kept in [_root], and its file.
  String? _keptKey;
  String? _keptPath;

  /// Downloads under way, by key, so chunks asking at once share one.
  final _pending = <String, Future<String?>>{};

  /// How far each download under way has got, 0 to 1, by key.
  final _progress = <String, double>{};

  final _changes = StreamController<void>.broadcast();

  /// Fires when a download starts, reaches another whole percent, or ends.
  Stream<void> get changes => _changes.stream;

  /// How far the download of [key] has got, 0 to 1. Null when none is under
  /// way, or the server did not say how big the video is.
  double? progressOf(String key) => _progress[key];

  /// A reader over the video [key] names, fetched from [open] when first
  /// read. The reader answers null when the video cannot be fetched (the
  /// server refused it, the connection dropped): a scan reads that as a
  /// file that cannot be opened. A later read tries again.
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
    final kept = _keptPath;
    if (_keptKey == key && kept != null && File(kept).existsSync()) {
      return kept;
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
    final path = p.join(_root, '$name$extension');
    final part = File('$path.part');
    try {
      await Directory(_root).create(recursive: true);
      await _removeKept();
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
      await part.rename(path);
      _keptKey = key;
      _keptPath = path;
      return path;
    } on Object catch (e) {
      // Names neither the server nor the key: the error says only what
      // went wrong.
      _log.warning('Could not download a video to scan: $e');
      try {
        if (await part.exists()) await part.delete();
      } on Object {
        // Gone with the folder at the latest.
      }
      return null;
    } finally {
      if (_progress.remove(key) != null) _tell();
    }
  }

  void _tell() {
    if (!_changes.isClosed) _changes.add(null);
  }

  Future<void> _removeKept() async {
    final kept = _keptPath;
    _keptKey = null;
    _keptPath = null;
    if (kept == null) return;
    try {
      await File(kept).delete();
    } on FileSystemException {
      // Already gone.
    }
  }

  /// Removes every video downloaded here.
  Future<void> dispose() async {
    _keptKey = null;
    _keptPath = null;
    _progress.clear();
    await _changes.close();
    try {
      final root = Directory(_root);
      if (await root.exists()) await root.delete(recursive: true);
    } on FileSystemException {
      // The system clears its temporary folder in time.
    }
  }
}
