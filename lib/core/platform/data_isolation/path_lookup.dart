import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:submersion/core/services/same_folder_probe.dart';

/// What a path really names, or that the file system did not say in time.
typedef _Place = ({bool answered, String? real});

/// Compares paths by what they name, for one check.
///
/// Every look-up is bounded by [timeout], because a network share that has
/// stopped answering would otherwise hold the app, before its first frame
/// even (issue #4834). Each path is looked up once and all of them at the same
/// time, so one silent share costs a check [timeout] in all.
class PathLookup {
  PathLookup({this.timeout = folderProbeTimeout});

  final Duration timeout;
  final Map<String, Future<_Place>> _places = {};

  /// Whether [path] and [other] are one file or folder, however they are
  /// spelled: through links, or in another case where the file system ignores
  /// it.
  ///
  /// [FolderIdentity.unknown] when [path] does not answer. When only [other]
  /// does not, it is another one: the share it is on is not where [path] is.
  Future<FolderIdentity> compare(String path, String other) async {
    if (p.equals(path, other)) return FolderIdentity.same;
    final (place, otherPlace) = await (_find(path), _find(other)).wait;
    if (!place.answered) return FolderIdentity.unknown;
    final real = place.real;
    final otherReal = otherPlace.real;
    // One of them is not there, so they are not the same thing.
    if (real == null || otherReal == null) return FolderIdentity.different;
    try {
      return await FileSystemEntity.identical(real, otherReal).timeout(timeout)
          ? FolderIdentity.same
          : FolderIdentity.different;
    } on TimeoutException {
      return FolderIdentity.unknown;
    } on FileSystemException {
      return FolderIdentity.different;
    }
  }

  Future<_Place> _find(String path) => _places[path] ??= _look(path);

  Future<_Place> _look(String path) async {
    try {
      final real = await File(path).resolveSymbolicLinks().timeout(timeout);
      return (answered: true, real: real);
    } on TimeoutException {
      return (answered: false, real: null);
    } on FileSystemException {
      return (answered: true, real: null);
    }
  }
}
