import 'dart:convert';

import 'package:http/http.dart' as http;

import 'fake_git_server.dart';

/// GitLab's API for the project `group/sub/logs`.
class FakeGitLabServer extends FakeGitServer {
  FakeGitLabServer(
    super.repo, {
    this.accessLevel = 40,
    this.listsAccess = true,
    this.mount = '',
  });

  /// The path the server is under, as `/gitlab`.
  final String mount;

  /// The token owner's role: 30 is Developer, the first that may push.
  final int accessLevel;

  /// Whether the project names that role. GitLab leaves it out when it comes
  /// from a parent group or a group the project is shared with.
  final bool listsAccess;

  /// Runs once, after a commit was checked and before it is made.
  Future<void> Function()? onChecked;

  /// Whether the reply to the next commit made is lost on its way back.
  bool losesCommitReply = false;

  static const int _projectId = 7;

  static const String ownerEmail = 'owner@example.org';

  @override
  String get authorization => 'Bearer ${FakeGitServer.token}';

  static http.Response _missing() =>
      FakeGitServer.reply({'message': '404 Not Found'}, 404);

  @override
  Future<http.Response> route(http.Request request) async {
    // The project is one segment, its slashes encoded.
    final root = '$mount/api/v4/projects/group%2Fsub%2Flogs';
    if (request.url.path == '$mount/api/v4/projects') {
      return _projects(request.url.queryParameters);
    }
    if (!request.url.path.startsWith(root)) return _missing();
    final segments = request.url.pathSegments.sublist(
      '$mount/api/v4/projects/logs'.split('/').length - 1,
    );
    final query = request.url.queryParameters;
    return switch ((request.method, segments)) {
      ('GET', []) => FakeGitServer.reply({
        'id': _projectId,
        'empty_repo': await repo.isEmpty(),
        'visibility': public ? 'public' : 'private',
        'default_branch': 'main',
        'archived': archived,
        'permissions': {
          'project_access': null,
          'group_access': listsAccess ? {'access_level': accessLevel} : null,
        },
      }),
      ('GET', ['repository', 'branches', final branch]) => await _branch(
        branch,
      ),
      ('GET', ['repository', 'commits', final sha]) => FakeGitServer.reply({
        'id': sha,
        // With an offset, as GitLab writes dates.
        'committed_date': (await repo.committedAt(
          sha,
        )).toIso8601String().replaceFirst('Z', '+00:00'),
      }),
      ('GET', ['repository', 'tree']) => await _tree(query),
      ('GET', ['repository', 'blobs', final sha, 'raw']) => http.Response.bytes(
        await repo.blob(sha),
        200,
      ),
      ('POST', ['repository', 'commits']) => await _commit(
        jsonDecode(request.body) as Map<String, Object?>,
      ),
      _ => _missing(),
    };
  }

  /// The projects the token's owner has a role in, however they got it.
  http.Response _projects(Map<String, String> query) => FakeGitServer.reply([
    if (int.parse(query['id_after']!) < _projectId &&
        int.parse(query['id_before']!) > _projectId &&
        int.parse(query['min_access_level']!) <= accessLevel)
      {'id': _projectId},
  ]);

  Future<http.Response> _branch(String branch) async {
    final tip = await repo.tip(branch);
    return tip == null
        ? FakeGitServer.reply({'message': '404 Branch Not Found'}, 404)
        : FakeGitServer.reply({
            'name': branch,
            'commit': {'id': tip},
          });
  }

  Future<http.Response> _tree(Map<String, String> query) async {
    final asked = int.parse(query['per_page'] ?? '20');
    final folder = query['path'];
    final files = [
      for (final file in await repo.files(query['ref']!))
        if (folder == null || file.path.startsWith('$folder/')) file,
    ];
    if (folder != null && files.isEmpty) {
      return FakeGitServer.reply({
        'message': '404 invalid revision or path Not Found',
      }, 404);
    }
    final (entries, _) = FakeGitServer.page(
      files,
      int.parse(query['page'] ?? '1'),
      asked < 100 ? asked : 100,
    );
    return FakeGitServer.reply([
      for (final file in entries)
        {
          'id': file.id.hex,
          'path': file.path,
          'type': 'blob',
          'mode': file.mode.toRadixString(8).padLeft(6, '0'),
        },
    ]);
  }

  /// The last commit that touched [path] as of [commit].
  Future<String> _lastChange(String commit, String path) =>
      repo.git(['log', '-1', '--format=%H', commit, '--', path]);

  Future<http.Response> _commit(Map<String, Object?> body) async {
    if (body['branch'] == null) {
      return FakeGitServer.reply({'error': 'branch is missing'}, 400);
    }
    final branch = body['branch']! as String;
    var parent = await repo.tip(branch);
    http.Response refuse(String message) =>
        FakeGitServer.reply({'message': message}, 400);
    if (parent == null && !await repo.isEmpty()) {
      return refuse('You can only create or edit files when on a branch');
    }
    var now = {
      if (parent != null)
        for (final file in await repo.files(parent)) file.path: file.id.hex,
    };
    final blobs = <String, String>{};
    final deletes = <String>[];
    final creates = <String>{};
    final needed = <String>{};
    final moves = <String, String>{};
    for (final item in body['actions']! as List) {
      final action = item as Map<String, Object?>;
      final path = action['file_path']! as String;
      final kind = action['action'];
      final from = action['previous_path'] as String? ?? path;
      if (kind == 'create' || kind == 'move') {
        if (now.containsKey(path)) {
          return refuse('A file with this name already exists');
        }
        creates.add(path);
      }
      if (kind != 'create') {
        if (!now.containsKey(from)) {
          return refuse("A file with this name doesn't exist");
        }
        needed.add(from);
        final seen = action['last_commit_id'] as String?;
        if (seen != null &&
            await _lastChange(seen, from) != await _lastChange(parent!, from)) {
          return refuse(
            'The file has changed since you started editing it: $from',
          );
        }
      }
      if (kind == 'move') {
        if (action['content'] != null) return refuse('not used by the app');
        moves[path] = from;
      } else if (kind == 'delete') {
        deletes.add(path);
      } else {
        blobs[path] = await repo.writeBlob(
          base64.decode(action['content']! as String),
        );
      }
    }
    final meanwhile = onChecked;
    onChecked = null;
    if (meanwhile != null) {
      await meanwhile();
      parent = await repo.tip(branch);
      // Which files exist is checked again as the commit is made; what an
      // updated, moved or deleted one holds is not.
      now = {
        for (final file in await repo.files(parent!)) file.path: file.id.hex,
      };
      if (creates.any(now.containsKey)) {
        return refuse('A file with this name already exists');
      }
      if (!needed.every(now.containsKey)) {
        return refuse("A file with this name doesn't exist");
      }
    }
    // A move keeps what the file holds in the commit it is made on.
    for (final MapEntry(:key, :value) in moves.entries) {
      blobs[key] = now[value]!;
      deletes.add(value);
    }
    final commit = await repo.writeCommit(
      await repo.writeTree(parent, blobs, deletes),
      parent: parent,
      message: body['commit_message']! as String,
      name: body['author_name']! as String,
      email: body['author_email']! as String,
      // Always the token's owner; no field changes it.
      committer: ('Token Owner', ownerEmail),
    );
    await repo.setTip(branch, commit);
    if (losesCommitReply) {
      losesCommitReply = false;
      throw http.ClientException('XMLHttpRequest error.');
    }
    return FakeGitServer.reply({
      'id': commit,
      'parent_ids': [?parent],
    }, 201);
  }
}
