import 'package:path/path.dart' as p;

import 'package:submersion/core/platform/data_isolation/data_isolation_config.dart';
import 'package:submersion/core/platform/data_isolation/path_lookup.dart';
import 'package:submersion/core/services/same_folder_probe.dart';

/// One of the release app's libraries: the database file at [path], and how
/// a dev build can work on it, as a sentence for the refusal.
class ReleaseLibrary {
  const ReleaseLibrary(this.path, {this.advice = _switches});

  final String path;
  final String advice;

  // A new folder, because the one of the run that shows this has a library by
  // then, and a copy is only made where there is none.
  static const _switches =
      'To work on a copy, start this build with $kSeedFromLiveVariable=1 and '
      '$kDataDirVariable set to a new folder. $kLiveDataVariable=1 uses the '
      'release data itself.';
}

List<ReleaseLibrary> _releaseLibraries = const [];
Future<List<ReleaseLibrary>> Function()? _lookUpAgain;

/// The release app's libraries, which an isolated run never opens, or empty
/// when this run is not isolated.
List<ReleaseLibrary> get releaseLibraries => _releaseLibraries;

/// Set at startup by `installDataIsolation`; a test that calls it restores
/// the old value.
///
/// [lookUpAgain] finds them anew for every check, because the release app can
/// move its library while this run is open.
void setReleaseLibraries(
  List<ReleaseLibrary> libraries, {
  Future<List<ReleaseLibrary>> Function()? lookUpAgain,
}) {
  _releaseLibraries = List.unmodifiable(libraries);
  _lookUpAgain = lookUpAgain;
}

/// The release app's libraries now, or the last known ones when they cannot
/// be looked up.
Future<List<ReleaseLibrary>> _currentReleaseLibraries() async {
  final lookUp = _lookUpAgain;
  if (lookUp == null) return _releaseLibraries;
  try {
    return _releaseLibraries = List.unmodifiable(await lookUp());
  } catch (_) {
    return _releaseLibraries;
  }
}

/// What [findReleaseLibrary] found: the release app's library a path names,
/// or none. Not [answered] means that nobody can say: the path's file system
/// did not answer in time.
typedef ReleaseLibraryMatch = ({ReleaseLibrary? library, bool answered});

/// The release app's library that [path] names, under any spelling. Its
/// folder is enough, as the release app may not have made its library yet.
Future<ReleaseLibraryMatch> findReleaseLibrary(
  String path, {
  Duration timeout = folderProbeTimeout,
}) async {
  final libraries = await _currentReleaseLibraries();
  // A run that is not isolated has none, and looks at nothing.
  if (libraries.isEmpty) return (library: null, answered: true);

  final lookup = PathLookup(timeout: timeout);
  final folder = p.dirname(path);
  final found = await Future.wait([
    for (final library in libraries) ...[
      lookup.compare(path, library.path),
      if (p.equals(p.basename(path), p.basename(library.path)))
        lookup.compare(folder, p.dirname(library.path))
      else
        Future.value(FolderIdentity.different),
    ],
  ]);
  final match = found.indexOf(FolderIdentity.same);
  return (
    library: match < 0 ? null : libraries[match ~/ 2],
    answered: match >= 0 || !found.contains(FolderIdentity.unknown),
  );
}

/// Why this run may not open or replace the library at [path], or null when
/// it may.
///
/// Every way a diver chooses a library folder asks this first: the redirected
/// folders do not help once the release app's own is picked by hand. Opening
/// it would upgrade it to this branch's schema and leave a new token in it,
/// which the release app reads as a restored backup.
Future<String?> releaseLibraryRefusal(
  String path, {
  Duration timeout = folderProbeTimeout,
}) async => switch (await findReleaseLibrary(path, timeout: timeout)) {
  (library: final library?, answered: _) =>
    "${library.path} is the release app's own library, which a dev build does "
        'not open. ${library.advice}',
  (library: null, answered: false) =>
    '$path did not answer in time, so a dev build cannot tell whether it is '
        "the release app's library. Check that its folder can be reached and "
        'try again.',
  _ => null,
};

/// Throws [DataIsolationException] with the [releaseLibraryRefusal] of
/// [path], if there is one.
Future<void> refuseReleaseLibrary(String path) async {
  if (await releaseLibraryRefusal(path) case final refusal?) {
    throw DataIsolationException(refusal);
  }
}
