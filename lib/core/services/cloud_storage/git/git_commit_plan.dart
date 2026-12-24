import 'package:submersion/core/services/cloud_storage/git/git_branch_files.dart';
import 'package:submersion/core/services/cloud_storage/git/git_object_id.dart';

/// What a file about to be written will be on the branch.
typedef GitPutInfo = ({GitObjectId id, int size});

/// One commit worked out against the branch as it is: which of the asked
/// changes still apply, and the bookkeeping files that go with them.
final class GitCommitPlan {
  const GitCommitPlan({
    required this.puts,
    required this.deletes,
    required this.index,
    required this.meta,
  });

  /// Paths to write; those already holding the same blob are left out.
  final Set<String> puts;

  /// Paths to remove.
  final Set<String> deletes;
  final GitIndex index;
  final GitBranchMeta meta;
}

/// Plans one commit on a branch holding [index] and [meta], or returns null
/// when the branch already holds the change.
///
/// [bookkeepingBytes] is the size of the index and marker files the commit
/// replaces, which count as deleted like any other replaced file.
GitCommitPlan? planGitCommit({
  required GitIndex index,
  required GitBranchMeta meta,
  required int bookkeepingBytes,
  required Map<String, GitPutInfo> puts,
  required Map<String, GitObjectId?> deletes,
  required int nowMs,
}) {
  // A path the change also puts is replaced, not deleted.
  final removed = <String>{
    for (final MapEntry(:key, :value) in deletes.entries)
      if (!puts.containsKey(key) &&
          index.entries.containsKey(key) &&
          (value == null || index.entries[key]!.blobId == value))
        key,
  };
  final written = <String>{
    for (final MapEntry(:key, :value) in puts.entries)
      if (index.entries[key]?.blobId != value.id) key,
  };
  if (removed.isEmpty && written.isEmpty) return null;

  final entries = Map<String, GitIndexEntry>.of(index.entries);
  var freed = bookkeepingBytes;
  for (final path in removed) {
    freed += entries.remove(path)?.size ?? 0;
  }
  for (final path in written) {
    freed += entries[path]?.size ?? 0;
    entries[path] = GitIndexEntry(
      blobId: puts[path]!.id,
      size: puts[path]!.size,
      modifiedMs: nowMs,
    );
  }
  return GitCommitPlan(
    puts: written,
    deletes: removed,
    index: GitIndex(Map.unmodifiable(entries)),
    meta: meta.copyWith(
      deletedBytesSinceReset: meta.deletedBytesSinceReset + freed,
    ),
  );
}

/// Whether [index] already shows [puts] written and [deletes] gone: a commit
/// whose reply was lost landed after all.
bool gitChangeLanded(
  GitIndex index,
  Map<String, GitPutInfo> puts,
  Set<String> deletes,
) {
  for (final MapEntry(:key, :value) in puts.entries) {
    if (index.entries[key]?.blobId != value.id) return false;
  }
  return !deletes.any(index.entries.containsKey);
}
