import 'dart:convert';

import 'package:http/http.dart' as http;

import 'fake_git_server.dart';

/// Gitea's and Forgejo's API for the repository `you/logs`.
class FakeGiteaServer extends FakeGitServer {
  FakeGiteaServer(super.repo, {this.maxPerPage = 50});

  /// The server's own page limit, whatever a caller asks for.
  final int maxPerPage;

  @override
  String get authorization => 'token ${FakeGitServer.token}';

  @override
  Future<http.Response> route(http.Request request) async {
    final segments = request.url.pathSegments;
    final at = segments.indexOf('repos');
    if (at < 0 || segments[at + 1] != 'you' || segments[at + 2] != 'logs') {
      return FakeGitServer.reply({'message': 'Not Found'}, 404);
    }
    final query = request.url.queryParameters;
    return switch (segments.sublist(at + 3)) {
      [] => FakeGitServer.reply({
        'empty': await repo.isEmpty(),
        'private': !public,
        'archived': archived,
        'default_branch': 'main',
        'permissions': {'admin': true, 'push': true, 'pull': true},
      }),
      ['branches', final branch] => await _branch(branch),
      ['git', 'commits', final sha] => FakeGitServer.reply({
        'sha': sha,
        'commit': {
          'committer': {
            'date': (await repo.committedAt(sha)).toIso8601String(),
          },
        },
      }),
      ['git', 'trees', final sha] => await _tree(sha, query),
      ['raw', ...final path] => http.Response.bytes(
        await repo.blob('${query['ref']}:${path.join('/')}'),
        200,
      ),
      ['contents'] when request.method == 'POST' => await _change(
        jsonDecode(request.body) as Map<String, Object?>,
      ),
      _ => FakeGitServer.reply({'message': 'Not Found'}, 404),
    };
  }

  Future<http.Response> _branch(String branch) async {
    final tip = await repo.tip(branch);
    return tip == null
        ? FakeGitServer.reply({'message': "branch doesn't exist"}, 404)
        : FakeGitServer.reply({
            'name': branch,
            'commit': {'id': tip},
          });
  }

  Future<http.Response> _tree(String sha, Map<String, String> query) async {
    final all = await repo.files(sha);
    final asked = int.parse(query['per_page'] ?? '$maxPerPage');
    final number = int.parse(query['page'] ?? '1');
    final (entries, more) = FakeGitServer.page(
      all,
      number,
      asked < maxPerPage ? asked : maxPerPage,
    );
    return FakeGitServer.reply({
      'sha': sha,
      'page': number,
      'total_count': all.length,
      'truncated': more,
      'tree': [
        {
          'path': 'Submersion Sync',
          'mode': '040000',
          'type': 'tree',
          'size': 0,
          'sha': sha,
        },
        for (final file in entries)
          {
            'path': file.path,
            'mode': file.mode.toRadixString(8).padLeft(6, '0'),
            'type': 'blob',
            'size': file.size,
            'sha': file.id.hex,
          },
      ],
    });
  }

  Future<http.Response> _change(Map<String, Object?> body) async {
    final valid = (body['files']! as List).every(
      (file) => const {
        'create',
        'update',
        'delete',
      }.contains((file as Map)['operation']),
    );
    if (!valid) return FakeGitServer.reply({'message': 'operation'}, 422);
    final branch = body['branch']! as String;
    final parent = await repo.tip(branch);
    if (parent == null && !await repo.isEmpty()) {
      return FakeGitServer.reply({'message': "branch doesn't exist"}, 404);
    }
    final now = {
      if (parent != null)
        for (final file in await repo.files(parent)) file.path: file.id.hex,
    };
    final blobs = <String, String>{};
    final deletes = <String>[];
    for (final file in body['files']! as List) {
      final {'operation': String operation, 'path': String path} = file as Map;
      final exists = now.containsKey(path);
      if (operation == 'create' ? exists : !exists) {
        return FakeGitServer.reply({'message': 'file state: $path'}, 422);
      }
      if (exists && file['sha'] != now[path]) {
        return FakeGitServer.reply({
          'message':
              'sha does not match [given: ${file['sha']}, '
              'expected: ${now[path]}]',
        }, 409);
      }
      if (operation == 'delete') {
        deletes.add(path);
      } else {
        blobs[path] = await repo.writeBlob(
          base64.decode(file['content'] as String),
        );
      }
    }
    final {'name': String name, 'email': String email} =
        body['committer']! as Map;
    final commit = await repo.writeCommit(
      await repo.writeTree(parent, blobs, deletes),
      parent: parent,
      message: body['message']! as String,
      name: name,
      email: email,
    );
    await repo.setTip(branch, commit);
    return FakeGitServer.reply({
      'commit': {'sha': commit},
    }, 201);
  }
}
