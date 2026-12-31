import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:submersion/core/services/cloud_storage/git/git_index_reconcile.dart';
import 'package:submersion/core/services/cloud_storage/git/git_object_id.dart';

import 'git_cli.dart';

/// Reads and commits files in a bare repository through stock `git`, the way
/// a Git host's API does on its own disk.
final class GitBareRepo {
  GitBareRepo(this.dir);

  final Directory dir;
  int _indexes = 0;

  static Future<GitBareRepo> create() async =>
      GitBareRepo(await initTempRepo(bare: true));

  Future<Uint8List> _run(
    List<String> args, {
    List<int>? stdin,
    Map<String, String> env = const {},
  }) async {
    final process = await Process.start(
      'git',
      args,
      workingDirectory: dir.path,
      environment: {...fixedGitEnv, ...env},
    );
    // Drained while stdin is written, or a full pipe stalls both sides.
    final out = process.stdout.fold(BytesBuilder(copy: false), (b, chunk) {
      return b..add(chunk);
    });
    final err = process.stderr.transform(utf8.decoder).join();
    if (stdin != null) process.stdin.add(stdin);
    await process.stdin.close();
    final code = await process.exitCode;
    if (code != 0) {
      throw ProcessException('git', args, await err, code);
    }
    return (await out).takeBytes();
  }

  Future<String> git(
    List<String> args, {
    List<int>? stdin,
    Map<String, String> env = const {},
  }) async => utf8.decode(await _run(args, stdin: stdin, env: env)).trim();

  /// Whether the repository has no branches.
  Future<bool> isEmpty() async =>
      (await git(['for-each-ref', 'refs/heads'])).isEmpty;

  Future<String?> tip(String branch) async {
    final id = await git([
      'for-each-ref',
      '--format=%(objectname)',
      'refs/heads/$branch',
    ]);
    return id.isEmpty ? null : id;
  }

  /// Every file at [commit], with sizes.
  Future<List<GitListedFile>> files(String commit) async {
    final out = await git(['ls-tree', '-r', '-l', '-z', commit]);
    return [
      for (final line in out.split('\x00'))
        if (line.isNotEmpty) _file(line),
    ];
  }

  static GitListedFile _file(String line) {
    final tab = line.indexOf('\t');
    final [mode, _, id, size] = line.substring(0, tab).split(RegExp(' +'));
    return (
      path: line.substring(tab + 1),
      id: GitObjectId.fromHex(id),
      mode: int.parse(mode, radix: 8),
      size: int.parse(size),
    );
  }

  Future<DateTime> committedAt(String commit) async =>
      DateTime.fromMillisecondsSinceEpoch(
        int.parse(await git(['log', '-1', '--format=%ct', commit])) * 1000,
        isUtc: true,
      );

  Future<Uint8List> blob(String id) => _run(['cat-file', 'blob', id]);

  Future<String> writeBlob(List<int> bytes) =>
      git(['hash-object', '-w', '--stdin'], stdin: bytes);

  /// The tree of [base] (none when null) with [blobs] put and [deletes]
  /// removed.
  Future<String> writeTree(
    String? base,
    Map<String, String> blobs, [
    Iterable<String> deletes = const [],
  ]) async {
    final env = {'GIT_INDEX_FILE': joinPath(dir, 'test-index-${_indexes++}')};
    await git(['read-tree', base ?? '--empty'], env: env);
    await git(
      ['update-index', '-z', '--index-info'],
      stdin: utf8.encode(
        [
          for (final path in deletes) '0 ${'0' * 40}\t$path\x00',
          for (final MapEntry(:key, :value) in blobs.entries)
            '100644 $value\t$key\x00',
        ].join(),
      ),
      env: env,
    );
    return git(['write-tree'], env: env);
  }

  Future<String> writeCommit(
    String tree, {
    String? parent,
    String message = 'test',
    String name = 'Test Diver',
    String email = 'diver@example.test',
    DateTime? when,
    (String name, String email)? committer,
  }) => git(
    [
      'commit-tree',
      tree,
      if (parent != null) ...['-p', parent],
      '-m',
      message,
    ],
    env: {
      'GIT_AUTHOR_NAME': name,
      'GIT_AUTHOR_EMAIL': email,
      'GIT_COMMITTER_NAME': committer?.$1 ?? name,
      'GIT_COMMITTER_EMAIL': committer?.$2 ?? email,
      if (when != null) ...{
        'GIT_AUTHOR_DATE': '${when.millisecondsSinceEpoch ~/ 1000} +0000',
        'GIT_COMMITTER_DATE': '${when.millisecondsSinceEpoch ~/ 1000} +0000',
      },
    },
  );

  /// Points [branch] at [commit].
  Future<void> setTip(String branch, String commit) =>
      git(['update-ref', 'refs/heads/$branch', commit]);

  /// Commits [puts] and [deletes] on [branch] as another tool would, without
  /// touching Submersion's index.
  Future<String> commitFiles(
    String branch,
    Map<String, List<int>> puts, {
    Iterable<String> deletes = const [],
  }) async {
    final parent = await tip(branch);
    final tree = await writeTree(parent, {
      for (final MapEntry(:key, :value) in puts.entries)
        key: await writeBlob(value),
    }, deletes);
    final commit = await writeCommit(tree, parent: parent);
    await setTip(branch, commit);
    return commit;
  }

  Future<int> commitCount(String branch) async =>
      int.parse(await git(['rev-list', '--count', 'refs/heads/$branch']));
}
