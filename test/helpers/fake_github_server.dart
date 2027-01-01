import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:submersion/core/services/cloud_storage/git/git_object_id.dart';

import 'fake_git_server.dart';

/// GitHub's API for the repository `you/logs`.
class FakeGitHubServer extends FakeGitServer {
  FakeGitHubServer(super.repo);

  /// Whether listings say they were cut short.
  bool truncated = false;

  /// Whether an empty repository takes a first file only on its default
  /// branch.
  bool firstFileOnMainOnly = false;

  /// What a history reset answers instead of being done.
  Map<String, Object?>? refuseReset;

  @override
  String get authorization => 'Bearer ${FakeGitServer.token}';

  static http.Response _missing() =>
      FakeGitServer.reply({'message': 'Not Found'}, 404);

  @override
  Future<http.Response> route(http.Request request) async {
    if (request.url.host != 'api.github.com') return _missing();
    final body = request.method == 'GET'
        ? const <String, Object?>{}
        : jsonDecode(request.body) as Map<String, Object?>;
    final segments = request.url.pathSegments;
    if (segments case ['graphql']) return _graphql(body);
    if (segments.length < 3 || segments[1] != 'you' || segments[2] != 'logs') {
      return _missing();
    }
    final path = segments.sublist(3);
    // The low-level API does not exist until the first commit does.
    if (path.firstOrNull == 'git' && await repo.isEmpty()) {
      return FakeGitServer.reply({'message': 'Git Repository is empty.'}, 409);
    }
    return switch ((request.method, path)) {
      ('GET', []) => FakeGitServer.reply({
        'node_id': 'NODE',
        'private': !public,
        'archived': archived,
        'default_branch': 'main',
        'permissions': {'admin': true, 'push': true, 'pull': true},
      }),
      ('GET', ['branches']) => FakeGitServer.reply([
        if (!await repo.isEmpty()) {'name': 'main'},
      ]),
      ('PUT', ['contents', ...final file]) => await _putFile(
        file.join('/'),
        body,
      ),
      ('GET', ['git', 'ref', 'heads', ...final branch]) => await _ref(
        branch.join('/'),
      ),
      ('GET', ['git', 'commits', final sha]) => FakeGitServer.reply({
        'sha': sha,
        'tree': {
          'sha': await repo.git(['rev-parse', '$sha^{tree}']),
        },
        'committer': {'date': (await repo.committedAt(sha)).toIso8601String()},
      }),
      ('GET', ['git', 'trees', final sha]) => FakeGitServer.reply({
        'truncated': truncated,
        'tree': [
          {
            'path': 'Submersion Sync',
            'mode': '040000',
            'type': 'tree',
            'sha': sha,
          },
          for (final file in await repo.files(sha))
            {
              'path': file.path,
              'mode': file.mode.toRadixString(8).padLeft(6, '0'),
              'type': 'blob',
              'size': file.size,
              'sha': file.id.hex,
            },
        ],
      }),
      ('GET', ['git', 'blobs', final sha]) =>
        request.headers['Accept'] == 'application/vnd.github.raw+json'
            ? http.Response.bytes(await repo.blob(sha), 200)
            : FakeGitServer.reply({'encoding': 'base64'}),
      ('POST', ['git', 'blobs']) when body['content'] == null =>
        FakeGitServer.reply({'message': "content wasn't supplied"}, 422),
      ('POST', ['git', 'blobs']) => FakeGitServer.reply({
        'sha': await repo.writeBlob(base64.decode(body['content']! as String)),
      }, 201),
      ('POST', ['git', 'trees']) => await _tree(body),
      ('POST', ['git', 'commits']) => await _commit(body),
      ('POST', ['git', 'refs']) => await _createRef(body),
      ('PATCH', ['git', 'refs', 'heads', ...final branch]) => await _moveRef(
        branch.join('/'),
        body,
      ),
      _ => _missing(),
    };
  }

  Future<http.Response> _ref(String branch) async {
    final tip = await repo.tip(branch);
    return tip == null
        ? _missing()
        : FakeGitServer.reply({
            'object': {'type': 'commit', 'sha': tip},
          });
  }

  Future<http.Response> _putFile(String path, Map<String, Object?> body) async {
    final branch = body['branch']! as String;
    if (!await repo.isEmpty()) return _missing();
    if (firstFileOnMainOnly && branch != 'main') {
      return FakeGitServer.reply({'message': 'Branch $branch not found'}, 404);
    }
    final {'name': String name, 'email': String email} =
        body['committer']! as Map;
    final commit = await repo.writeCommit(
      await repo.writeTree(null, {
        path: await repo.writeBlob(base64.decode(body['content']! as String)),
      }),
      message: body['message']! as String,
      name: name,
      email: email,
    );
    await repo.setTip(branch, commit);
    return FakeGitServer.reply({
      'commit': {'sha': commit},
    }, 201);
  }

  Future<http.Response> _tree(Map<String, Object?> body) async {
    final base = body['base_tree'] as String?;
    // As documented: a tree, not the commit that holds it.
    if (base != null && await repo.git(['cat-file', '-t', base]) != 'tree') {
      return FakeGitServer.reply({'message': 'base_tree is not a tree'}, 422);
    }
    final entries = [
      for (final entry in body['tree']! as List) entry as Map<String, Object?>,
    ];
    return FakeGitServer.reply({
      'sha': await repo.writeTree(
        base,
        {
          for (final entry in entries)
            if (entry['sha'] case final String sha)
              entry['path']! as String: sha,
        },
        [
          for (final entry in entries)
            if (entry['sha'] == null) entry['path']! as String,
        ],
      ),
    }, 201);
  }

  Future<http.Response> _commit(Map<String, Object?> body) async {
    final {'name': String name, 'email': String email} =
        body['committer']! as Map;
    return FakeGitServer.reply({
      'sha': await repo.writeCommit(
        body['tree']! as String,
        parent: (body['parents']! as List).firstOrNull as String?,
        message: body['message']! as String,
        name: name,
        email: email,
      ),
    }, 201);
  }

  Future<http.Response> _createRef(Map<String, Object?> body) async {
    final branch = (body['ref']! as String).substring('refs/heads/'.length);
    if (await repo.tip(branch) != null) {
      return FakeGitServer.reply({'message': 'Reference already exists'}, 422);
    }
    await repo.setTip(branch, body['sha']! as String);
    return FakeGitServer.reply({'ref': body['ref']}, 201);
  }

  Future<http.Response> _moveRef(
    String branch,
    Map<String, Object?> body,
  ) async {
    final sha = body['sha']! as String;
    final tip = await repo.tip(branch);
    if (tip == null) return _missing();
    if (body['force'] != true) {
      try {
        await repo.git(['merge-base', '--is-ancestor', tip, sha]);
      } on ProcessException {
        return FakeGitServer.reply({
          'message': 'Update is not a fast forward',
        }, 422);
      }
    }
    await repo.setTip(branch, sha);
    return FakeGitServer.reply({'ref': 'refs/heads/$branch'});
  }

  /// Answers 200 whatever happens, with refusals under `errors`.
  Future<http.Response> _graphql(Map<String, Object?> body) async {
    final refusal = refuseReset;
    if (refusal != null) {
      return FakeGitServer.reply({
        'data': null,
        'errors': [refusal],
      });
    }
    final input = (body['variables']! as Map)['input'] as Map<String, Object?>;
    final update = (input['refUpdates']! as List).single as Map;
    final branch = (update['name'] as String).substring('refs/heads/'.length);
    GitObjectId.fromHex(update['afterOid'] as String);
    if (input['repositoryId'] != 'NODE' ||
        update['force'] != true ||
        await repo.tip(branch) != update['beforeOid']) {
      return FakeGitServer.reply({
        'data': null,
        'errors': [
          {'message': 'The ref is not at the expected position'},
        ],
      });
    }
    await repo.setTip(branch, update['afterOid'] as String);
    return FakeGitServer.reply({
      'data': {
        'updateRefs': {'clientMutationId': null},
      },
    });
  }
}
