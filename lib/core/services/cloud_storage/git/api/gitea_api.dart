import 'dart:convert';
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

/// Gitea and Forgejo (Codeberg among them), through their REST API.
///
/// One request makes a whole commit. It names the blob each file held, and
/// Submersion's own files change with every commit, so a peer's commit makes
/// the request fail instead of being overwritten.
final class GiteaApi extends GitHostApiBase {
  GiteaApi(GitRemote remote, {http.Client? client})
    : super(
        GitApiHttp(
          root: '${apiRoot(remote)}/repos/${_repository(remote)}',
          token: remote.token,
          scheme: 'token',
          client: client,
        ),
      );

  /// Where the API of the server holding [remote] is. A repository's address
  /// always ends in owner and name, so anything before them is the path the
  /// server itself is under.
  static String apiRoot(GitRemote remote) {
    final segments = gitRepoSegments(remote);
    final prefix = segments.take(segments.length < 2 ? 0 : segments.length - 2);
    return [
      remote.cloneUrl.origin,
      ...prefix.map(Uri.encodeComponent),
      'api/v1',
    ].join('/');
  }

  static String _repository(GitRemote remote) {
    final segments = gitRepoSegments(remote);
    return segments
        .skip(segments.length < 2 ? 0 : segments.length - 2)
        .map(Uri.encodeComponent)
        .join('/');
  }

  static const int _treePageSize = 1000;

  @override
  bool get canResetHistory => false;

  @override
  bool get canAddUnrelatedBranch => false;

  @override
  bool get exposesCommitter => false;

  @override
  Future<GitHostRepo> repository() async {
    final repo = (await rest.call('GET', '', fresh: true)).object;
    final permissions = repo['permissions'];
    return (
      isEmpty: repo['empty'] == true,
      canPush: permissions is Map && permissions['push'] == true,
      defaultBranch: repo['default_branch'] as String?,
    );
  }

  @override
  Future<GitObjectId?> branchTip(String branch) async {
    final reply = await rest.send(
      'GET',
      '/branches/${Uri.encodeComponent(branch)}',
      fresh: true,
    );
    if (reply.status == 404) {
      // Also what a repository the token cannot see answers.
      await repository();
      return null;
    }
    if (!reply.ok) throw rest.error(reply);
    return gitHostId(
      gitJson<Map<String, Object?>>(reply.object['commit'])['id'],
    );
  }

  @override
  Future<GitHostTree> tree(GitObjectId commit) async {
    final info = (await rest.call('GET', '/git/commits/${commit.hex}')).object;
    final committer = gitJson<Map<String, Object?>>(
      gitJson<Map<String, Object?>>(info['commit'])['committer'],
    );
    final files = <GitListedFile>[];
    for (var page = 1; ; page++) {
      final reply = (await rest.call(
        'GET',
        '/git/trees/${commit.hex}',
        query: {
          'recursive': 'true',
          'per_page': '$_treePageSize',
          'page': '$page',
        },
      )).object;
      final entries = gitJson<List<Object?>>(reply['tree']);
      for (final entry in entries) {
        final file = gitJson<Map<String, Object?>>(entry);
        if (file['type'] != 'blob') continue;
        files.add((
          path: gitJson<String>(file['path']),
          id: gitHostId(file['sha']),
          mode: int.parse(gitJson<String>(file['mode']), radix: 8),
          size: file['size'] as int?,
        ));
      }
      if (reply['truncated'] != true) break;
      if (entries.isEmpty) {
        throw GitException(
          'The Git host did not list every file.',
          code: GitErrorCode.unexpected,
          host: host,
        );
      }
    }
    return (
      files: files,
      committedAt: DateTime.parse(gitJson<String>(committer['date'])).toUtc(),
    );
  }

  @override
  Future<Uint8List> readFile(GitObjectId commit, GitListedFile file) async {
    final path = file.path.split('/').map(Uri.encodeComponent).join('/');
    return (await rest.call(
      'GET',
      '/raw/$path',
      query: {'ref': commit.hex},
    )).bytes;
  }

  @override
  Future<GitObjectId> commit(GitHostCommit commit) => _change(commit);

  /// The server creates the branch named in the first commit only while the
  /// repository is empty, which the session has checked.
  @override
  Future<GitObjectId> createBranch(
    GitHostCommit first, {
    required bool emptyRepository,
  }) => _change(first);

  Future<GitObjectId> _change(GitHostCommit commit) =>
      staleWhenMoved(commit.branch, commit.parent, () async {
        final author = {'name': commit.author.name, 'email': kGitCommitEmail};
        final reply = await rest.call(
          'POST',
          '/contents',
          json: {
            'branch': commit.branch,
            'message': commit.message,
            'author': author,
            'committer': author,
            'files': [
              for (final MapEntry(:key, :value) in commit.puts.entries)
                {
                  'operation': commit.known.containsKey(key)
                      ? 'update'
                      : 'create',
                  'path': key,
                  'content': base64.encode(value),
                  'sha': ?commit.known[key]?.hex,
                },
              for (final path in commit.deletes)
                {
                  'operation': 'delete',
                  'path': path,
                  'sha': ?commit.known[path]?.hex,
                },
            ],
          },
        );
        return gitHostId(
          gitJson<Map<String, Object?>>(reply.object['commit'])['sha'],
        );
      });

  @override
  Future<GitObjectId> replaceHistory(GitHostCommit commit) =>
      throw UnsupportedError('Gitea has no API to replace a history');
}
