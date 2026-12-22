import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:submersion/core/platform/data_isolation/data_isolation_config.dart';
import 'package:submersion/core/platform/data_isolation/data_isolation_seed_io.dart';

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

/// Whether [a] and [b] are one file or folder, however they are spelled:
/// through links, or in another case where the file system ignores it.
bool isSameFile(String a, String b) {
  if (p.equals(a, b)) return true;
  try {
    return FileSystemEntity.identicalSync(
      File(a).resolveSymbolicLinksSync(),
      File(b).resolveSymbolicLinksSync(),
    );
  } on FileSystemException {
    // One of them is not there, so they are not the same thing.
    return false;
  }
}
