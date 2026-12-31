import 'dart:typed_data';

import 'package:submersion/core/services/cloud_storage/git/api/git_host_api.dart';
import 'package:submersion/core/services/cloud_storage/git/git_branch_client.dart';
import 'package:submersion/core/services/cloud_storage/git/git_branch_files.dart';
import 'package:submersion/core/services/cloud_storage/git/git_errors.dart';
import 'package:submersion/core/services/cloud_storage/git/git_index_reconcile.dart';
import 'package:submersion/core/services/cloud_storage/git/git_object_id.dart';

import 'git_bare_repo.dart';

/// A [GitHostApi] straight onto a bare repository, so what a session writes
/// through it can be read by stock Git and by the Git protocol client.
class FakeGitHostApi implements GitHostApi {
  FakeGitHostApi(
    this.repo, {
    this.canResetHistory = true,
    this.canAddUnrelatedBranch = true,
    this.exposesCommitter = false,
  });

  final GitBareRepo repo;
  @override
  final bool canResetHistory;
  @override
  final bool canAddUnrelatedBranch;
  @override
  final bool exposesCommitter;

  /// Whether the repository is public; null makes the check fail.
  bool? public = false;

  /// Names of the calls made, in order.
  final List<String> calls = [];

  /// Runs before a commit is looked at, as a peer that gets there first.
  Future<void> Function()? beforeCommit;

  /// Runs before the history is replaced.
  Future<void> Function()? beforeReplace;

  /// Whether the host refuses to replace the history, as for a protected
  /// branch.
  bool refusesReplace = false;

  /// Thrown by the next commit, after it landed when [landFirst].
  GitException? failNextCommit;
  bool landFirst = false;

  /// Replaces what the next file read returns.
  Uint8List? damagedRead;

  bool closed = false;

  @override
  String get host => 'git.example.org';

  static GitException _refused(GitErrorCode code) =>
      GitException('refused', code: code);

  @override
  Future<GitHostRepo> repository() async {
    calls.add('repository');
    return (
      isEmpty: await repo.isEmpty(),
      canPush: true,
      isArchived: false,
      defaultBranch: null,
    );
  }

  @override
  Future<GitObjectId?> branchTip(String branch) async {
    calls.add('branchTip');
    final tip = await repo.tip(branch);
    return tip == null ? null : GitObjectId.fromHex(tip);
  }

  @override
  Future<GitObjectId> finishDeletes(
    String branch,
    GitObjectId tip, {
    required Future<GitCommitIdentity> Function() author,
  }) async => tip;

  @override
  Future<GitHostTree> tree(GitObjectId commit) async {
    calls.add('tree');
    return (
      files: await repo.files(commit.hex),
      committedAt: await repo.committedAt(commit.hex),
    );
  }

  @override
  Future<Uint8List> readFile(GitObjectId commit, GitListedFile file) async {
    calls.add('readFile');
    final damaged = damagedRead;
    damagedRead = null;
    return damaged ?? await repo.blob(file.id.hex);
  }

  Future<GitObjectId> _write(GitHostCommit commit, {String? parent}) async {
    final tree = await repo.writeTree(commit.parent?.hex, {
      for (final MapEntry(:key, :value) in commit.puts.entries)
        key: await repo.writeBlob(value),
    }, commit.deletes);
    final id = await repo.writeCommit(
      tree,
      parent: parent,
      message: commit.message,
      name: commit.author.name,
      email: kGitCommitEmail,
      when: commit.when,
    );
    await repo.setTip(commit.branch, id);
    return GitObjectId.fromHex(id);
  }

  @override
  Future<GitObjectId> commit(GitHostCommit commit) async {
    calls.add('commit');
    await beforeCommit?.call();
    final failure = failNextCommit;
    failNextCommit = null;
    if (failure != null && !landFirst) throw failure;
    if (await repo.tip(commit.branch) != commit.parent!.hex) {
      throw _refused(GitErrorCode.staleTip);
    }
    final id = await _write(commit, parent: commit.parent!.hex);
    if (failure != null) throw failure;
    return id;
  }

  @override
  Future<GitObjectId> createBranch(
    GitHostCommit first, {
    required bool emptyRepository,
  }) async {
    calls.add('createBranch');
    if (await repo.tip(first.branch) != null) {
      throw _refused(GitErrorCode.staleTip);
    }
    return _write(first);
  }

  @override
  Future<GitObjectId> replaceHistory(GitHostCommit commit) async {
    calls.add('replaceHistory');
    await beforeReplace?.call();
    if (refusesReplace || await repo.tip(commit.branch) != commit.parent!.hex) {
      throw _refused(GitErrorCode.staleTip);
    }
    return _write(commit);
  }

  @override
  Future<void> checkWriteAccess() async => calls.add('checkWriteAccess');

  @override
  Future<bool> checkPubliclyReadable() async {
    calls.add('checkPubliclyReadable');
    return public ?? (throw _refused(GitErrorCode.server));
  }

  @override
  void close() => closed = true;
}
