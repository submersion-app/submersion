import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:sqlite3/common.dart' show OpenMode, SqliteException;

import 'package:submersion/core/constants/app_directories.dart';
import 'package:submersion/core/platform/data_isolation/data_isolation_config.dart';
import 'package:submersion/core/platform/sqlite/raw_sqlite.dart';
import 'package:submersion/core/services/database_location_service.dart';
import 'package:submersion/core/services/security/database_security_sidecar.dart';
import 'package:submersion/core/services/sync/sync_preferences.dart';

const _databaseFile = DatabaseLocationService.databaseFilename;

/// The release app's preferences that say where its library lives, as the
/// platform store holds them (with the `flutter.` prefix).
const _modeKey = 'flutter.${DatabaseLocationService.modeKey}';
const _customPathKey = 'flutter.${DatabaseLocationService.customPathKey}';
const _bookmarkKey = 'flutter.${DatabaseLocationService.bookmarkDataKey}';

const _freshIdentityKey = 'flutter.$syncFreshIdentityPendingPrefsKey';

/// Copies a library into [isolation] for [kSeedFromLiveVariable] set to
/// [seed], and returns what it did, for the log.
///
/// Skips when the folder already has a library (the variable stays set from
/// run to run) or when `SUBMERSION_DB_PATH` names the database anyway. A
/// [seed] that is on (`1`, `true`) finds the release app's library through
/// [releasePrefs] and [releaseDocuments], which must still answer for the
/// release app; any other value is the database file to copy.
/// [openBookmark] grants the access a macOS custom folder needs and returns
/// the folder it resolves to (null when it cannot); [closeBookmark] ends it.
///
/// The copy carries the release app's sync device id, so [isolatedPrefs]
/// first gets a note that makes the launch replace it: two installs that
/// sync under one id overwrite each other's uploads. A note rather than an
/// edit of the copy, because an encrypted one cannot be edited here.
Future<String> seedLibrary({
  required String seed,
  required DataIsolation isolation,
  required SharedPreferencesStorePlatform isolatedPrefs,
  required Map<String, String> environment,
  required Future<Map<String, Object>> Function() releasePrefs,
  required Future<String?> Function() releaseDocuments,
  Future<String?> Function(List<int> bookmark)? openBookmark,
  Future<void> Function()? closeBookmark,
}) async {
  // The same test as DatabaseLocationService.getDatabasePath.
  final dbPathOverride = environment['SUBMERSION_DB_PATH'];
  if (dbPathOverride != null && dbPathOverride.isNotEmpty) {
    return 'Not copying a library: SUBMERSION_DB_PATH names the database.';
  }
  final target = isolatedDatabasePath(isolation);
  if (File(target).existsSync()) {
    return 'Not copying a library: $target exists. Delete it to copy again.';
  }

  if (!isOn(seed)) {
    final source = expandHome(seed, environment);
    if (!File(source).existsSync()) {
      throw DataIsolationException(
        '$kSeedFromLiveVariable names $source, which does not exist.',
      );
    }
    await _requestFreshIdentity(isolatedPrefs);
    await copyLibrary(source: source, target: target);
    return 'Copied the library at $source to $target';
  }

  final prefs = await releasePrefs();
  final documents = await releaseDocuments();
  if (documents == null) {
    throw const DataIsolationException(
      "Could not find the release app's documents folder to copy its "
      'library from.',
    );
  }
  final bookmark = releaseFolderBookmark(prefs);
  final openedFolder = bookmark == null || openBookmark == null
      ? null
      : await openBookmark(bookmark);
  if (bookmark != null && openBookmark != null && openedFolder == null) {
    throw DataIsolationException(
      "Could not open the release app's library folder "
      '${prefs[_customPathKey]} through its bookmark. Set '
      '$kSeedFromLiveVariable to the database file instead.',
    );
  }
  // A moved folder's bookmark still resolves; the stored path does not.
  final source = openedFolder == null
      ? releaseDatabasePath(
          releasePrefs: prefs,
          releaseDocumentsPath: documents,
        )
      : p.join(openedFolder, _databaseFile);
  try {
    if (!File(source).existsSync()) {
      throw DataIsolationException(
        "No library at $source to copy. Set $kSeedFromLiveVariable to the "
        'database file instead.',
      );
    }
    await _requestFreshIdentity(isolatedPrefs);
    await copyLibrary(source: source, target: target);
  } finally {
    if (openedFolder != null) await closeBookmark?.call();
  }
  return "Copied the release app's library at $source to $target";
}

/// Before the copy, so a crash in between cannot leave a copy without it.
Future<void> _requestFreshIdentity(SharedPreferencesStorePlatform prefs) async {
  if (!await prefs.setValue('Bool', _freshIdentityKey, true)) {
    throw const DataIsolationException(
      "Could not save the isolated folder's preferences, so no library was "
      'copied.',
    );
  }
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
/// Only a file with no SQLite header and a key file beside it counts as
/// encrypted. Any other library that cannot be read (busy, damaged) throws:
/// copying its files one by one could mix two states of it.
///
/// Files a deleted library left behind (its journal, WAL or key file) are
/// removed first: SQLite would replay a stale WAL onto the new copy.
Future<void> copyLibrary({
  required String source,
  required String target,
}) async {
  if (!File(source).existsSync()) {
    throw DataIsolationException('No library at $source to copy.');
  }
  await Directory(p.dirname(target)).create(recursive: true);
  final partial = '$target.partial';
  for (final leftover in [
    partial,
    '$target-wal',
    '$target-shm',
    '$target-journal',
    DatabaseSecuritySidecar.pathFor(target),
  ]) {
    _deleteIfPresent(leftover);
  }
  if (isEncryptedDatabaseFile(source) &&
      DatabaseSecuritySidecar.existsFor(source)) {
    await File(source).copy(partial);
    // Whichever the library's journal mode left: without its rollback
    // journal, a copy taken after a crash keeps a half-written change.
    for (final suffix in ['-wal', '-journal']) {
      final journal = File('$source$suffix');
      if (journal.existsSync()) await journal.copy('$target$suffix');
    }
  } else {
    try {
      _vacuumInto(source, partial);
    } on SqliteException catch (e) {
      _deleteIfPresent(partial);
      throw DataIsolationException(
        'Could not copy the library at $source: ${e.message}. If the release '
        'app is using it, quit that app and start again.',
      );
    }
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
    // Wait out a short write by the release app.
    db.execute('PRAGMA busy_timeout = 5000');
    db.execute("VACUUM INTO '${target.replaceAll("'", "''")}'");
  } finally {
    db.close();
  }
}

void _deleteIfPresent(String path) {
  final file = File(path);
  if (file.existsSync()) file.deleteSync();
}
