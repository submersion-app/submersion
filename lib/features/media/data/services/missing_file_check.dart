import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:submersion/core/platform/host_platform.dart';
import 'package:submersion/features/media/data/services/expiring_memo.dart';
import 'package:submersion/features/media/data/services/local_failure.dart';
import 'package:submersion/features/media/domain/value_objects/media_source_data.dart';

/// How long a folder's answer is reused, as a volume's is.
const Duration kFolderCheckTtl = Duration(seconds: 5);

/// Whether "no such file" means the file is gone (issue #5589).
///
/// On the system volume it does. A share reached over a poor connection says
/// it of files that are there, and an unmounted one says it of every file
/// under the empty folder it was mounted on. There the folder has to answer,
/// the volume has to be mounted, and a second try has to agree.
class MissingFileCheck {
  MissingFileCheck({
    required Future<bool> Function(String path) volumeOnline,
    Future<void> Function(String dir)? lookUpFolder,
    Future<bool> Function(String dir)? hasEntries,
    Duration ttl = kFolderCheckTtl,
    DateTime Function()? clock,
    bool? isWindows,
  }) : _volumeOnline = volumeOnline,
       _lookUpFolder = lookUpFolder ?? _realPath,
       _hasEntries = hasEntries ?? _listsSomething,
       _isWindows = isWindows ?? HostPlatform.isWindows,
       _folders = ExpiringMemo(ttl: ttl, clock: clock),
       _roots = ExpiringMemo(ttl: ttl, clock: clock);

  final Future<bool> Function(String path) _volumeOnline;

  /// Completes when the folder is there, and throws the system's own error
  /// when not. `Directory.exists` will not do: it answers false for any
  /// error, a dropped connection included.
  final Future<void> Function(String dir) _lookUpFolder;
  final Future<bool> Function(String dir) _hasEntries;
  final bool _isWindows;
  final ExpiringMemo<String, _Folder> _folders;
  final ExpiringMemo<String, bool> _roots;

  static Future<void> _realPath(String dir) =>
      Directory(dir).resolveSymbolicLinks();

  static Future<bool> _listsSomething(String dir) async {
    try {
      return !await Directory(dir).list().isEmpty;
    } on FileSystemException {
      return false;
    }
  }

  /// What a file that opened with "no such file" at [path] should read as:
  /// `notFound` when it is gone, `volumeOffline` when its volume is away, and
  /// `networkError` when that could not be settled.
  ///
  /// [root] is the volume's mount folder, null for the system volume.
  /// [rootMounted] is what the system says of it, where it says anything.
  /// [again] opens the file once more, answering null when it opened.
  Future<UnavailableKind> confirm(
    String path, {
    required String? root,
    bool? rootMounted,
    required Future<LocalFailure?> Function() again,
  }) async {
    if (root == null) return UnavailableKind.notFound;
    if (rootMounted == false) return UnavailableKind.volumeOffline;
    if (!await _folderAnswers(path, root, rootMounted)) {
      return UnavailableKind.networkError;
    }
    try {
      if (!await _volumeOnline(path)) return UnavailableKind.volumeOffline;
    } on FileSystemException {
      return UnavailableKind.networkError;
    }
    return await again() == LocalFailure.noSuchFile
        ? UnavailableKind.notFound
        : UnavailableKind.networkError;
  }

  Future<bool> _folderAnswers(
    String path,
    String root,
    bool? rootMounted,
  ) async {
    final paths = _isWindows ? p.windows : p.posix;
    final folder = paths.dirname(path);
    final nearest = await _folders.get(
      folder,
      () => _nearest(folder, root, paths),
    );
    return switch (nearest) {
      _Folder.found => true,
      _Folder.none => false,
      // Only the mount folder is left, which an unmounted share leaves
      // behind too.
      _Folder.rootOnly =>
        rootMounted == true || await _roots.get(root, () => _hasEntries(root)),
    };
  }

  /// The nearest folder above the file that answers, going up only past ones
  /// the system says are not there.
  Future<_Folder> _nearest(String folder, String root, p.Context paths) async {
    var dir = folder;
    while (true) {
      final atRoot = paths.equals(dir, root);
      try {
        await _lookUpFolder(dir);
        return atRoot ? _Folder.rootOnly : _Folder.found;
      } on FileSystemException catch (e) {
        final gone =
            localFailureOf(e, isWindows: _isWindows) == LocalFailure.noSuchFile;
        final above = paths.dirname(dir);
        if (atRoot || !gone || above == dir) return _Folder.none;
        dir = above;
      }
    }
  }
}

enum _Folder { found, rootOnly, none }
