import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:submersion/core/constants/app_directories.dart';
import 'package:submersion/core/platform/data_isolation/data_isolation_config.dart';
import 'package:submersion/core/platform/data_isolation/data_isolation_seed_io.dart';
import 'package:submersion/core/platform/data_isolation/path_lookup.dart';
import 'package:submersion/core/platform/data_isolation/release_library_guard.dart';
import 'package:submersion/core/services/database_location_service.dart';
import 'package:submersion/core/services/same_folder_probe.dart';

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
    this.movedDatabase,
  });

  final String? support;
  final String? documents;
  final String? temp;
  final String? cache;
  final String? library;
  final String? database;

  /// Its library where the bookmark of its custom folder leads (macOS), which
  /// it follows when that folder was moved or renamed.
  final String? movedDatabase;
}

/// Throws [DataIsolationException] when this isolated run would work on the
/// release app's own data after all, or when its folder does not answer, so
/// that nobody can tell.
///
/// A folder named in [kDataDirVariable] can hold that data: `documents` in
/// it is the release app's `Documents` where file names ignore case, and on
/// Windows and Linux the preferences file has the same name in both. And a
/// `SUBMERSION_DB_PATH` that names the release library would leave a new
/// token in it, which the release app reads as a restored backup and answers
/// by resetting its sync.
Future<void> refuseReleaseData({
  required DataIsolation isolation,
  required ReleaseLocations release,
  required Map<String, String> environment,
  Duration timeout = folderProbeTimeout,
}) async {
  final lookup = PathLookup(timeout: timeout);
  final libraries = releaseLibrariesOf(release, environment);
  final pairs = [
    for (final own in [
      isolation.supportPath,
      isolation.documentsPath,
      isolation.tempPath,
      isolation.cachePath,
      isolation.libraryPath,
    ])
      for (final other in [
        release.support,
        release.documents,
        release.temp,
        release.cache,
        release.library,
      ].nonNulls)
        (own, other),
    if (release.support case final support?) (isolation.root, support),
    for (final library in libraries)
      (isolatedDatabasePath(isolation), library.path),
  ];
  final found = await Future.wait([
    for (final (own, other) in pairs) lookup.compare(own, other),
  ]);
  final shared = found.indexOf(FolderIdentity.same);
  if (shared >= 0) {
    throw DataIsolationException(
      'The data folder ${isolation.root} would share ${pairs[shared].$1} with '
      'the release app. Set $kDataDirVariable to a folder of its own.',
    );
  }
  if (found.contains(FolderIdentity.unknown)) {
    throw DataIsolationException(
      'The data folder ${isolation.root} did not answer in time. Check that '
      'it can be reached, or set $kDataDirVariable to another folder.',
    );
  }

  final named = environment['SUBMERSION_DB_PATH'];
  if (named == null || named.isEmpty) return;
  final identities = await Future.wait([
    for (final library in libraries) lookup.compare(named, library.path),
  ]);
  final own = identities.indexOf(FolderIdentity.same);
  if (own >= 0) {
    throw DataIsolationException(
      "SUBMERSION_DB_PATH names the release app's own library, "
      '${libraries[own].path}. Unset it. ${libraries[own].advice}',
    );
  }
  if (identities.contains(FolderIdentity.unknown)) {
    throw DataIsolationException(
      'SUBMERSION_DB_PATH names $named, which did not answer in time. Check '
      'that it can be reached, or unset it.',
    );
  }
}

/// The release app's libraries as far as this run can tell, for
/// [setReleaseLibraries]: the one its preferences name, the one its macOS
/// bookmark leads to when that folder has moved, and, in a sandboxed macOS
/// build, the one of the app from GitHub Releases, whose preferences are
/// outside the container but which the folder picker still reaches.
List<ReleaseLibrary> releaseLibrariesOf(
  ReleaseLocations release,
  Map<String, String> environment,
) => [
  if (release.database case final database?) ReleaseLibrary(database),
  if (release.movedDatabase case final moved?
      when release.database == null || !p.equals(moved, release.database!))
    ReleaseLibrary(moved),
  if (environment[kSandboxContainerVariable] case final container?)
    ReleaseLibrary(
      p.join(
        expandHome('~', environment),
        'Documents',
        kAppDocumentsFolder,
        DatabaseLocationService.databaseFilename,
      ),
      // The switches find only a library in the container.
      advice:
          '${copyIntoContainerSteps(container)} Set $kDataDirVariable to a '
          'new folder as well: one that has a library keeps it.',
    ),
];

/// Throws [DataIsolationException] when this folder's own preferences
/// ([isolatedPrefs], as the store holds them) already open the release app's
/// library, as when that app moved into a folder this one was using, or a
/// folder that does not answer and so may be that one.
///
/// [locateBookmark] says where a macOS bookmark leads: startup follows this
/// folder's own when the chosen folder was moved or renamed.
Future<void> refuseChosenReleaseLibrary({
  required DataIsolation isolation,
  required Map<String, Object> isolatedPrefs,
  Future<String?> Function(List<int> bookmark)? locateBookmark,
  Duration timeout = folderProbeTimeout,
}) async {
  final chosen = releaseDatabasePath(
    releasePrefs: isolatedPrefs,
    releaseDocumentsPath: isolation.documentsPath,
  );
  // The folder's own library, which [refuseReleaseData] has compared.
  if (p.equals(chosen, isolatedDatabasePath(isolation))) return;

  // Not the library's own advice: this start stops before any copy is made,
  // and the next one would still open the chosen folder.
  DataIsolationException refusal(String library, String reason) =>
      DataIsolationException(
        'The data folder ${isolation.root} is set to open $library, which '
        '$reason. Set $kDataDirVariable to another folder, or '
        'delete "$storageModeKey" from ${isolation.sharedPreferencesPath} to '
        "go back to this folder's own library.",
      );
  const silent = 'did not answer in time';

  String? moved;
  final bookmark = releaseFolderBookmark(isolatedPrefs);
  if (bookmark != null) {
    try {
      moved = await locateBookmark?.call(bookmark).timeout(timeout);
    } on TimeoutException {
      throw refusal(chosen, silent);
    }
  }
  for (final library in [
    chosen,
    if (moved != null) p.join(moved, p.basename(chosen)),
  ]) {
    final match = await findReleaseLibrary(library, timeout: timeout);
    if (match.library != null) {
      throw refusal(library, "is the release app's own library");
    }
    if (!match.answered) throw refusal(library, silent);
  }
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
