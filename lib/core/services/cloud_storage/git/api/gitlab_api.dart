import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:submersion/core/services/cloud_storage/git/api/git_api_http.dart';
import 'package:submersion/core/services/cloud_storage/git/api/git_host_api.dart';
import 'package:submersion/core/services/cloud_storage/git/api/git_host_api_support.dart';
import 'package:submersion/core/services/cloud_storage/git/git_branch_files.dart';
import 'package:submersion/core/services/cloud_storage/git/git_index_reconcile.dart';
import 'package:submersion/core/services/cloud_storage/git/git_object_id.dart';
import 'package:submersion/core/services/cloud_storage/git/git_remote.dart';

/// gitlab.com and self-managed GitLab, through the REST API.
///
/// One request makes a whole commit. It names the tip each file was seen at,
/// and Submersion's own files change with every commit, so a peer's commit
/// makes the request fail instead of being overwritten.
final class GitLabApi extends GitHostApiBase {
  GitLabApi(GitRemote remote, {http.Client? client})
    : super(
        GitApiHttp(
          root:
              '${remote.cloneUrl.origin}/api/v4/projects/'
              '${Uri.encodeComponent(gitRepoSegments(remote).join('/'))}',
          token: remote.token,
          client: client,
        ),
      );

  /// The most entries GitLab sends in one page.
  static const int _pageSize = 100;

  /// The first role that may push.
  static const int _developer = 30;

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
          max(level('project_access'), level('group_access')) >= _developer,
      defaultBranch: project['default_branch'] as String?,
    );
  }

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
        final reply = await rest.call(
          'POST',
          '/repository/commits',
          json: {
            'branch': commit.branch,
            'commit_message': commit.message,
            'author_name': commit.author.name,
            'author_email': kGitCommitEmail,
            'actions': [
              for (final MapEntry(:key, :value) in commit.puts.entries)
                {
                  'action': commit.known.containsKey(key) ? 'update' : 'create',
                  'file_path': key,
                  'content': base64.encode(value),
                  'encoding': 'base64',
                  if (commit.known.containsKey(key)) 'last_commit_id': ?parent,
                },
              for (final path in commit.deletes)
                {
                  'action': 'delete',
                  'file_path': path,
                  'last_commit_id': ?parent,
                },
            ],
          },
        );
        return gitHostId(reply.object['id']);
      });

  @override
  Future<GitObjectId> replaceHistory(GitHostCommit commit) =>
      throw UnsupportedError('GitLab has no API to replace a history');
}
