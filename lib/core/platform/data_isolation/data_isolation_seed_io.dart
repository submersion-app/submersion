import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path/path.dart' as p;
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:sqlite3/common.dart' show SqliteException;

import 'package:submersion/core/constants/app_directories.dart';
import 'package:submersion/core/database/database_snapshot.dart';
import 'package:submersion/core/platform/data_isolation/data_isolation_config.dart';
import 'package:submersion/core/services/database_location_service.dart';
import 'package:submersion/core/services/security/database_security_sidecar.dart';
import 'package:submersion/core/services/sync/sync_preferences.dart';

const _databaseFile = DatabaseLocationService.databaseFilename;

/// The release app's preferences that say where its library lives, as the
/// platform store holds them (with the `flutter.` prefix).
const storageModeKey = 'flutter.${DatabaseLocationService.modeKey}';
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
///
/// Two runs started together on one folder copy one at a time: the second
/// waits up to [copyWait] and then keeps the first one's copy.
Future<String> seedLibrary({
  required String seed,
  required DataIsolation isolation,
  required SharedPreferencesStorePlatform isolatedPrefs,
  required Map<String, String> environment,
  required Future<Map<String, Object>> Function() releasePrefs,
  required Future<String?> Function() releaseDocuments,
  Future<String?> Function(List<int> bookmark)? openBookmark,
  Future<void> Function()? closeBookmark,
  @visibleForTesting Duration copyWait = const Duration(minutes: 1),
}) async {
  // The same test as DatabaseLocationService.getDatabasePath.
  final dbPathOverride = environment['SUBMERSION_DB_PATH'];
  if (dbPathOverride != null && dbPathOverride.isNotEmpty) {
    return 'Not copying a library: SUBMERSION_DB_PATH names the database.';
  }
  final target = isolatedDatabasePath(isolation);
  final kept =
      'Not copying a library: $target exists. Delete it to copy again.';
  if (File(target).existsSync()) return kept;
  return _oneCopyAtATime(isolation, copyWait, () async {
    if (File(target).existsSync()) return kept;
    return _seedMissingLibrary(
      seed: seed,
      target: target,
      isolatedPrefs: isolatedPrefs,
      environment: environment,
      releasePrefs: releasePrefs,
      releaseDocuments: releaseDocuments,
      openBookmark: openBookmark,
      closeBookmark: closeBookmark,
    );
  });
}

/// The file [seedLibrary] locks while it copies.
String seedLockPath(DataIsolation isolation) =>
    p.join(isolation.root, 'seed.lock');

/// Runs [copy] while no other dev run copies into [isolation]'s folder, or
/// throws after [wait].
///
/// The operating system holds the lock for the process and drops it when that
/// ends, a crash included. The file stays: removing it could take the lock
/// from a run that is just opening it.
Future<String> _oneCopyAtATime(
  DataIsolation isolation,
  Duration wait,
  Future<String> Function() copy,
) async {
  final file = File(seedLockPath(isolation));
  await file.parent.create(recursive: true);
  final handle = await file.open(mode: FileMode.append);
  try {
    final waited = Stopwatch()..start();
    while (!await _tryLock(handle)) {
      if (waited.elapsed >= wait) {
        throw DataIsolationException(
          'Another dev run is copying a library into ${isolation.root}. '
          'Start this one again when that is done.',
        );
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    return await copy();
  } finally {
    await handle.close();
  }
}

Future<bool> _tryLock(RandomAccessFile handle) async {
  try {
    await handle.lock();
    return true;
  } on FileSystemException {
    return false;
  }
}

/// [seedLibrary] once it is this run's turn and there is still no library at
/// [target].
Future<String> _seedMissingLibrary({
  required String seed,
  required String target,
  required SharedPreferencesStorePlatform isolatedPrefs,
  required Map<String, String> environment,
  required Future<Map<String, Object>> Function() releasePrefs,
  required Future<String?> Function() releaseDocuments,
  required Future<String?> Function(List<int> bookmark)? openBookmark,
  required Future<void> Function()? closeBookmark,
}) async {
  final sandboxHint = _sandboxHint(environment);
  if (!isOn(seed)) {
    final source = expandHome(seed, environment);
    if (!File(source).existsSync()) {
      throw DataIsolationException(
        '$kSeedFromLiveVariable names $source, which does not '
        'exist.$sandboxHint',
      );
    }
    _requireReadable(source, sandboxHint);
    await _copyWithFreshIdentity(isolatedPrefs, source, target);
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
        'database file instead.$sandboxHint',
      );
    }
    _requireReadable(source, sandboxHint);
    await _copyWithFreshIdentity(isolatedPrefs, source, target);
  } finally {
    if (openedFolder != null) await closeBookmark?.call();
  }
  return "Copied the release app's library at $source to $target.$sandboxHint";
}

/// What to know about finding a library from a sandboxed macOS build, or
/// empty: the app from GitHub Releases is not sandboxed, so its library is
/// out of reach, and one in the container can be an earlier dev build's.
String _sandboxHint(Map<String, String> environment) {
  final container = environment[kSandboxContainerVariable];
  if (container == null) return '';
  return ' This build is sandboxed: it reads only its container, not '
      '~/Documents/$kAppDocumentsFolder, where the Mac app from GitHub '
      'Releases keeps its library. ${copyIntoContainerSteps(container)}';
}

/// How to give a macOS build sandboxed in [container] a copy of a library
/// outside it.
String copyIntoContainerSteps(String container) =>
    'To work on a copy of that one, quit the app, copy $_databaseFile and '
    'whichever of $_databaseFile-wal, $_databaseFile-journal and '
    '${DatabaseSecuritySidecar.fileName} are beside it into '
    '~/Library/Containers/$container/Data/tmp and set $kSeedFromLiveVariable '
    'to the copy.';

/// Says that [source] cannot be read before anything is changed for it; the
/// copy would fail with a message about a database in use.
void _requireReadable(String source, String hint) {
  try {
    File(source).openSync().closeSync();
  } on FileSystemException catch (e) {
    throw DataIsolationException(
      'Could not read $source: ${e.osError?.message ?? e.message}.$hint',
    );
  }
}

/// Copies the library and has the launch give it a sync identity of its own.
/// The note goes first, so a crash in between cannot leave a copy without
/// it, and goes away again when there is no copy after all.
Future<void> _copyWithFreshIdentity(
  SharedPreferencesStorePlatform prefs,
  String source,
  String target,
) async {
  await _requestFreshIdentity(prefs);
  try {
    await copyLibrary(source: source, target: target);
  } catch (_) {
    await prefs.remove(_freshIdentityKey);
    rethrow;
  }
}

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
  if (releasePrefs[storageModeKey] == 'customFolder' &&
      customPath is String &&
      customPath.isNotEmpty) {
    return p.join(customPath, _databaseFile);
  }
  return p.join(releaseDocumentsPath, kAppDocumentsFolder, _databaseFile);
}

/// The macOS bookmark that opens the release app's custom folder, if any.
List<int>? releaseFolderBookmark(Map<String, Object> releasePrefs) {
  final data = releasePrefs[_bookmarkKey];
  if (releasePrefs[storageModeKey] != 'customFolder' || data is! String) {
    return null;
  }
  try {
    return base64Decode(data);
  } on FormatException {
    return null;
  }
}

/// Copies the library at [source] to [target], which must not exist yet.
///
/// A plain library is copied with [vacuumIntoSnapshot], as backups are: a
/// consistent copy even while the release app writes to it, and one that
/// first recovers a library a crash left half-written.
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
      await vacuumIntoSnapshot(sourcePath: source, targetPath: partial);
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

void _deleteIfPresent(String path) {
  final file = File(path);
  if (file.existsSync()) file.deleteSync();
}
