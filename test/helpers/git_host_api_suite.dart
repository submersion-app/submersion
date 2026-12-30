import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:submersion/core/services/cloud_storage/git/api/git_host_api.dart';
import 'package:submersion/core/services/cloud_storage/git/git_branch_client.dart';
import 'package:submersion/core/services/cloud_storage/git/git_branch_files.dart';
import 'package:submersion/core/services/cloud_storage/git/git_errors.dart';

import 'fake_git_server.dart';
import 'git_bare_repo.dart';
import 'git_branch_client_suite.dart';
import 'git_cli.dart';
import 'git_http_backend_server.dart';
import 'git_test_session.dart';

Matcher failsWithGitCode(GitErrorCode code) =>
    throwsA(isA<GitException>().having((e) => e.code, 'code', code));

/// What every [GitHostApi] must do, checked against its fake server.
void runGitHostApiSuite<S extends FakeGitServer>(
  String name, {
  required S Function(GitBareRepo repo) newServer,
  required GitHostApi Function(S server) newApi,
}) {
  final skip = skipUnlessGit();

  runGitBranchClientSuite('$name session', () async {
    final server = newServer(await GitBareRepo.create());
    return (
      repo: server.repo,
      newClient: ({String branch = gitTestBranch}) =>
          gitApiTestSession(() async => newApi(server), branch: branch),
    );
  });

  group('$name API', () {
    const path = 'Submersion Sync/a b.bin';
    final everyByte = Uint8List.fromList(List.generate(256, (i) => i));
    final change = GitChange(puts: {path: GitPut.bytes(everyByte)});

    test('an installed app reads what a browser wrote, and back', () async {
      final backend = await startGitTestServer();
      final server = newServer(
        GitBareRepo(await backend.createBareRepo('logs')),
      );
      final browser = gitApiTestSession(() async => newApi(server));
      final wrote = await browser.commit(change, messagePrefix: 'Sync');

      final app = gitTestSession(backend.repoUrl('logs'));
      final read = await app.open();
      expect(read.tip, wrote.tip);
      expect(read.index.encode(), wrote.index.encode());
      expect(await app.readFile(path), everyByte);

      await app.commit(
        GitChange(puts: {'Submersion Sync/app.json': gitText('app')}),
        messagePrefix: 'Sync',
      );
      final back = await browser.refresh();
      expect(back.tip, app.current!.tip);
      expect(back.index.encode(), app.current!.index.encode());
      expect(await browser.readFile(path), everyByte);
      expect(
        utf8.decode(await browser.readFile('Submersion Sync/app.json')),
        'app',
      );
    });

    test('commits carry only the identity Submersion gives them', () async {
      final server = newServer(await GitBareRepo.create());
      final session = gitApiTestSession(() async => newApi(server));
      await session.commit(change, messagePrefix: 'Sync');
      final who = newApi(server).exposesCommitter
          ? '%an %ae'
          : '%an %ae%n%cn %ce';
      final names = await server.repo.git([
        'log',
        '--format=$who',
        gitTestBranch,
      ]);
      expect(names.split('\n').toSet(), {
        'Submersion 1234abcd $kGitCommitEmail',
      });
    });

    test('a peer that commits first makes the commit stale', () async {
      final server = newServer(await GitBareRepo.create());
      final session = gitApiTestSession(() async => newApi(server));
      final open = await session.open();
      final api = newApi(server);
      final peer = gitApiTestSession(() async => newApi(server));
      await peer.commit(change, messagePrefix: 'Sync');
      final tip = await server.repo.tip(gitTestBranch);
      await expectLater(
        api.commit(
          GitHostCommit(
            branch: gitTestBranch,
            parent: open.tip,
            message: 'late',
            author: const GitCommitIdentity(name: 'n', messageLabel: 'n'),
            when: DateTime.utc(2026),
            puts: {kGitIndexPath: utf8.encode('late')},
            known: {kGitIndexPath: open.files[kGitIndexPath]!.id},
          ),
        ),
        failsWithGitCode(GitErrorCode.staleTip),
      );
      expect(await server.repo.tip(gitTestBranch), tip);
    });

    test('a refusal with no peer to blame is not called stale', () async {
      final server = newServer(await GitBareRepo.create());
      final session = gitApiTestSession(() async => newApi(server));
      await session.open();
      server.nextWriteReply = http.Response('no writing here', 403);
      await expectLater(
        session.commit(change, messagePrefix: 'Sync'),
        failsWithGitCode(GitErrorCode.forbidden),
      );
    });

    test('a token that may only read is refused, and nothing is written by '
        'the check', () async {
      final server = newServer(await GitBareRepo.create());
      await newApi(server).checkWriteAccess();
      expect(await server.repo.isEmpty(), isTrue);
      final session = gitApiTestSession(() async => newApi(server));
      final tip = (await session.open()).tip;
      await newApi(server).checkWriteAccess();
      expect(await server.repo.tip(gitTestBranch), tip.hex);

      server.readOnlyToken = true;
      await expectLater(
        newApi(server).checkWriteAccess(),
        failsWithGitCode(GitErrorCode.forbidden),
      );
    });

    test('the check passes on nothing but the refusal it asked for', () async {
      final server = newServer(await GitBareRepo.create());
      for (final (status, code) in [
        (500, GitErrorCode.server),
        (503, GitErrorCode.server),
        // Not a refusal at all, or not one of an invalid request.
        (200, GitErrorCode.unexpected),
        (302, GitErrorCode.unexpected),
        (405, GitErrorCode.unexpected),
      ]) {
        server.nextWriteReply = http.Response('no answer', status);
        await expectLater(
          newApi(server).checkWriteAccess(),
          failsWithGitCode(code),
          reason: '$status',
        );
      }
    });

    test('an archived repository is refused, saying so', () async {
      final server = newServer(await GitBareRepo.create())..archived = true;
      await expectLater(
        newApi(server).checkWriteAccess(),
        throwsA(
          isA<GitException>()
              .having((e) => e.code, 'code', GitErrorCode.forbidden)
              .having((e) => e.serverReason, 'reason', contains('archived')),
        ),
      );
    });

    test(
      'a server error while a peer moved the branch is tried again',
      () async {
        final server = newServer(await GitBareRepo.create());
        final session = gitApiTestSession(() async => newApi(server));
        await session.open();
        final peer = gitApiTestSession(() async => newApi(server));
        await peer.commit(
          GitChange(puts: {'Submersion Sync/peer.json': gitText('peer')}),
          messagePrefix: 'Sync',
        );
        // As Gitea answers a push that lost the race.
        server.nextWriteReply = http.Response('PushOutOfDate', 500);
        final after = await session.commit(change, messagePrefix: 'Sync');
        expect(after.index.entries.keys, {path, 'Submersion Sync/peer.json'});
      },
    );

    test('a long listing is read to the end', () async {
      final server = newServer(await GitBareRepo.create());
      final session = gitApiTestSession(() async => newApi(server));
      await session.commit(
        GitChange(
          puts: {
            for (var i = 0; i < 250; i++)
              'Submersion Sync/$i.json': gitText('$i'),
          },
        ),
        messagePrefix: 'Sync',
      );
      final fresh = gitApiTestSession(() async => newApi(server));
      expect((await fresh.open()).index.entries, hasLength(250));
    });

    test('the token travels in one header and nowhere else', () async {
      final server = newServer(await GitBareRepo.create());
      final session = gitApiTestSession(() async => newApi(server));
      await session.checkPushAccess();
      await session.commit(change, messagePrefix: 'Sync');
      await session.readFile(path);
      expect(server.requests, isNotEmpty);
      for (final request in server.requests) {
        expect('${request.url}', isNot(contains(FakeGitServer.token)));
        expect(request.body, isNot(contains(FakeGitServer.token)));
      }
    });

    test('who can read the repository is asked without the token', () async {
      final server = newServer(await GitBareRepo.create());
      final api = newApi(server);
      expect(await api.checkPubliclyReadable(), isFalse);
      server.public = true;
      expect(await api.checkPubliclyReadable(), isTrue);
      for (final request in server.requests) {
        expect(request.headers.keys, isNot(contains('Authorization')));
      }
      server.nextReply = http.Response('busy', 503);
      await expectLater(
        api.checkPubliclyReadable(),
        failsWithGitCode(GitErrorCode.server),
      );
    });

    test('a branch position is never read from a cache', () async {
      final server = newServer(await GitBareRepo.create());
      final api = newApi(server);
      await api.branchTip(gitTestBranch);
      await Future<void>.delayed(const Duration(milliseconds: 2));
      await api.branchTip(gitTestBranch);
      final urls = server.requests.map((r) => r.url);
      expect(urls.toSet(), hasLength(urls.length));
      expect(urls.length, greaterThan(1));
    });
  }, skip: skip);
}
