import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:submersion/core/platform/data_isolation/data_isolation_config.dart';

List<String> _releaseLibraries = const [];

/// The release app's libraries, which an isolated run never opens, or empty
/// when this run is not isolated.
List<String> get releaseLibraries => _releaseLibraries;

/// Set once at startup by `installDataIsolation`; a test that calls it
/// restores the old value.
void setReleaseLibraries(List<String> paths) =>
    _releaseLibraries = List.unmodifiable(paths);

/// Why this run may not open or replace the library at [path], or null when
/// it may.
///
/// Every way a diver chooses a library folder asks this first: the redirected
/// folders do not help once the release app's own is picked by hand. Opening
/// it would upgrade it to this branch's schema and leave a new token in it,
/// which the release app reads as a restored backup.
String? releaseLibraryRefusal(String path) {
  for (final library in _releaseLibraries) {
    // The folders too: the release app may not have made its library yet.
    if (isSameFile(path, library) ||
        (p.equals(p.basename(path), p.basename(library)) &&
            isSameFile(p.dirname(path), p.dirname(library)))) {
      return "$library is the release app's own library, which a dev build "
          'does not open. Start it with $kSeedFromLiveVariable=1 to work on a '
          'copy, or $kLiveDataVariable=1 to use the release data itself.';
    }
  }
  return null;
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
