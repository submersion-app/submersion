import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:submersion/core/services/cloud_storage/git/api/git_host_resolver.dart';
import 'package:submersion/core/services/cloud_storage/git/api/gitea_api.dart';
import 'package:submersion/core/services/cloud_storage/git/api/github_api.dart';
import 'package:submersion/core/services/cloud_storage/git/api/gitlab_api.dart';
import 'package:submersion/core/services/cloud_storage/git/git_branch_client.dart';
import 'package:submersion/core/services/cloud_storage/git/git_config.dart';
import 'package:submersion/core/services/cloud_storage/git/git_errors.dart';
import 'package:submersion/core/services/cloud_storage/git/git_remote.dart';

import '../../../../../helpers/git_host_api_suite.dart';

GitRemote _at(String url) =>
    GitRemote(cloneUrl: Uri.parse(url), username: 'you', token: 'secret');

void main() {
  const gitea = '/api/v1/version';
  const gitlab = '/api/v4/version';
  late List<http.Request> requests;
  late Map<String, http.Response> answers;
  late http.Client client;

  setUp(() {
    requests = [];
    answers = {};
    client = MockClient((request) async {
      requests.add(request);
      return answers[request.url.path] ??
          (throw http.ClientException('XMLHttpRequest error.', request.url));
    });
  });

  Future<Object> resolve(String url) =>
      resolveGitHostApi(_at(url), client: client);

  test('a host the address names is not asked', () async {
    expect(await resolve('https://github.com/you/logs.git'), isA<GitHubApi>());
    for (final host in ['gitlab.com', 'gitlab.example.org']) {
      expect(await resolve('https://$host/you/logs.git'), isA<GitLabApi>());
    }
    for (final host in ['codeberg.org', 'git.forgejo.example', 'gitea.com']) {
      expect(await resolve('https://$host/you/logs.git'), isA<GiteaApi>());
    }
    expect(requests, isEmpty);
  });

  test('Bitbucket is refused without a request', () async {
    await expectLater(
      resolve('https://bitbucket.org/you/logs.git'),
      failsWithGitCode(GitErrorCode.hostNotInBrowser),
    );
    expect(requests, isEmpty);
  });

  test("a browser's client finds its host only once it is used", () async {
    final session = gitBrowserClient(
      GitConfig(
        repoUrl: 'https://bitbucket.org/you/logs.git',
        username: 'you',
        token: 'secret',
        branch: 'dives',
      ),
      () async => const GitCommitIdentity(name: 'n', messageLabel: 'n'),
    );
    addTearDown(session.close);
    expect(session.branch, 'dives');
    await expectLater(
      session.open(),
      failsWithGitCode(GitErrorCode.hostNotInBrowser),
    );
  });

  test('another host is asked what it is, never with the token', () async {
    answers = {
      gitea: http.Response('{"message":"404"}', 404),
      gitlab: http.Response('{"message":"401 Unauthorized"}', 401),
    };
    final api = await resolve('https://git.example.org/you/logs.git');
    expect(api, isA<GitLabApi>());
    expect([for (final r in requests) r.url.path], [gitea, gitlab]);
    for (final request in requests) {
      expect(request.headers.keys, isNot(contains('Authorization')));
      expect('${request.url}', isNot(contains('secret')));
    }
  });

  test('a Gitea is recognized, under a path and behind a sign-in', () async {
    answers = {'/git$gitea': http.Response('{"version":"1.2"}', 200)};
    final below = await resolve('https://example.org/git/you/logs.git');
    expect(below, isA<GiteaApi>());

    answers = {gitea: http.Response('{"message":"sign in"}', 403)};
    final closed = await resolve('https://git.example.org/you/logs.git');
    expect(closed, isA<GiteaApi>());
  });

  group('a GitLab under a path', () {
    // What such a server answers a visitor.
    http.Response visitor() =>
        http.Response('{"message":"401 Unauthorized"}', 401);

    test('is found below it, whatever the host is called', () async {
      answers = {
        gitea: http.Response('<html>site</html>', 404),
        '/gitlab$gitea': http.Response('<html>GitLab</html>', 404),
        gitlab: http.Response('<html>site</html>', 404),
        '/gitlab$gitlab': visitor(),
      };
      for (final host in ['example.org', 'gitlab.example.com']) {
        final api = await resolve('https://$host/gitlab/group/logs.git');
        expect(
          (api as GitLabApi).rest.root,
          'https://$host/gitlab/api/v4/projects/group%2Flogs',
        );
      }
    });

    test('is not mistaken for a nested group', () async {
      answers = {gitlab: visitor()};
      final api = await resolve('https://gitlab.example.com/a/b/logs.git');
      expect(
        (api as GitLabApi).rest.root,
        'https://gitlab.example.com/api/v4/projects/a%2Fb%2Flogs',
      );
      expect(requests, hasLength(1));
    });

    test('is found behind a site that is failing', () async {
      answers = {
        gitea: http.Response('<html>site</html>', 404),
        gitlab: http.Response('bad gateway', 502),
        '/gitlab$gitlab': visitor(),
      };
      final api = await resolve('https://example.org/gitlab/group/logs.git');
      expect((api as GitLabApi).rest.root, contains('/gitlab/api/v4/'));
    });

    test('is never looked for on gitlab.com, or when nothing answers as one '
        'on a host with its name', () async {
      final public = await resolve('https://gitlab.com/a/b/logs.git');
      expect((public as GitLabApi).rest.root, contains('a%2Fb%2Flogs'));
      expect(requests, isEmpty);
      final own = await resolve('https://gitlab.example.com/a/b/logs.git');
      expect((own as GitLabApi).rest.root, contains('a%2Fb%2Flogs'));
    });
  });

  test('a host that is neither is not available in a browser', () async {
    answers = {
      gitea: http.Response('<html>login</html>', 200),
      gitlab: http.Response('<html>login</html>', 401),
    };
    await expectLater(
      resolve('https://git.example.org/you/logs.git'),
      failsWithGitCode(GitErrorCode.hostNotInBrowser),
    );
  });

  test('a host nothing could be read from is unreachable, with the '
      "browser's failure", () async {
    await expectLater(
      resolve('https://git.example.org/you/logs.git'),
      throwsA(
        isA<GitException>()
            .having((e) => e.code, 'code', GitErrorCode.unreachable)
            .having((e) => e.cause, 'cause', isA<http.ClientException>()),
      ),
    );
    expect(requests, hasLength(2));
  });

  test('a host that is failing says so instead', () async {
    answers = {gitea: http.Response('bad gateway', 502)};
    await expectLater(
      resolve('https://git.example.org/you/logs.git'),
      failsWithGitCode(GitErrorCode.server),
    );
  });
}
