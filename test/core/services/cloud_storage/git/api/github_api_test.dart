import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:submersion/core/services/cloud_storage/git/api/github_api.dart';
import 'package:submersion/core/services/cloud_storage/git/git_branch_client.dart';
import 'package:submersion/core/services/cloud_storage/git/git_errors.dart';
import 'package:submersion/core/services/cloud_storage/git/git_remote.dart';

import '../../../../../helpers/fake_git_server.dart';
import '../../../../../helpers/fake_github_server.dart';
import '../../../../../helpers/git_bare_repo.dart';
import '../../../../../helpers/git_cli.dart';
import '../../../../../helpers/git_host_api_suite.dart';
import '../../../../../helpers/git_test_session.dart';

GitHubApi _api(FakeGitHubServer server) => GitHubApi(
  GitRemote(
    cloneUrl: Uri.parse('https://github.com/you/logs.git'),
    username: 'you',
    token: FakeGitServer.token,
  ),
  client: server.client,
);

void main() {
  const path = 'Submersion Sync/a.json';
  GitChange put(String text) => GitChange(puts: {path: gitText(text)});

  runGitHostApiSuite<FakeGitHubServer>(
    'GitHub',
    newServer: FakeGitHubServer.new,
    newApi: _api,
  );

  group('GitHub', () {
    late FakeGitHubServer server;
    setUp(() async => server = FakeGitHubServer(await GitBareRepo.create()));

    test(
      'a branch is added beside other content, sharing none of it',
      () async {
        final main = await server.repo.commitFiles('main', {
          'n.txt': [1],
        });
        final session = gitApiTestSession(() async => _api(server));
        final created = await session.open();
        expect(await server.repo.tip('main'), main);
        expect(await server.repo.commitCount(gitTestBranch), 1);
        expect(created.files.keys, isNot(contains('n.txt')));
      },
    );

    test('a create that fails after the marker carries on from it', () async {
      final session = gitApiTestSession(() async => _api(server));
      // The marker lands through PUT; the first blob after it does not.
      var writes = 0;
      server.onWrite = () {
        if (++writes == 2) server.nextWriteReply = http.Response('busy', 503);
      };
      await session.open();
      server.onWrite = null;
      await session.commit(put('mine'), messagePrefix: 'Sync');
      expect(utf8.decode(await session.readFile(path)), 'mine');
    });

    test('a token without a scope is refused on an empty public repository, '
        'where GitHub only hides the address', () async {
      server
        ..public = true
        ..nextWriteReply = http.Response('{"message": "Not Found"}', 404);
      await expectLater(
        _api(server).checkWriteAccess(),
        failsWithGitCode(GitErrorCode.forbidden),
      );
    });

    test('an empty repository that refuses our branch asks for a first '
        'commit, and gets none from us', () async {
      server.firstFileOnMainOnly = true;
      await expectLater(
        gitApiTestSession(() async => _api(server)).open(),
        failsWithGitCode(GitErrorCode.needsFirstCommit),
      );
      expect(await server.repo.isEmpty(), isTrue);

      // The diver adds a README on the host.
      await server.repo.commitFiles('main', {
        'README.md': [1],
      });
      final session = gitApiTestSession(() async => _api(server));
      await session.commit(put('mine'), messagePrefix: 'Sync');
      expect(utf8.decode(await session.readFile(path)), 'mine');
    });

    test('a reset leaves one commit holding the same files', () async {
      final session = gitApiTestSession(() async => _api(server));
      await session.commit(put('one'), messagePrefix: 'Sync');
      await session.commit(put('two'), messagePrefix: 'Sync');
      expect(await session.resetHistoryIfDue(force: true), isTrue);
      expect(await server.repo.commitCount(gitTestBranch), 1);
      final fresh = gitApiTestSession(() async => _api(server));
      await fresh.open();
      expect(utf8.decode(await fresh.readFile(path)), 'two');
    });

    test('a forced reset is redone on a peer\'s newer commit', () async {
      final session = gitApiTestSession(() async => _api(server));
      await session.commit(put('one'), messagePrefix: 'Sync');
      final peer = gitApiTestSession(() async => _api(server));
      await peer.commit(put('two'), messagePrefix: 'Sync');
      expect(await session.resetHistoryIfDue(force: true), isTrue);
      expect(await server.repo.commitCount(gitTestBranch), 1);
      expect(utf8.decode(await session.readFile(path)), 'two');
    });

    test('a reset a branch rule forbids says so', () async {
      final session = gitApiTestSession(() async => _api(server));
      await session.commit(put('one'), messagePrefix: 'Sync');
      final before = await server.repo.tip(gitTestBranch);
      server.refuseReset = {'message': 'Cannot force-push to this branch'};
      await expectLater(
        session.resetHistoryIfDue(force: true),
        throwsA(
          isA<GitException>()
              .having((e) => e.code, 'code', GitErrorCode.protectedBranch)
              .having((e) => e.serverReason, 'reason', contains('force-push')),
        ),
      );
      expect(await server.repo.tip(gitTestBranch), before);
    });

    test('a limit reported with status 200 is still a limit', () async {
      final session = gitApiTestSession(() async => _api(server));
      await session.commit(put('one'), messagePrefix: 'Sync');
      server.refuseReset = {'type': 'RATE_LIMITED', 'message': 'slow down'};
      await expectLater(
        session.resetHistoryIfDue(force: true),
        failsWithGitCode(GitErrorCode.rateLimited),
      );
    });

    test('a listing that was cut short is refused', () async {
      final session = gitApiTestSession(() async => _api(server));
      await session.open();
      server.truncated = true;
      final fresh = gitApiTestSession(() async => _api(server));
      await expectLater(
        fresh.open(),
        failsWithGitCode(GitErrorCode.unexpected),
      );
    });

    test('a visitor limit falls back to asking with the token', () async {
      final api = _api(server);
      http.Response limited() => http.Response(
        'API rate limit exceeded',
        403,
        headers: {'x-ratelimit-remaining': '0'},
      );
      server.nextReply = limited();
      expect(await api.checkPubliclyReadable(), isFalse);
      server
        ..public = true
        ..nextReply = limited();
      expect(await api.checkPubliclyReadable(), isTrue);
    });
  }, skip: skipUnlessGit());
}
