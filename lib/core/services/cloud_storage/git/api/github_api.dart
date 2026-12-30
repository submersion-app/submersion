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

/// github.com, through its REST API and, for a history reset, GraphQL.
///
/// A commit is built from blobs, a tree and a commit object, and exists only
/// once the branch is moved to it. The branch moves only forward from the tip
/// the commit was made on, so a peer's commit is never overwritten.
final class GitHubApi extends GitHostApiBase {
  GitHubApi(GitRemote remote, {http.Client? client})
    : super(
        GitApiHttp(
          root:
              '$_api/repos/'
              '${gitRepoSegments(remote).map(Uri.encodeComponent).join('/')}',
          token: remote.token,
          client: client,
        ),
      );

  static const String _api = 'https://api.github.com';

  /// The tree of the commit last read or made, which the next commit is
  /// nearly always built on.
  (GitObjectId, String)? _knownTree;

  @override
  String get host => 'github.com';

  @override
  bool get canResetHistory => true;

  @override
  bool get canAddUnrelatedBranch => true;

  @override
  bool get exposesCommitter => false;

  @override
  Future<GitHostRepo> repository() async {
    final repo = (await rest.call('GET', '', fresh: true)).object;
    final branches = await rest.call(
      'GET',
      '/branches',
      query: {'per_page': '1'},
      fresh: true,
    );
    final permissions = repo['permissions'];
    return (
      isEmpty: gitJson<List<Object?>>(branches.json).isEmpty,
      canPush: permissions is Map && permissions['push'] == true,
      isArchived: repo['archived'] == true,
      defaultBranch: repo['default_branch'] as String?,
    );
  }

  // A blob with no content. An empty repository answers 409.
  @override
  GitInvalidWrite get invalidWrite => (
    method: 'POST',
    path: '/git/blobs',
    body: const {},
    refusals: const {409, 422},
  );

  /// GitHub lets a visitor ask only 60 times an hour, counted per network
  /// address. When that is used up, the token's own view of the repository
  /// answers instead.
  @override
  Future<bool> checkPubliclyReadable() async {
    try {
      return await super.checkPubliclyReadable();
    } on GitException catch (e) {
      if (e.code != GitErrorCode.rateLimited) rethrow;
      final repo = (await rest.call('GET', '', fresh: true)).object;
      return !gitJson<bool>(repo['private']);
    }
  }

  static String _branchPath(String branch) =>
      branch.split('/').map(Uri.encodeComponent).join('/');

  @override
  Future<GitObjectId?> branchTip(String branch) async {
    final reply = await rest.send(
      'GET',
      '/git/ref/heads/${_branchPath(branch)}',
      fresh: true,
    );
    // 409: the repository has no commits, so no branches either.
    if (reply.status == 409) return null;
    if (reply.status == 404) {
      // Also what a repository the token cannot see answers.
      await rest.call('GET', '', fresh: true);
      return null;
    }
    if (!reply.ok) throw rest.error(reply);
    return gitHostId(
      gitJson<Map<String, Object?>>(reply.object['object'])['sha'],
    );
  }

  Future<Map<String, Object?>> _commitInfo(GitObjectId commit) async {
    final info = (await rest.call('GET', '/git/commits/${commit.hex}')).object;
    final tree = gitJson<Map<String, Object?>>(info['tree'])['sha'];
    _knownTree = (commit, gitJson<String>(tree));
    return info;
  }

  Future<String> _treeOf(GitObjectId commit) async {
    if (_knownTree case (final known, final tree) when known == commit) {
      return tree;
    }
    await _commitInfo(commit);
    return _knownTree!.$2;
  }

  @override
  Future<GitHostTree> tree(GitObjectId commit) async {
    final info = await _commitInfo(commit);
    final committer = gitJson<Map<String, Object?>>(info['committer']);
    final reply = (await rest.call(
      'GET',
      '/git/trees/${commit.hex}',
      query: {'recursive': '1'},
    )).object;
    if (reply['truncated'] == true) {
      throw GitException(
        'The Git host did not list every file.',
        code: GitErrorCode.unexpected,
        host: host,
      );
    }
    return (
      files: gitTreeFiles(gitJson<List<Object?>>(reply['tree'])),
      committedAt: DateTime.parse(gitJson<String>(committer['date'])).toUtc(),
    );
  }

  @override
  Future<Uint8List> readFile(GitObjectId commit, GitListedFile file) async =>
      (await rest.call(
        'GET',
        '/git/blobs/${file.id.hex}',
        accept: 'application/vnd.github.raw+json',
      )).bytes;

  static Map<String, String> _author(GitHostCommit commit) => {
    'name': commit.author.name,
    'email': kGitCommitEmail,
    'date': '${commit.when.toUtc().toIso8601String().split('.').first}Z',
  };

  /// Makes the commit object, which no branch holds yet. [parent] is the
  /// commit before it; [base] the one whose files it starts from.
  Future<GitObjectId> _build(
    GitHostCommit commit, {
    required GitObjectId? base,
    required GitObjectId? parent,
  }) async {
    final entries = <Map<String, Object?>>[];
    void add(String path, String? sha) => entries.add({
      'path': path,
      'mode': '100644',
      'type': 'blob',
      'sha': sha,
    });
    // One at a time: GitHub limits writes sent side by side.
    for (final MapEntry(:key, :value) in commit.puts.entries) {
      final blob = await rest.call(
        'POST',
        '/git/blobs',
        json: {'content': base64.encode(value), 'encoding': 'base64'},
      );
      add(key, gitJson<String>(blob.object['sha']));
    }
    // A null id removes the path.
    for (final path in commit.deletes) {
      add(path, null);
    }
    final tree = gitJson<String>(
      (await rest.call(
        'POST',
        '/git/trees',
        json: {
          if (base != null) 'base_tree': await _treeOf(base),
          'tree': entries,
        },
      )).object['sha'],
    );
    final made = await rest.call(
      'POST',
      '/git/commits',
      json: {
        'message': commit.message,
        'tree': tree,
        'parents': [?parent?.hex],
        'author': _author(commit),
        'committer': _author(commit),
      },
    );
    final id = gitHostId(made.object['sha']);
    _knownTree = (id, tree);
    return id;
  }

  @override
  Future<GitObjectId> commit(GitHostCommit commit) =>
      staleWhenMoved(commit.branch, commit.parent, () => _advance(commit));

  Future<GitObjectId> _advance(GitHostCommit commit) async {
    final id = await _build(commit, base: commit.parent, parent: commit.parent);
    await rest.call(
      'PATCH',
      '/git/refs/heads/${_branchPath(commit.branch)}',
      json: {'sha': id.hex, 'force': false},
    );
    return id;
  }

  @override
  Future<GitObjectId> createBranch(
    GitHostCommit first, {
    required bool emptyRepository,
  }) => staleWhenMoved(first.branch, null, () async {
    if (!emptyRepository) {
      final id = await _build(first, base: null, parent: null);
      await rest.call(
        'POST',
        '/git/refs',
        json: {'ref': 'refs/heads/${first.branch}', 'sha': id.hex},
      );
      return id;
    }
    // Nothing but a file can be written until the repository has a commit.
    // Submersion's marker goes first, so a create that stops here leaves a
    // branch the next attempt adopts.
    final made = await rest.send(
      'PUT',
      '/contents/$kGitMetaPath',
      json: {
        'message': first.message,
        'branch': first.branch,
        'content': base64.encode(first.puts[kGitMetaPath]!),
        'author': _author(first),
        'committer': _author(first),
      },
    );
    if (const {404, 409, 422}.contains(made.status)) {
      throw GitException(
        'GitHub cannot add a branch to an empty repository from a browser. '
        'Add a README to the repository on GitHub, then try again.',
        code: GitErrorCode.needsFirstCommit,
        statusCode: made.status,
        host: host,
      );
    }
    if (!made.ok) throw rest.error(made);
    return _advance(
      GitHostCommit(
        branch: first.branch,
        parent: gitHostId(
          gitJson<Map<String, Object?>>(made.object['commit'])['sha'],
        ),
        message: first.message,
        author: first.author,
        when: first.when,
        puts: first.puts,
      ),
    );
  });

  /// GraphQL moves the branch only if it is still at the tip named here, which
  /// the REST API cannot check for a forced move.
  @override
  Future<GitObjectId> replaceHistory(GitHostCommit commit) async {
    final repo = (await rest.call('GET', '')).object;
    final id = await _build(commit, base: commit.parent, parent: null);
    final reply = (await rest.call(
      'POST',
      '$_api/graphql',
      json: {
        'query':
            r'mutation($input: UpdateRefsInput!) '
            '{ updateRefs(input: \$input) { clientMutationId } }',
        'variables': {
          'input': {
            'repositoryId': gitJson<String>(repo['node_id']),
            'refUpdates': [
              {
                'name': 'refs/heads/${commit.branch}',
                'beforeOid': commit.parent!.hex,
                'afterOid': id.hex,
                'force': true,
              },
            ],
          },
        },
      },
    )).object;
    final errors = reply['errors'];
    if (errors is! List || errors.isEmpty) return id;
    final error = gitJson<Map<String, Object?>>(errors.first);
    final (code, message) = switch (error['type']) {
      'RATE_LIMITED' => (
        GitErrorCode.rateLimited,
        'The Git host is limiting requests.',
      ),
      _ when await branchTip(commit.branch) != commit.parent => (
        GitErrorCode.staleTip,
        'Another device changed the branch first.',
      ),
      _ => (
        GitErrorCode.protectedBranch,
        'The Git host refused to reset the branch history.',
      ),
    };
    throw GitException(
      message,
      code: code,
      host: host,
      serverReason: '${error['message']}',
    );
  }
}
