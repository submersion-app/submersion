import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:submersion/core/services/cloud_storage/git/api/git_host_api.dart';
import 'package:submersion/core/services/cloud_storage/git/git_branch_client.dart';
import 'package:submersion/core/services/cloud_storage/git/git_branch_files.dart';
import 'package:submersion/core/services/cloud_storage/git/git_commit_plan.dart';
import 'package:submersion/core/services/cloud_storage/git/git_errors.dart';
import 'package:submersion/core/services/cloud_storage/git/git_index_reconcile.dart';
import 'package:submersion/core/services/cloud_storage/git/git_object_id.dart';
import 'package:submersion/core/services/cloud_storage/git/git_objects.dart';
import 'package:submersion/core/services/cloud_storage/store_write_seal.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';

/// The branch as a [GitApiSession] last saw it.
final class GitApiSnapshot implements GitBranchView {
  const GitApiSnapshot({
    required this.tip,
    required this.index,
    required this.meta,
    required this.files,
  });

  @override
  final GitObjectId tip;
  @override
  final GitIndex index;
  @override
  final GitBranchMeta meta;

  /// Every file on the branch by path, Submersion's own included.
  final Map<String, GitListedFile> files;

  /// A branch that does not exist, as a view-only browser sees it.
  static final GitApiSnapshot _absent = GitApiSnapshot(
    tip: GitObjectId.zero,
    index: GitIndex.empty,
    meta: const GitBranchMeta(),
    files: const {},
  );

  int get _bookkeepingBytes =>
      (files[kGitIndexPath]?.size ?? 0) + (files[kGitMetaPath]?.size ?? 0);
}

/// A commit worked out on one snapshot. [files] holds the bytes of every path
/// in [plan]'s puts.
typedef _Draft = ({GitCommitPlan plan, Map<String, Uint8List> files});

/// Submersion's branch through a host's REST API, for the browser, where Git
/// hosts refuse their own protocol (issue #4163).
///
/// Works in files and commits only: the host builds the Git objects.
class GitApiSession implements GitBranchClient {
  GitApiSession({
    required Future<GitHostApi> Function() connect,
    required this.branch,
    required this.identity,
    DateTime Function()? clock,
    Duration Function(int attempt)? retryDelay,
    this.maxAttempts = 4,
    this.resetThresholdBytes = kGitHistoryResetThresholdBytes,
  }) : _connect = connect,
       _clock = clock ?? DateTime.now,
       _retryDelay = retryDelay ?? _jitter;

  final Future<GitHostApi> Function() _connect;
  @override
  final String branch;
  final Future<GitCommitIdentity> Function() identity;
  final DateTime Function() _clock;
  final Duration Function(int attempt) _retryDelay;
  final int maxAttempts;
  final int resetThresholdBytes;

  static final Random _random = Random();
  static Duration _jitter(int attempt) =>
      Duration(milliseconds: 200 * attempt + _random.nextInt(300));

  GitHostApi? _api;
  Future<GitHostApi>? _connecting;
  bool _closed = false;
  GitApiSnapshot? _current;

  /// Reads and commits are numbered as in `GitBranchSession`, so a slow read
  /// cannot undo a commit that landed while it ran.
  int _looks = 0;
  int _appliedLook = 0;

  int _look() => ++_looks;

  GitApiSnapshot _apply(GitApiSnapshot snap, int look) {
    final current = _current;
    if (current != null && look < _appliedLook) return current;
    _appliedLook = look;
    return _current = snap;
  }

  /// The host, found once. A failed look-up is tried again next time.
  Future<GitHostApi> _host() async {
    final known = _api;
    if (known != null) return known;
    final connecting = _connecting ??= _connect();
    try {
      final api = await connecting;
      if (_closed) api.close();
      return _api = api;
    } finally {
      if (identical(_connecting, connecting)) _connecting = null;
    }
  }

  @override
  GitBranchView? get current => _current;

  /// Known only once connected, which every way of asking for a reset does
  /// first.
  @override
  bool get canResetHistory => _api?.canResetHistory ?? false;

  @override
  void close() {
    _closed = true;
    _api?.close();
  }

  // ---- Access checks --------------------------------------------------------

  @override
  Future<void> checkPushAccess() async => (await _host()).checkWriteAccess();

  @override
  Future<bool> checkPubliclyReadable() async =>
      (await _host()).checkPubliclyReadable();

  @override
  Future<bool?> isPubliclyReadable() async {
    try {
      return await checkPubliclyReadable();
    } on GitException {
      return null;
    }
  }

  /// Refuses a public repository on a host that would publish the diver's
  /// own email address with every commit. An unclear answer is thrown too.
  Future<void> _refuseExposedCommitter(GitHostApi api) async {
    if (!api.exposesCommitter || !await api.checkPubliclyReadable()) return;
    throw GitException(
      'The repository is public, and ${api.host} would show your email '
      'address in it. Make the repository private.',
      code: GitErrorCode.committerExposed,
      host: api.host,
    );
  }

  /// Refuses to add a branch where the host can only copy an existing one.
  void _refuseOtherContent(GitHostApi api, GitHostRepo repo) {
    if (repo.isEmpty || api.canAddUnrelatedBranch) return;
    throw GitException(
      'Create an empty repository for Submersion, or connect this one from '
      'the installed app first.',
      code: GitErrorCode.needsEmptyRepository,
      host: api.host,
    );
  }

  // ---- Reading --------------------------------------------------------------

  /// Where the branch is, once deletes an earlier visit left halfway are
  /// finished. A view-only browser leaves them.
  Future<GitObjectId?> _findTip(GitHostApi api) async {
    final tip = await api.branchTip(branch);
    if (tip == null || tip == _current?.tip || ViewOnlyMode.instance.isActive) {
      return tip;
    }
    return api.finishDeletes(
      branch,
      tip,
      author: () async {
        await _refuseExposedCommitter(api);
        return identity();
      },
    );
  }

  @override
  Future<GitApiSnapshot> open() async {
    final api = await _host();
    final look = _look();
    final tip = await _findTip(api);
    if (tip != null) return _apply(await _load(api, tip), look);
    // A view-only browser makes no branch (issue #4165). It reads as a store
    // without a logbook, and is not remembered, so one made later is found.
    if (ViewOnlyMode.instance.isActive) return GitApiSnapshot._absent;
    try {
      return _apply(await _create(api), _look());
    } on GitException catch (e) {
      // Another device created it first; adopt theirs.
      if (e.code != GitErrorCode.staleTip) rethrow;
      final lookAgain = _look();
      final theirs = await _findTip(api);
      if (theirs == null) rethrow;
      return _apply(await _load(api, theirs), lookAgain);
    }
  }

  @override
  Future<GitApiSnapshot> refresh() async {
    final known = _current;
    if (known == null) return open();
    final api = await _host();
    final look = _look();
    final tip = await _findTip(api);
    if (tip == null) {
      if (look < _appliedLook) return _current ?? open();
      _current = null;
      return open();
    }
    if (tip == known.tip) return _current ?? known;
    return _apply(await _load(api, tip), look);
  }

  @override
  Future<({bool exists, bool willBecomeDefault})> inspect() async {
    final api = await _host();
    // What follows is about committing, which a view-only browser never does.
    final viewOnly = ViewOnlyMode.instance.isActive;
    if (!viewOnly) await _refuseExposedCommitter(api);
    final tip = await api.branchTip(branch);
    if (tip != null) {
      await _load(api, tip);
      return (exists: true, willBecomeDefault: false);
    }
    if (viewOnly) return (exists: false, willBecomeDefault: false);
    final repo = await api.repository();
    _refuseOtherContent(api, repo);
    return (exists: false, willBecomeDefault: repo.isEmpty);
  }

  Future<GitApiSnapshot> _load(GitHostApi api, GitObjectId tip) async {
    final (files: listed, :committedAt) = await api.tree(tip);
    final files = {
      for (final file in listed)
        if (isGitRegularFile(file.mode)) file.path: file,
    };

    /// One of our own files. Its size is noted: not every host lists sizes.
    Future<Uint8List?> own(String path) async {
      final file = files[path];
      if (file == null) return null;
      final bytes = await _read(api, tip, file);
      files[path] = _listed(path, file.id, bytes.length);
      return bytes;
    }

    final metaBytes = await own(kGitMetaPath);
    if (metaBytes == null) {
      throw GitException(
        'The branch $branch already holds other content.',
        code: GitErrorCode.branchHasOtherContent,
      );
    }
    return GitApiSnapshot(
      tip: tip,
      index: reconcileGitIndexEntries(
        files.values,
        readGitIndex(await own(kGitIndexPath), branch: branch),
        tipMs: committedAt.millisecondsSinceEpoch,
      ),
      meta: GitBranchMeta.decode(metaBytes),
      files: Map.unmodifiable(files),
    );
  }

  static GitListedFile _listed(String path, GitObjectId id, int size) =>
      (path: path, id: id, mode: kGitModeFile, size: size);

  /// The bytes of [file], checked against its id: a proxy's error page or a
  /// cut-off reply must not pass for a diver's data.
  Future<Uint8List> _read(
    GitHostApi api,
    GitObjectId tip,
    GitListedFile file,
  ) async {
    final bytes = await api.readFile(tip, file);
    if (await hashGitObjectOffIsolate(GitObjectType.blob, bytes) != file.id) {
      throw GitException(
        'The Git host sent a damaged copy of ${file.path}.',
        code: GitErrorCode.unexpected,
        host: api.host,
      );
    }
    return bytes;
  }

  @override
  Future<Uint8List> readFile(String path) async {
    final snap = _current ?? await open();
    final file = snap.files[path];
    if (file == null) {
      throw GitException(
        '$path is not on the branch.',
        code: GitErrorCode.notFound,
      );
    }
    final bytes = await _read(await _host(), snap.tip, file);
    _learnSize(path, file.id, bytes.length);
    return bytes;
  }

  /// Records the size of a file whose index entry lacked one, so the next
  /// commit writes it. Only while the snapshot still holds that blob there.
  void _learnSize(String path, GitObjectId id, int size) {
    final current = _current;
    final known = current?.index.entries[path];
    if (current == null || known == null) return;
    if (known.size != null || known.blobId != id) return;
    _current = GitApiSnapshot(
      tip: current.tip,
      index: GitIndex(
        Map.unmodifiable({
          ...current.index.entries,
          path: known.copyWith(size: size),
        }),
      ),
      meta: current.meta,
      files: current.files,
    );
  }

  @override
  Future<void> readFileTo(String path, File destination) async {
    final bytes = await readFile(path);
    final part = File('${destination.path}.part');
    try {
      await part.writeAsBytes(bytes, flush: true);
      await part.rename(destination.path);
    } catch (_) {
      if (await part.exists()) await part.delete();
      rethrow;
    }
  }

  // ---- Writing --------------------------------------------------------------

  /// The APIs take a file as base64.
  @override
  int bytesToSend(int size) => (size + 2) ~/ 3 * 4;

  Future<GitApiSnapshot> _create(GitHostApi api) async {
    await _refuseExposedCommitter(api);
    final repo = await api.repository();
    _refuseOtherContent(api, repo);
    const meta = GitBranchMeta();
    final puts = {
      kGitMetaPath: meta.encode(),
      kGitIndexPath: GitIndex.empty.encode(),
      kGitReadmePath: utf8.encode(kGitReadmeText),
    };
    final tip = await api.createBranch(
      GitHostCommit(
        branch: branch,
        parent: null,
        message: 'Create Submersion sync branch',
        author: await identity(),
        when: _clock().toUtc(),
        puts: puts,
      ),
      emptyRepository: repo.isEmpty,
    );
    return GitApiSnapshot(
      tip: tip,
      index: GitIndex.empty,
      meta: meta,
      files: _filesAfter(const {}, puts, const {}),
    );
  }

  static Map<String, GitListedFile> _filesAfter(
    Map<String, GitListedFile> before,
    Map<String, Uint8List> puts,
    Set<String> deletes,
  ) => Map.unmodifiable({
    for (final MapEntry(:key, :value) in before.entries)
      if (!deletes.contains(key)) key: value,
    for (final MapEntry(:key, :value) in puts.entries)
      key: _listed(key, hashGitObject(GitObjectType.blob, value), value.length),
  });

  @override
  Future<GitApiSnapshot> commit(
    GitChange change, {
    required String messagePrefix,
  }) async {
    final files = <String, Uint8List>{};
    final puts = <String, GitPutInfo>{};
    for (final MapEntry(:key, :value) in change.puts.entries) {
      final bytes = files[key] = await value.readAll();
      puts[key] = (
        id: await hashGitObjectOffIsolate(GitObjectType.blob, bytes),
        size: bytes.length,
      );
    }
    return _commit(
      messagePrefix: messagePrefix,
      draft: (snap) {
        final plan = planGitCommit(
          index: snap.index,
          meta: snap.meta,
          bookkeepingBytes: snap._bookkeepingBytes,
          puts: puts,
          deletes: change.deletes,
          nowMs: _clock().toUtc().millisecondsSinceEpoch,
        );
        return plan == null ? null : (plan: plan, files: files);
      },
      landed: (plan, now) => gitChangeLanded(now.index, {
        for (final path in plan.puts) path: puts[path]!,
      }, plan.deletes),
    );
  }

  /// Commits what [draft] makes of the current snapshot, as
  /// `GitBranchSession.commit` does: again on the new tip when a peer got
  /// there first, and counted as done when only the reply was lost.
  Future<GitApiSnapshot> _commit({
    required String messagePrefix,
    required _Draft? Function(GitApiSnapshot snap) draft,
    required bool Function(GitCommitPlan plan, GitApiSnapshot now) landed,
  }) async {
    ensureStoreWritable();
    final api = await _host();
    await _refuseExposedCommitter(api);
    for (var attempt = 1; ; attempt++) {
      final snap = _current ?? await open();
      final drafted = draft(snap);
      if (drafted == null) return snap;
      final (:plan, :files) = drafted;
      final puts = {
        for (final path in plan.puts) path: files[path]!,
        kGitIndexPath: plan.index.encode(),
        kGitMetaPath: plan.meta.encode(),
      };
      final who = await identity();
      final GitObjectId tip;
      try {
        tip = await api.commit(
          _hostCommit(
            snap,
            message: '$messagePrefix from ${who.messageLabel}',
            who: who,
            puts: puts,
            deletes: plan.deletes,
          ),
        );
      } on GitException catch (e) {
        if (e.code == GitErrorCode.staleTip) {
          if (attempt >= maxAttempts) rethrow;
          await Future<void>.delayed(_retryDelay(attempt));
          await refresh();
          continue;
        }
        if (e.code == GitErrorCode.tooLarge) {
          throw e.withSizeBytes(
            plan.puts.fold(0, (most, path) => max(most, files[path]!.length)),
          );
        }
        if (!_mayHaveLanded(e)) rethrow;
        final GitApiSnapshot now;
        try {
          now = await refresh();
        } on Object {
          throw e;
        }
        if (landed(plan, now)) return now;
        rethrow;
      }
      return _apply(
        GitApiSnapshot(
          tip: tip,
          index: plan.index,
          meta: plan.meta,
          files: _filesAfter(snap.files, puts, plan.deletes),
        ),
        _look(),
      );
    }
  }

  /// Whether a commit that failed with [e] may be on the branch all the same.
  /// A refusal is not: asking again would only repeat it.
  static bool _mayHaveLanded(GitException e) => switch (e.code) {
    GitErrorCode.unreachable ||
    GitErrorCode.server ||
    GitErrorCode.unexpected => true,
    _ => false,
  };

  GitHostCommit _hostCommit(
    GitApiSnapshot snap, {
    required String message,
    required GitCommitIdentity who,
    required Map<String, Uint8List> puts,
    Set<String> deletes = const {},
  }) => GitHostCommit(
    branch: branch,
    parent: snap.tip,
    message: message,
    author: who,
    when: _clock().toUtc(),
    puts: puts,
    deletes: deletes,
    known: {
      for (final path in puts.keys.followedBy(deletes))
        if (snap.files[path] case final file?) path: file.id,
    },
  );

  // ---- History --------------------------------------------------------------

  /// As `GitBranchSession.resetHistoryIfDue`. Where the host cannot replace
  /// history, a forced reset marks the branch as due instead, so the next
  /// installed app that syncs performs it, and this returns false.
  @override
  Future<bool> resetHistoryIfDue({bool force = false}) async {
    ensureStoreWritable();
    final api = await _host();
    for (var attempt = 1; ; attempt++) {
      var snap = _current ?? await open();
      if (!force && snap.meta.deletedBytesSinceReset < resetThresholdBytes) {
        return false;
      }
      if (force && snap.meta.deletedBytesSinceReset == 0) {
        snap = await refresh();
        if (snap.meta.deletedBytesSinceReset == 0) return false;
      }
      if (!api.canResetHistory) {
        if (force) await _markResetDue();
        return false;
      }
      final meta = GitBranchMeta(
        formatVersion: snap.meta.formatVersion,
        lastResetAtMs: _clock().toUtc().millisecondsSinceEpoch,
      );
      final puts = {kGitMetaPath: meta.encode()};
      final who = await identity();
      try {
        final tip = await api.replaceHistory(
          _hostCommit(
            snap,
            message: 'Reset history from ${who.messageLabel}',
            who: who,
            puts: puts,
          ),
        );
        _apply(
          GitApiSnapshot(
            tip: tip,
            index: snap.index,
            meta: meta,
            files: _filesAfter(snap.files, puts, const {}),
          ),
          _look(),
        );
        return true;
      } on GitException catch (e) {
        if (e.code != GitErrorCode.staleTip) rethrow;
        final now = await refresh();
        if (now.tip == snap.tip) {
          throw GitException(
            'The Git host refused to reset the branch history.',
            code: GitErrorCode.protectedBranch,
            serverReason: e.serverReason,
            cause: e,
          );
        }
        if (!force) return false;
        if (attempt >= maxAttempts) {
          throw GitException(
            'Other devices kept changing the branch, so its history was not '
            'reset.',
            code: GitErrorCode.staleTip,
            cause: e,
          );
        }
        await Future<void>.delayed(_retryDelay(attempt));
      }
    }
  }

  /// Raises the deleted-bytes count to the reset threshold.
  Future<void> _markResetDue() => _commit(
    messagePrefix: 'Ask for a history reset',
    draft: (snap) => snap.meta.deletedBytesSinceReset >= resetThresholdBytes
        ? null
        : (
            plan: GitCommitPlan(
              puts: const {},
              deletes: const {},
              index: snap.index,
              meta: snap.meta.copyWith(
                deletedBytesSinceReset: resetThresholdBytes,
              ),
            ),
            files: const {},
          ),
    landed: (_, now) => now.meta.deletedBytesSinceReset >= resetThresholdBytes,
  );
}
