import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'package:submersion/core/platform/data_isolation/data_isolation_config.dart';
import 'package:submersion/core/services/storage/scratch_sweep.dart'
    show lastTouched;

/// Answers every app-owned folder from [isolation]. Downloads and Android
/// external storage belong to the user, so they come from [delegate].
class IsolatedPathProvider extends PathProviderPlatform {
  IsolatedPathProvider({required this.isolation, required this.delegate});

  final DataIsolation isolation;
  final PathProviderPlatform delegate;

  @override
  Future<String?> getApplicationSupportPath() async =>
      _created(isolation.supportPath);

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      _created(isolation.documentsPath);

  @override
  Future<String?> getTemporaryPath() async => _created(isolation.tempPath);

  @override
  Future<String?> getApplicationCachePath() async =>
      _created(isolation.cachePath);

  @override
  Future<String?> getLibraryPath() async => _created(isolation.libraryPath);

  @override
  Future<String?> getDownloadsPath() => delegate.getDownloadsPath();

  @override
  Future<String?> getExternalStoragePath() => delegate.getExternalStoragePath();

  @override
  Future<List<String>?> getExternalCachePaths() =>
      delegate.getExternalCachePaths();

  @override
  Future<List<String>?> getExternalStoragePaths({StorageDirectory? type}) =>
      delegate.getExternalStoragePaths(type: type);

  static String _created(String path) {
    Directory(path).createSync(recursive: true);
    return path;
  }
}

/// Answers `Directory.systemTemp` with the isolated run's own folder: code
/// that keeps something there, such as the notes about a graphics device that
/// ended the app, would otherwise share it with the release app.
///
/// Dart holds overrides per isolate, so a worker isolate that asks for
/// `Directory.systemTemp` itself still gets the shared one.
final class IsolatedTempOverrides extends IOOverrides {
  IsolatedTempOverrides(this.tempPath);

  final String tempPath;

  @override
  Directory getSystemTempDirectory() =>
      Directory(IsolatedPathProvider._created(tempPath));
}

/// How long a temporary file outlives its last change in an isolated run,
/// roughly what macOS gives its own temporary folder.
const kIsolatedTempMaxAge = Duration(days: 3);

/// Whether [entry] and, in a folder, everything below it last changed before
/// [cutoff]. A folder's own times do not move when a file deeper in it does.
bool _unchangedSince(
  DateTime cutoff,
  FileSystemEntity entry,
  DateTime Function(FileStat stat) touchedAt,
) =>
    touchedAt(entry.statSync()).isBefore(cutoff) &&
    (entry is! Directory ||
        entry
            .listSync(followLinks: false)
            .every((below) => _unchangedSince(cutoff, below, touchedAt)));

/// Removes entries of [tempPath] unchanged for [maxAge], by [touchedAt]: not
/// by the modified time alone, which a copy takes from its source, because
/// another run on this folder may have made that copy a moment ago.
///
/// The operating system never cleans an isolated run's temporary folder,
/// which lives in its data folder, so the main window's startup does it
/// instead; a pop-out window's must not, because the app it belongs to is
/// using that folder.
/// Best effort: what cannot be read or removed is left for the next start.
void pruneStaleTemp(
  String tempPath, {
  Duration maxAge = kIsolatedTempMaxAge,
  DateTime? now,
  @visibleForTesting DateTime Function(FileStat stat) touchedAt = lastTouched,
}) {
  final cutoff = (now ?? DateTime.now()).subtract(maxAge);
  final List<FileSystemEntity> entries;
  try {
    entries = Directory(tempPath).listSync(followLinks: false);
  } on FileSystemException {
    return;
  }
  for (final entry in entries) {
    try {
      if (_unchangedSince(cutoff, entry, touchedAt)) {
        entry.deleteSync(recursive: true);
      }
    } on FileSystemException {
      // Left for the next start.
    }
  }
}
