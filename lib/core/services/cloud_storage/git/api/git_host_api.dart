import 'dart:typed_data';

import 'package:submersion/core/services/cloud_storage/git/git_branch_client.dart';
import 'package:submersion/core/services/cloud_storage/git/git_index_reconcile.dart';
import 'package:submersion/core/services/cloud_storage/git/git_object_id.dart';

/// What a host says about the repository, as the token's owner sees it.
typedef GitHostRepo = ({
  bool isEmpty,
  bool canPush,

  /// Kept for reading only, whoever asks.
  bool isArchived,
  String? defaultBranch,
});

/// Every file of one commit, and when the commit was made.
typedef GitHostTree = ({List<GitListedFile> files, DateTime committedAt});

/// One commit to ask a host for.
final class GitHostCommit {
  const GitHostCommit({
    required this.branch,
    required this.parent,
    required this.message,
    required this.author,
    required this.when,
    required this.puts,
    this.deletes = const {},
    this.known = const {},
  });

  final String branch;

  /// The tip the commit was worked out on; null for a branch's first commit.
  final GitObjectId? parent;
  final String message;
  final GitCommitIdentity author;
  final DateTime when;
  final Map<String, Uint8List> puts;
  final Set<String> deletes;

  /// The blob each path in [puts] and [deletes] held at [parent]. A put
  /// whose path is missing here is a new file.
  final Map<String, GitObjectId> known;
}

/// One Git host's REST API, reduced to what a branch of files needs.
///
/// Failures are a `GitException`; a branch that moved since
/// [GitHostCommit.parent] is `staleTip`.
abstract interface class GitHostApi {
  /// The host's name, for messages.
  String get host;

  /// Whether [replaceHistory] works.
  bool get canResetHistory;

  /// Whether a branch sharing no history can be added to a repository that
  /// already has content.
  bool get canAddUnrelatedBranch;

  /// Whether commits carry the token owner's own email address.
  bool get exposesCommitter;

  Future<GitHostRepo> repository();

  /// Where [branch] points now, never from a cache; null when it does not
  /// exist.
  Future<GitObjectId?> branchTip(String branch);

  /// Finishes the deletes a visit left halfway on [branch], now at [tip], and
  /// returns where the branch is after that. [author] is asked only when
  /// there are any.
  Future<GitObjectId> finishDeletes(
    String branch,
    GitObjectId tip, {
    required Future<GitCommitIdentity> Function() author,
  });

  /// Every file at [commit]. Throws rather than return a partial listing.
  Future<GitHostTree> tree(GitObjectId commit);

  Future<Uint8List> readFile(GitObjectId commit, GitListedFile file);

  /// Adds a commit to the branch and returns the new tip.
  Future<GitObjectId> commit(GitHostCommit commit);

  /// Creates the branch with [first], or throws `staleTip` when another
  /// device created it meanwhile.
  Future<GitObjectId> createBranch(
    GitHostCommit first, {
    required bool emptyRepository,
  });

  /// Replaces the branch with one parentless commit holding the files at
  /// [GitHostCommit.parent] with the puts applied.
  Future<GitObjectId> replaceHistory(GitHostCommit commit);

  /// Throws unless the token may write to the repository.
  Future<void> checkWriteAccess();

  /// Whether anyone can read the repository; throws when unclear.
  Future<bool> checkPubliclyReadable();

  void close();
}
