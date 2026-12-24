import 'dart:typed_data';

import 'package:submersion/core/services/cloud_storage/git/git_branch_files.dart';
import 'package:submersion/core/services/cloud_storage/git/git_errors.dart';
import 'package:submersion/core/services/cloud_storage/git/git_object_id.dart';
import 'package:submersion/core/services/cloud_storage/git/git_object_store.dart';
import 'package:submersion/core/services/cloud_storage/git/git_objects.dart';
import 'package:submersion/core/services/cloud_storage/git/git_tree_editor.dart';
import 'package:submersion/core/services/logger_service.dart';

/// Tree entry mode of an executable file (octal 100755).
const int _kGitModeExecutable = 0x81ED;

/// Whether a tree entry of [mode] is a regular file, executable or not.
bool isGitRegularFile(int mode) =>
    mode == kGitModeFile || mode == _kGitModeExecutable;

/// A file as a tree or a host's listing names it. [size] is null where the
/// source does not say.
typedef GitListedFile = ({String path, GitObjectId id, int mode, int? size});

/// [index] made to describe exactly the files in the tree at [root]; see
/// [reconcileGitIndexEntries]. Sizes stay unknown, since the branch is
/// fetched without blobs. Throws [GitObjectMissing] when the store lacks a
/// tree.
Future<GitIndex> reconcileGitIndex(
  GitObjectStore store,
  GitObjectId root,
  GitIndex index, {
  required int tipMs,
}) async {
  final files = <GitListedFile>[];
  Future<void> walk(GitObjectId treeId, String prefix) async {
    final stored = await store.get(treeId);
    if (stored == null) throw GitObjectMissing(treeId);
    for (final e in decodeTree(stored.body)) {
      final path = '$prefix${e.name}';
      if (e.isTree) {
        if (path != kGitOwnFolder) await walk(e.id, '$path/');
        continue;
      }
      files.add((path: path, id: e.id, mode: e.mode, size: null));
    }
  }

  await walk(root, '');
  return reconcileGitIndexEntries(files, index, tipMs: tipMs);
}

/// [index] made to describe exactly [files], so a file another tool added,
/// edited or removed on the branch is listed as it is. An entry whose blob
/// matches is kept as written. Any other file gets [tipMs] as its time.
/// Entries for paths not in [files] are dropped.
///
/// Only regular files count; Submersion's own folder and root README are
/// never files.
GitIndex reconcileGitIndexEntries(
  Iterable<GitListedFile> files,
  GitIndex index, {
  required int tipMs,
}) {
  final entries = <String, GitIndexEntry>{};
  for (final (:path, :id, :mode, :size) in files) {
    if (!isGitRegularFile(mode)) continue;
    if (path == kGitReadmePath || path.startsWith('$kGitOwnFolder/')) continue;
    final known = index.entries[path];
    entries[path] = known != null && known.blobId == id
        ? known
        : GitIndexEntry(blobId: id, size: size, modifiedMs: tipMs);
  }
  return GitIndex(Map.unmodifiable(entries));
}

/// The index stored as [bytes] on [branch], ready to be reconciled.
///
/// A missing (null) or damaged index reads as empty, since reconciling
/// rebuilds it and no file disappears. A newer version's is refused: the next
/// commit would write it back in this version's format, losing what the newer
/// one adds.
GitIndex readGitIndex(Uint8List? bytes, {required String branch}) {
  if (bytes == null) return GitIndex.empty;
  try {
    return GitIndex.decode(bytes);
  } on GitIndexTooNew catch (e) {
    throw GitException(
      'The file index on the branch $branch is from a newer version.',
      code: GitErrorCode.indexUnreadable,
      cause: e,
    );
  } on FormatException catch (e) {
    const LoggerService(
      'GitIndex',
    ).warning('Rebuilding the damaged file index on $branch from its tree: $e');
    return GitIndex.empty;
  }
}
