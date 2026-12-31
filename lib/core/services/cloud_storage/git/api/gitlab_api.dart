import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:submersion/core/services/cloud_storage/git/api/git_api_http.dart';
import 'package:submersion/core/services/cloud_storage/git/api/git_host_api.dart';
import 'package:submersion/core/services/cloud_storage/git/api/git_host_api_support.dart';
import 'package:submersion/core/services/cloud_storage/git/git_branch_client.dart';
import 'package:submersion/core/services/cloud_storage/git/git_branch_files.dart';
import 'package:submersion/core/services/cloud_storage/git/git_errors.dart';
import 'package:submersion/core/services/cloud_storage/git/git_index_reconcile.dart';
import 'package:submersion/core/services/cloud_storage/git/git_object_id.dart';
import 'package:submersion/core/services/cloud_storage/git/git_remote.dart';

/// gitlab.com and self-managed GitLab, through the REST API.
///
/// One request makes a whole commit. It names the tip each file was seen at,
/// and Submersion's own files change with every commit, so a peer's commit
/// makes the request fail instead of being overwritten. One that lands
/// between GitLab's check and its commit does not. A delete therefore takes
/// two commits: the first moves the file, whatever it holds by then, to
/// [kGitDeletingFolder], and the second deletes it there, or moves it back
/// when it is not the version meant.
final class GitLabApi extends GitHostApiBase {
  /// [mount] is how many segments of the repository's address are the path
  /// the server itself is under.
  GitLabApi(GitRemote remote, {int mount = 0, http.Client? client})
    : _projects = '${apiRoot(remote, mount)}/projects',
      super(
        GitApiHttp(
          root:
              '${apiRoot(remote, mount)}/projects/'
              '${Uri.encodeComponent(gitRepoSegments(remote).skip(mount).join('/'))}',
          token: remote.token,
          client: client,
        ),
      );

  /// Where the API of the server holding [remote] is, when the first [mount]
  /// segments of its address are the path the server is under.
  static String apiRoot(GitRemote remote, int mount) => [
    remote.cloneUrl.origin,
    ...gitRepoSegments(remote).take(mount).map(Uri.encodeComponent),
    'api/v4',
  ].join('/');

  /// The address of the list of projects.
  final String _projects;

  /// The most entries GitLab sends in one page.
  static const int _pageSize = 100;

  /// The first role that may push.
  static const int _developer = 30;

  /// How often finishing deletes is tried while peers keep committing.
  static const int _finishAttempts = 4;

  static final Random _random = Random();

  static final RegExp _heldPath = RegExp(
    '^${RegExp.escape(kGitDeletingFolder)}/([0-9a-f]+)/[0-9a-f]+/(.+)\$',
  );

  @override
  bool get canResetHistory => false;

  @override
  bool get canAddUnrelatedBranch => false;

  /// The committer is always the token's owner, with the commit email from
  /// their profile. Only the author can be set.
  @override
  bool get exposesCommitter => true;

  @override
  Future<GitHostRepo> repository() async {
    final project = (await rest.call('GET', '', fresh: true)).object;
    final permissions = project['permissions'];
    int level(String kind) => permissions is Map && permissions[kind] is Map
        ? (permissions[kind] as Map)['access_level'] as int? ?? 0
        : 0;
    return (
      isEmpty: project['empty_repo'] == true,
      canPush:
          max(level('project_access'), level('group_access')) >= _developer ||
          await _mayPush(gitJson<int>(project['id'])),
      isArchived: project['archived'] == true,
      defaultBranch: project['default_branch'] as String?,
    );
  }

  /// Whether project [id] is among those the token's owner may push to. The
  /// project itself leaves out a role that comes from a parent group or a
  /// group it is shared with; this list counts them.
  Future<bool> _mayPush(int id) async {
    final reply = await rest.call(
      'GET',
      _projects,
      query: {
        'min_access_level': '$_developer',
        'id_after': '${id - 1}',
        'id_before': '${id + 1}',
        'simple': 'true',
      },
      fresh: true,
    );
    return gitJson<List<Object?>>(reply.json).isNotEmpty;
  }

  // A commit to no branch.
  @override
  GitInvalidWrite get invalidWrite => (
    method: 'POST',
    path: '/repository/commits',
    body: const {},
    refusals: const {400},
  );

  @override
  Future<GitObjectId?> branchTip(String branch) async {
    final reply = await rest.send(
      'GET',
      '/repository/branches/${Uri.encodeComponent(branch)}',
      fresh: true,
    );
    if (reply.status == 404) {
      // Also what a project the token cannot see answers.
      await rest.call('GET', '', fresh: true);
      return null;
    }
    if (!reply.ok) throw rest.error(reply);
    return gitHostId(
      gitJson<Map<String, Object?>>(reply.object['commit'])['id'],
    );
  }

  @override
  Future<GitHostTree> tree(GitObjectId commit) async {
    final info = (await rest.call(
      'GET',
      '/repository/commits/${commit.hex}',
    )).object;
    return (
      files: await _list(commit),
      committedAt: DateTime.parse(
        gitJson<String>(info['committed_date']),
      ).toUtc(),
    );
  }

  /// The files at [commit], or those below [folder].
  Future<List<GitListedFile>> _list(
    GitObjectId commit, {
    String? folder,
  }) async {
    final files = <GitListedFile>[];
    // Until a page comes back empty, whatever size the server cuts pages to:
    // a file missing here would look deleted.
    for (var page = 1; ; page++) {
      final reply = await rest.send(
        'GET',
        '/repository/tree',
        query: {
          'ref': commit.hex,
          'path': ?folder,
          'recursive': 'true',
          'per_page': '$_pageSize',
          'page': '$page',
        },
      );
      // No such folder.
      if (folder != null && reply.status == 404) return files;
      if (!reply.ok) throw rest.error(reply);
      final entries = gitJson<List<Object?>>(reply.json);
      if (entries.isEmpty) return files;
      files.addAll(gitTreeFiles(entries, idKey: 'id'));
    }
  }

  @override
  Future<Uint8List> readFile(GitObjectId commit, GitListedFile file) async =>
      (await rest.call('GET', '/repository/blobs/${file.id.hex}/raw')).bytes;

  @override
  Future<GitObjectId> commit(GitHostCommit commit) => _commit(commit);

  /// GitLab creates the branch named in the first commit only while the
  /// project is empty, which the session has checked.
  @override
  Future<GitObjectId> createBranch(
    GitHostCommit first, {
    required bool emptyRepository,
  }) => _commit(first);

  Future<GitObjectId> _commit(GitHostCommit commit) => staleWhenMoved(
    commit.branch,
    commit.parent,
    () async {
      final parent = commit.parent;
      final nonce = _random.nextInt(0x7fffffff).toRadixString(16);
      final made = await _post(
        commit.branch,
        commit.message,
        commit.author,
        parent,
        [
          for (final MapEntry(:key, :value) in commit.puts.entries)
            {
              'action': commit.known.containsKey(key) ? 'update' : 'create',
              'file_path': key,
              'content': base64.encode(value),
              'encoding': 'base64',
              if (commit.known.containsKey(key)) 'last_commit_id': ?parent?.hex,
            },
          for (final path in commit.deletes)
            {
              'action': 'move',
              'file_path':
                  '$kGitDeletingFolder/${commit.known[path]!.hex}/$nonce/$path',
              'previous_path': path,
              'last_commit_id': ?parent?.hex,
            },
        ],
      );
      if (commit.deletes.isNotEmpty) {
        final done = await _finish(
          commit.branch,
          made.id,
          () async => commit.author,
        );
        if (made.asPlanned && done.asPlanned) return done.tip;
      } else if (made.asPlanned) {
        return made.id;
      }
      // Ours is made, but what the caller believes the branch holds is out
      // of date. It reads the branch again and works out what is left of
      // its change, which can be nothing.
      throw GitException(
        'Another device changed the branch at the same moment.',
        code: commit.deletes.isEmpty
            ? GitErrorCode.unexpected
            : GitErrorCode.staleTip,
        host: host,
      );
    },
  );

  /// Makes one commit. It is `asPlanned` when it landed on [parent]: GitLab
  /// checks the files before it commits, so a peer's commit can land in
  /// between and ours on top of it.
  Future<({GitObjectId id, bool asPlanned})> _post(
    String branch,
    String message,
    GitCommitIdentity author,
    GitObjectId? parent,
    List<Map<String, Object?>> actions,
  ) async {
    final made = (await rest.call(
      'POST',
      '/repository/commits',
      json: {
        'branch': branch,
        'commit_message': message,
        'author_name': author.name,
        'author_email': kGitCommitEmail,
        'actions': actions,
      },
    )).object;
    final parents = made['parent_ids'];
    return (
      id: gitHostId(made['id']),
      asPlanned:
          parent == null ||
          parents is! List ||
          parents.isEmpty ||
          parents.contains(parent.hex),
    );
  }

  @override
  Future<GitObjectId> finishDeletes(
    String branch,
    GitObjectId tip, {
    required Future<GitCommitIdentity> Function() author,
  }) async => (await _finish(branch, tip, author)).tip;

  /// Empties [kGitDeletingFolder], and says whether every file in it was
  /// deleted with no peer in between.
  ///
  /// GitLab decides which files exist as it makes the commit, so a move back
  /// never lands on a newer version, and of two devices finishing the same
  /// delete only one does.
  Future<({GitObjectId tip, bool asPlanned})> _finish(
    String branch,
    GitObjectId start,
    Future<GitCommitIdentity> Function() author,
  ) async {
    var tip = start;
    var asPlanned = true;
    for (var attempt = 1; ; attempt++) {
      final held = [
        for (final file in await _list(tip, folder: kGitDeletingFolder))
          if (_heldPath.firstMatch(file.path) case final match?)
            (file: file, path: match[2]!, meant: match[1] == file.id.hex),
      ];
      if (held.isEmpty) return (tip: tip, asPlanned: asPlanned);
      final present = <String>{};
      if (held.any((held) => !held.meant)) {
        asPlanned = false;
        present.addAll((await _list(tip)).map((file) => file.path));
      }
      try {
        final made = await _post(
          branch,
          'Finish deleting files',
          await author(),
          tip,
          [
            for (final (:file, :path, :meant) in held)
              // A newer version is at the path already when it is present.
              meant || !present.add(path)
                  ? {'action': 'delete', 'file_path': file.path}
                  : {
                      'action': 'move',
                      'file_path': path,
                      'previous_path': file.path,
                    },
          ],
        );
        return (tip: made.id, asPlanned: asPlanned && made.asPlanned);
      } on GitException {
        final now = await branchTip(branch);
        if (attempt >= _finishAttempts || now == null || now == tip) rethrow;
        tip = now;
        asPlanned = false;
      }
    }
  }

  @override
  Future<GitObjectId> replaceHistory(GitHostCommit commit) =>
      throw UnsupportedError('GitLab has no API to replace a history');
}
