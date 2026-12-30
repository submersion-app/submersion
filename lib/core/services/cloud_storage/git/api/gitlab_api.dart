import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:submersion/core/services/cloud_storage/git/api/git_api_http.dart';
import 'package:submersion/core/services/cloud_storage/git/api/git_host_api.dart';
import 'package:submersion/core/services/cloud_storage/git/api/git_host_api_support.dart';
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
/// between GitLab's check and its commit does not; what our commit deleted
/// of it is put back.
final class GitLabApi extends GitHostApiBase {
  GitLabApi(GitRemote remote, {http.Client? client})
    : _projects = '${remote.cloneUrl.origin}/api/v4/projects',
      super(
        GitApiHttp(
          root:
              '${remote.cloneUrl.origin}/api/v4/projects/'
              '${Uri.encodeComponent(gitRepoSegments(remote).join('/'))}',
          token: remote.token,
          client: client,
        ),
      );

  /// The address of the list of projects.
  final String _projects;

  /// The most entries GitLab sends in one page.
  static const int _pageSize = 100;

  /// The first role that may push.
  static const int _developer = 30;

  /// How often putting a file back is tried while peers keep committing.
  static const int _putBackAttempts = 4;

  /// Our commits that landed on a peer's commit GitLab's check had not seen,
  /// each with that peer's commit. Their deletes are still to be looked over.
  final List<({GitHostCommit ours, GitObjectId theirs})> _unchecked = [];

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

  /// First puts back what an earlier commit deleted of a peer's.
  @override
  Future<GitObjectId?> branchTip(String branch) async {
    for (final late in [..._unchecked]) {
      await _putBack(late.ours, late.theirs);
      _unchecked.remove(late);
    }
    return _tip(branch);
  }

  Future<GitObjectId?> _tip(String branch) async {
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
    final files = <GitListedFile>[];
    // Until a page comes back empty, whatever size the server cuts pages to:
    // a file missing here would look deleted.
    for (var page = 1; ; page++) {
      final reply = await rest.call(
        'GET',
        '/repository/tree',
        query: {
          'ref': commit.hex,
          'recursive': 'true',
          'per_page': '$_pageSize',
          'page': '$page',
        },
      );
      final entries = gitJson<List<Object?>>(reply.json);
      if (entries.isEmpty) break;
      files.addAll(gitTreeFiles(entries, idKey: 'id'));
    }
    return (
      files: files,
      committedAt: DateTime.parse(
        gitJson<String>(info['committed_date']),
      ).toUtc(),
    );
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

  Future<GitObjectId> _commit(GitHostCommit commit) =>
      staleWhenMoved(commit.branch, commit.parent, () async {
        final parent = commit.parent?.hex;
        final made = await _post(commit, commit.message, [
          for (final MapEntry(:key, :value) in commit.puts.entries)
            {
              'action': commit.known.containsKey(key) ? 'update' : 'create',
              'file_path': key,
              'content': base64.encode(value),
              'encoding': 'base64',
              if (commit.known.containsKey(key)) 'last_commit_id': ?parent,
            },
          for (final path in commit.deletes)
            {'action': 'delete', 'file_path': path, 'last_commit_id': ?parent},
        ]);
        // GitLab checks the files before it commits, so a peer's commit can
        // land in between and ours on top of it. Ours is made, but what the
        // caller believes the branch holds is out of date: an unexpected
        // reply has it read the branch again, and find this commit there. One
        // that deleted files may have deleted a peer's new version, so it is
        // stale instead: the next look at the branch puts that back, and the
        // caller works out its change again.
        final parents = made['parent_ids'];
        if (parent != null &&
            parents is List &&
            parents.isNotEmpty &&
            !parents.contains(parent)) {
          final deleted = commit.deletes.isNotEmpty;
          if (deleted) {
            _unchecked.add((ours: commit, theirs: gitHostId(parents.first)));
          }
          throw GitException(
            'Another device changed the branch at the same moment.',
            code: deleted ? GitErrorCode.staleTip : GitErrorCode.unexpected,
            host: host,
          );
        }
        return gitHostId(made['id']);
      });

  Future<Map<String, Object?>> _post(
    GitHostCommit commit,
    String message,
    List<Map<String, Object?>> actions,
  ) async => (await rest.call(
    'POST',
    '/repository/commits',
    json: {
      'branch': commit.branch,
      'commit_message': message,
      'author_name': commit.author.name,
      'author_email': kGitCommitEmail,
      'actions': actions,
    },
  )).object;

  /// Adds the files again that [ours] deleted although [theirs], the commit
  /// it landed on, held another version than the one it meant to delete.
  ///
  /// GitLab refuses to create a file that exists as it makes the commit, not
  /// before, so a version newer still is never overwritten.
  Future<void> _putBack(GitHostCommit ours, GitObjectId theirs) async {
    final lost = {
      for (final file in (await tree(theirs)).files)
        if (ours.deletes.contains(file.path) &&
            file.id != ours.known[file.path])
          file.path: file,
    };
    if (lost.isEmpty) return;
    final contents = {
      for (final MapEntry(:key, :value) in lost.entries)
        key: base64.encode(await _checked(theirs, value)),
    };
    for (var attempt = 1; ; attempt++) {
      final tip = await _tip(ours.branch);
      if (tip == null) return;
      final present = {for (final file in (await tree(tip)).files) file.path};
      final missing = contents.keys.where((path) => !present.contains(path));
      if (missing.isEmpty) return;
      try {
        await _post(ours, 'Put back what another device had just changed', [
          for (final path in missing)
            {
              'action': 'create',
              'file_path': path,
              'content': contents[path],
              'encoding': 'base64',
            },
        ]);
        return;
      } on GitException {
        if (attempt >= _putBackAttempts || await _tip(ours.branch) == tip) {
          rethrow;
        }
      }
    }
  }

  /// The bytes of [file], or an error when they are not what its id says.
  Future<Uint8List> _checked(GitObjectId commit, GitListedFile file) async {
    final bytes = await readFile(commit, file);
    if (await hashGitObjectOffIsolate(GitObjectType.blob, bytes) == file.id) {
      return bytes;
    }
    throw GitException(
      'The Git host sent a damaged copy of ${file.path}.',
      code: GitErrorCode.unexpected,
      host: host,
    );
  }

  @override
  Future<GitObjectId> replaceHistory(GitHostCommit commit) =>
      throw UnsupportedError('GitLab has no API to replace a history');
}
