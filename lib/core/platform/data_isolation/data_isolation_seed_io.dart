import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqlite3/common.dart' show OpenMode, SqliteException;

import 'package:submersion/core/constants/app_directories.dart';
import 'package:submersion/core/platform/data_isolation/data_isolation_config.dart';
import 'package:submersion/core/platform/sqlite/raw_sqlite.dart';
import 'package:submersion/core/services/database_location_service.dart';
import 'package:submersion/core/services/security/database_security_sidecar.dart';

const _databaseFile = DatabaseLocationService.databaseFilename;

/// The release app's preferences that say where its library lives, as the
/// platform store holds them (with the `flutter.` prefix).
const _modeKey = 'flutter.${DatabaseLocationService.modeKey}';
const _customPathKey = 'flutter.${DatabaseLocationService.customPathKey}';
const _bookmarkKey = 'flutter.${DatabaseLocationService.bookmarkDataKey}';

const _findFlags = {'1', 'true', 'yes', 'on'};

/// Copies a library into [isolation] for [kSeedFromLiveVariable] set to
/// [seed], and returns what it did, for the log.
///
/// Skips when the folder already has a library (the variable stays set from
/// run to run) or when `SUBMERSION_DB_PATH` names the database anyway. A
/// [seed] of `1` finds the release app's library through [releasePrefs] and
/// [releaseDocuments], which must still answer for the release app; any
/// other value is the database file to copy. [openBookmark] and
/// [closeBookmark] grant the access a macOS custom folder needs.
Future<String> seedLibrary({
  required String seed,
  required DataIsolation isolation,
  required Map<String, String> environment,
  required Future<Map<String, Object>> Function() releasePrefs,
  required Future<String?> Function() releaseDocuments,
  Future<bool> Function(List<int> bookmark)? openBookmark,
  Future<void> Function()? closeBookmark,
}) async {
  // DatabaseLocationService.getDatabasePath reads the same variable.
  if (firstSetting(environment['SUBMERSION_DB_PATH']).isNotEmpty) {
    return 'Not copying a library: SUBMERSION_DB_PATH names the database.';
  }
  final target = isolatedDatabasePath(isolation);
  if (File(target).existsSync()) {
    return 'Not copying a library: $target exists. Delete it to copy again.';
  }

  if (!_findFlags.contains(seed.toLowerCase())) {
    await copyLibrary(source: seed, target: target);
    return 'Copied the library at $seed to $target';
  }

  final prefs = await releasePrefs();
  final documents = await releaseDocuments();
  if (documents == null) {
    throw const DataIsolationException(
      "Could not find the release app's documents folder to copy its "
      'library from.',
    );
  }
  final source = releaseDatabasePath(
    releasePrefs: prefs,
    releaseDocumentsPath: documents,
  );
  final bookmark = releaseFolderBookmark(prefs);
  final opened =
      bookmark != null && openBookmark != null && await openBookmark(bookmark);
  try {
    await copyLibrary(source: source, target: target);
  } finally {
    if (opened) await closeBookmark?.call();
  }
  return "Copied the release app's library at $source to $target";
}

/// Where an isolated run's library lives when nothing overrides it.
String isolatedDatabasePath(DataIsolation isolation) =>
    p.join(isolation.documentsPath, kAppDocumentsFolder, _databaseFile);

/// The release app's library, from its own preferences and documents
/// folder: a custom folder if it chose one, the documents folder otherwise.
String releaseDatabasePath({
  required Map<String, Object> releasePrefs,
  required String releaseDocumentsPath,
}) {
  final customPath = releasePrefs[_customPathKey];
  if (releasePrefs[_modeKey] == 'customFolder' &&
      customPath is String &&
      customPath.isNotEmpty) {
    return p.join(customPath, _databaseFile);
  }
  return p.join(releaseDocumentsPath, kAppDocumentsFolder, _databaseFile);
}

/// The macOS bookmark that opens the release app's custom folder, if any.
List<int>? releaseFolderBookmark(Map<String, Object> releasePrefs) {
  final data = releasePrefs[_bookmarkKey];
  if (releasePrefs[_modeKey] != 'customFolder' || data is! String) return null;
  try {
    return base64Decode(data);
  } on FormatException {
    return null;
  }
}

/// Copies the library at [source] to [target], which must not exist yet.
///
/// A plain library is copied with `VACUUM INTO` over a read-only
/// connection, a consistent copy even while the release app writes to it.
/// An encrypted one cannot be read without its key, so its files are copied
/// as they are, with the key file beside it: the copy then asks for the
/// library's passphrase once, like a new device. No keychain entry is read.
Future<void> copyLibrary({
  required String source,
  required String target,
}) async {
  if (!File(source).existsSync()) {
    throw DataIsolationException(
      'No library at $source to copy. Set $kSeedFromLiveVariable to the '
      'database file instead.',
    );
  }
  await Directory(p.dirname(target)).create(recursive: true);
  final partial = '$target.partial';
  _deleteIfPresent(partial);
  try {
    _vacuumInto(source, partial);
  } on SqliteException {
    _deleteIfPresent(partial);
    await File(source).copy(partial);
    final wal = File('$source-wal');
    if (wal.existsSync()) await wal.copy('$target-wal');
  }
  final sidecar = File(DatabaseSecuritySidecar.pathFor(source));
  if (sidecar.existsSync()) {
    await sidecar.copy(DatabaseSecuritySidecar.pathFor(target));
  }
  await File(partial).rename(target);
}

void _vacuumInto(String source, String target) {
  final db = RawSqlite.open(source, mode: OpenMode.readOnly);
  try {
    // Reading the schema fails at once on an encrypted file, before any
    // half-written copy exists.
    db.select('SELECT count(*) FROM sqlite_master');
    db.execute("VACUUM INTO '${target.replaceAll("'", "''")}'");
  } finally {
    db.close();
  }
}

void _deleteIfPresent(String path) {
  final file = File(path);
  if (file.existsSync()) file.deleteSync();
}
