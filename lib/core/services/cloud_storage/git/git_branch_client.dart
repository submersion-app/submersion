import 'dart:io';
import 'dart:typed_data';

import 'package:submersion/core/services/cloud_storage/git/git_branch_files.dart';
import 'package:submersion/core/services/cloud_storage/git/git_object_id.dart';

/// Who a commit says it is from. [messageLabel] goes in the message
/// (`Sync from <label>`).
final class GitCommitIdentity {
  const GitCommitIdentity({required this.name, required this.messageLabel});

  final String name;
  final String messageLabel;
}

/// Who commits say they are from. Commit metadata is never encrypted, so
/// under encrypted sync the device's display name stays out of it.
GitCommitIdentity gitCommitIdentityFor({
  required String deviceId,
  required String? deviceName,
  required bool encrypted,
}) {
  final short = deviceId.length > 8 ? deviceId.substring(0, 8) : deviceId;
  final neutral = 'Submersion $short';
  final name = encrypted || deviceName == null || deviceName.trim().isEmpty
      ? neutral
      : deviceName.trim();
  return GitCommitIdentity(name: name, messageLabel: name);
}

/// A file to write, from memory or from disk.
final class GitPut {
  GitPut.bytes(Uint8List data) : this._(data, null);
  GitPut.file(File file) : this._(null, file);
  GitPut._(this.data, this.file);

  /// The bytes, for a put from memory; null for one from disk.
  final Uint8List? data;

  /// The file, for a put from disk; null for one from memory.
  final File? file;

  /// How many bytes there are.
  Future<int> length() async => data?.length ?? await file!.length();

  /// Every byte.
  Future<Uint8List> readAll() async => data ?? await file!.readAsBytes();

  /// The first [n] bytes, or all of them when there are fewer.
  Future<Uint8List> head(int n) async {
    final data = this.data;
    if (data != null) {
      return Uint8List.sublistView(data, 0, n < data.length ? n : data.length);
    }
    final raf = await file!.open();
    try {
      return await raf.read(n);
    } finally {
      await raf.close();
    }
  }
}

/// One commit's worth of change. [deletes] maps each path to the blob id the
/// device saw when it decided to delete it; a delete whose path now holds a
/// different blob (a peer rewrote it) is dropped. A null id deletes whatever
/// the path holds, for a caller that never listed it (backup pruning).
final class GitChange {
  GitChange({this.puts = const {}, this.deletes = const {}});

  final Map<String, GitPut> puts;
  final Map<String, GitObjectId?> deletes;
}

/// The branch as a [GitBranchClient] last saw it.
abstract interface class GitBranchView {
  GitObjectId get tip;
  GitIndex get index;
  GitBranchMeta get meta;
}

/// Reads and commits files on the one branch Submersion owns.
///
/// Installed apps speak Git's own protocol; a browser, which Git hosts refuse
/// that to, goes through the host's REST API (issue #4163). Both keep the
/// same safety rules: a missing branch is created, and one without
/// [kGitMetaPath] is refused and never written.
abstract interface class GitBranchClient {
  String get branch;

  /// The branch as last read; null before [open].
  GitBranchView? get current;

  /// Whether this client can replace the branch history. One that cannot
  /// marks the branch as due, for an installed app to reset.
  bool get canResetHistory;

  /// Adopts the branch, or creates it when it does not exist.
  Future<GitBranchView> open();

  /// Re-reads the branch.
  Future<GitBranchView> refresh();

  /// Checks the branch without writing: whether it exists, and whether
  /// creating it would make it the repository's default.
  Future<({bool exists, bool willBecomeDefault})> inspect();

  Future<Uint8List> readFile(String path);

  /// Writes the file to [destination] whole, or not at all.
  Future<void> readFileTo(String path, File destination);

  /// How many bytes writing a file of [size] sends.
  int bytesToSend(int size);

  /// Commits [change] on the current tip, again on a newer one if a peer
  /// got there first.
  Future<GitBranchView> commit(
    GitChange change, {
    required String messagePrefix,
  });

  /// Replaces the history with the current files when enough was deleted, or
  /// always with [force]. Returns whether it did.
  Future<bool> resetHistoryIfDue({bool force = false});

  /// Throws unless the credentials may write to the repository.
  Future<void> checkPushAccess();

  /// Whether anyone can read the repository; throws when unclear.
  Future<bool> checkPubliclyReadable();

  /// As [checkPubliclyReadable], with null for an unclear answer.
  Future<bool?> isPubliclyReadable();

  void close();
}
