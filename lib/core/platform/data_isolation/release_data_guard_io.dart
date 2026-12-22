import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:submersion/core/constants/app_directories.dart';
import 'package:submersion/core/platform/data_isolation/data_isolation_config.dart';
import 'package:submersion/core/platform/data_isolation/data_isolation_seed_io.dart';
import 'package:submersion/core/platform/data_isolation/release_library_guard.dart';
import 'package:submersion/core/services/database_location_service.dart';

/// Where the release app keeps its data, as far as the platform tells. A
/// location it does not have or cannot name is null.
class ReleaseLocations {
  const ReleaseLocations({
    this.support,
    this.documents,
    this.temp,
    this.cache,
    this.library,
    this.database,
  });

  final String? support;
  final String? documents;
  final String? temp;
  final String? cache;
  final String? library;
  final String? database;
}

/// Throws [DataIsolationException] when this isolated run would work on the
/// release app's own data after all.
///
/// A folder named in [kDataDirVariable] can hold that data: `documents` in
/// it is the release app's `Documents` where file names ignore case, and on
/// Windows and Linux the preferences file has the same name in both. And a
/// `SUBMERSION_DB_PATH` that names the release library would leave a new
/// token in it, which the release app reads as a restored backup and answers
/// by resetting its sync.
void refuseReleaseData({
  required DataIsolation isolation,
  required ReleaseLocations release,
  required Map<String, String> environment,
}) {
  final releaseFolders = [
    release.support,
    release.documents,
    release.temp,
    release.cache,
    release.library,
  ].nonNulls;
  final shared = [
    for (final folder in [
      isolation.supportPath,
      isolation.documentsPath,
      isolation.tempPath,
      isolation.cachePath,
      isolation.libraryPath,
    ])
      if (releaseFolders.any((other) => isSameFile(folder, other))) folder,
    if (release.support case final support?
        when isSameFile(isolation.root, support))
      isolation.root,
    if (release.database case final database?
        when isSameFile(isolatedDatabasePath(isolation), database))
      database,
  ];
  if (shared.isNotEmpty) {
    throw DataIsolationException(
      'The data folder ${isolation.root} would share ${shared.first} with '
      'the release app. Set $kDataDirVariable to a folder of its own.',
    );
  }

  final named = environment['SUBMERSION_DB_PATH'];
  final database = release.database;
  if (named != null &&
      named.isNotEmpty &&
      database != null &&
      isSameFile(named, database)) {
    throw DataIsolationException(
      "SUBMERSION_DB_PATH names the release app's own library, $database. "
      'Unset it, then set $kSeedFromLiveVariable=1 to work on a copy, or '
      '$kLiveDataVariable=1 to work on the release data itself.',
    );
  }
}

/// The release app's libraries as far as this run can tell, for
/// [setReleaseLibraries]: the one its preferences name and, in a sandboxed
/// macOS build, the one of the app from GitHub Releases, whose preferences
/// are outside the container but which the folder picker still reaches.
List<String> releaseLibrariesOf(
  ReleaseLocations release,
  Map<String, String> environment,
) => [
  ?release.database,
  if (environment[kSandboxContainerVariable] != null)
    p.join(
      expandHome('~', environment),
      'Documents',
      kAppDocumentsFolder,
      DatabaseLocationService.databaseFilename,
    ),
];

/// Throws [DataIsolationException] when this folder's own preferences
/// ([isolatedPrefs], as the store holds them) already open the release app's
/// library, as when that app moved into a folder this one was using.
void refuseChosenReleaseLibrary({
  required DataIsolation isolation,
  required Map<String, Object> isolatedPrefs,
}) {
  final refusal = releaseLibraryRefusal(
    releaseDatabasePath(
      releasePrefs: isolatedPrefs,
      releaseDocumentsPath: isolation.documentsPath,
    ),
  );
  if (refusal == null) return;
  throw DataIsolationException(
    'The data folder ${isolation.root} is set to open it, but $refusal Or set '
    '$kDataDirVariable to another folder.',
  );
}

/// Throws [DataIsolationException] when [isolation]'s folder already holds a
/// folder an isolated run would use but no isolated run made it: startup
/// clears old files out of `temp`, and what is there is someone's own.
///
/// The preferences file tells the two apart: it is the first thing an
/// isolated run writes, and a broken one is only moved aside. The default
/// folder passes without it, as only dev runs make that one, so its
/// preferences can be deleted to start over.
void refuseForeignFolder({
  required DataIsolation isolation,
  required ReleaseLocations release,
}) {
  if (release.support case final support?
      when p.equals(isolation.root, devDefaultDataRoot(support))) {
    return;
  }
  final prefs = isolation.sharedPreferencesPath;
  if (File(prefs).existsSync() || File('$prefs.broken').existsSync()) return;
  for (final folder in [
    isolation.supportPath,
    isolation.documentsPath,
    isolation.tempPath,
    isolation.cachePath,
    isolation.libraryPath,
  ]) {
    if (FileSystemEntity.typeSync(folder) == FileSystemEntityType.notFound) {
      continue;
    }
    throw DataIsolationException(
      '$folder is there already, but not from a dev run: there is no '
      '${p.basename(prefs)} beside it. Set $kDataDirVariable to a new or '
      'empty folder.',
    );
  }
}
