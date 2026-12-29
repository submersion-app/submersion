import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/cloud_storage/git/git_branch_client.dart';
import 'package:submersion/core/services/cloud_storage/git/git_branch_files.dart';
import 'package:submersion/core/services/cloud_storage/git/git_errors.dart';

import '../../../../../helpers/fake_git_host_api.dart';
import '../../../../../helpers/git_bare_repo.dart';
import '../../../../../helpers/git_cli.dart';
import '../../../../../helpers/git_http_backend_server.dart';
import '../../../../../helpers/git_test_session.dart';

Matcher _fails(GitErrorCode code) =>
    throwsA(isA<GitException>().having((e) => e.code, 'code', code));

void main() {
  const path = 'Submersion Sync/a.json';
  GitChange put(String text) => GitChange(puts: {path: gitText(text)});

  group('GitApiSession', () {
    late GitBareRepo repo;
    setUp(() async => repo = await GitBareRepo.create());

    test('a stale tip is retried on the new tip, four times at most', () async {
      final api = FakeGitHostApi(repo);
      final session = gitApiTestSession(() async => api);
      await session.open();
      var peers = 0;
      Future<void> peer() => repo.commitFiles(gitTestBranch, {
        'Submersion Sync/peer${peers++}.json': utf8.encode('p'),
      });

      api.beforeCommit = () async {
        if (peers < 2) await peer();
      };
      await session.commit(put('mine'), messagePrefix: 'Sync');
      expect(session.current!.index.entries.keys, {
        path,
        'Submersion Sync/peer0.json',
        'Submersion Sync/peer1.json',
      });

      api
        ..calls.clear()
        ..beforeCommit = peer;
      await expectLater(
        session.commit(put('again'), messagePrefix: 'Sync'),
        _fails(GitErrorCode.staleTip),
      );
      expect(api.calls.where((c) => c == 'commit'), hasLength(4));
    });

    test('a commit whose reply was lost counts as done', () async {
      final api = FakeGitHostApi(repo);
      final session = gitApiTestSession(() async => api);
      await session.open();
      api
        ..landFirst = true
        ..failNextCommit = GitException('x', code: GitErrorCode.unreachable);
      await session.commit(put('mine'), messagePrefix: 'Sync');
      expect(await repo.commitCount(gitTestBranch), 2);
      expect(utf8.decode(await session.readFile(path)), 'mine');
    });

    test('a commit that never arrived is an error', () async {
      final api = FakeGitHostApi(repo);
      final session = gitApiTestSession(() async => api);
      await session.open();
      api.failNextCommit = GitException('x', code: GitErrorCode.unreachable);
      await expectLater(
        session.commit(put('mine'), messagePrefix: 'Sync'),
        _fails(GitErrorCode.unreachable),
      );
    });

    test('an expired token is not retried', () async {
      final api = FakeGitHostApi(repo);
      final session = gitApiTestSession(() async => api);
      await session.open();
      api
        ..calls.clear()
        ..failNextCommit = GitException('x', code: GitErrorCode.unauthorized);
      await expectLater(
        session.commit(put('mine'), messagePrefix: 'Sync'),
        _fails(GitErrorCode.unauthorized),
      );
      expect(api.calls, ['commit']);
    });

    test('a file refused as too large says how large it was', () async {
      final api = FakeGitHostApi(repo);
      final session = gitApiTestSession(() async => api);
      await session.open();
      api.failNextCommit = GitException('x', code: GitErrorCode.tooLarge);
      await expectLater(
        session.commit(put('12345'), messagePrefix: 'Sync'),
        throwsA(isA<GitException>().having((e) => e.sizeBytes, 'sizeBytes', 5)),
      );
    });

    test('8 MB of random bytes comes back identical', () async {
      final random = Random(7);
      final bytes = Uint8List.fromList(
        List.generate(8 * 1024 * 1024, (_) => random.nextInt(256)),
      );
      final session = gitApiTestSession(() async => FakeGitHostApi(repo));
      await session.commit(
        GitChange(puts: {path: GitPut.bytes(bytes)}),
        messagePrefix: 'Sync',
      );
      final reader = gitApiTestSession(() async => FakeGitHostApi(repo));
      final target = File(joinPath(tempDirForTest('git_api_'), 'out.bin'));
      await reader.readFileTo(path, target);
      expect(await target.readAsBytes(), bytes);
      expect(target.parent.listSync(), hasLength(1));
    });

    test('a damaged reply is never passed on as the file', () async {
      final api = FakeGitHostApi(repo);
      final session = gitApiTestSession(() async => api);
      await session.commit(put('mine'), messagePrefix: 'Sync');
      api.damagedRead = utf8.encode('<html>');
      await expectLater(
        session.readFile(path),
        _fails(GitErrorCode.unexpected),
      );
    });

    test('a new branch beside other content is refused where the host could '
        'only copy a branch', () async {
      final before = await repo.commitFiles('main', {'n': utf8.encode('mine')});
      final copying = gitApiTestSession(
        () async => FakeGitHostApi(repo, canAddUnrelatedBranch: false),
      );
      await expectLater(
        copying.inspect(),
        _fails(GitErrorCode.needsEmptyRepository),
      );
      await expectLater(
        copying.open(),
        _fails(GitErrorCode.needsEmptyRepository),
      );
      expect(await repo.tip(gitTestBranch), isNull);

      final session = gitApiTestSession(() async => FakeGitHostApi(repo));
      expect(await session.inspect(), (
        exists: false,
        willBecomeDefault: false,
      ));
      final created = await session.open();
      expect(await repo.tip('main'), before);
      expect(
        (await repo.files(created.tip.hex)).map((f) => f.path),
        isNot(contains('n')),
      );
    });

    test('a public repository on a host that exposes the committer is never '
        'written', () async {
      final api = FakeGitHostApi(repo, exposesCommitter: true);
      final session = gitApiTestSession(() async => api);
      for (final (public, code) in [
        (true, GitErrorCode.committerExposed),
        (null, GitErrorCode.server),
      ]) {
        api.public = public;
        await expectLater(session.inspect(), _fails(code));
        await expectLater(session.open(), _fails(code));
      }
      expect(await repo.isEmpty(), isTrue);

      api.public = false;
      await session.open();
      api.public = true;
      await expectLater(
        session.commit(put('mine'), messagePrefix: 'Sync'),
        _fails(GitErrorCode.committerExposed),
      );
      expect(await repo.commitCount(gitTestBranch), 1);
    });

    test('a host found too late is closed', () async {
      final api = FakeGitHostApi(repo);
      final session = gitApiTestSession(() async {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        return api;
      });
      final opening = session.open();
      session.close();
      await opening;
      expect(api.closed, isTrue);
    });

    test('a failed look-up of the host is tried again', () async {
      var tries = 0;
      final session = gitApiTestSession(() async {
        if (++tries == 1) {
          throw GitException('x', code: GitErrorCode.unreachable);
        }
        return FakeGitHostApi(repo);
      });
      await expectLater(session.open(), _fails(GitErrorCode.unreachable));
      await session.open();
      expect(tries, 2);
    });

    test('a reset keeps the files and drops the history', () async {
      final session = gitApiTestSession(() async => FakeGitHostApi(repo));
      await session.commit(put('one'), messagePrefix: 'Sync');
      await session.commit(put('two'), messagePrefix: 'Sync');
      expect(await session.resetHistoryIfDue(), isFalse);
      expect(await session.resetHistoryIfDue(force: true), isTrue);
      expect(await repo.commitCount(gitTestBranch), 1);
      final fresh = gitApiTestSession(() async => FakeGitHostApi(repo));
      final snap = await fresh.open();
      expect(snap.meta.deletedBytesSinceReset, 0);
      expect(snap.meta.lastResetAtMs, isNotNull);
      expect(utf8.decode(await fresh.readFile(path)), 'two');
    });

    test(
      'a reset refused on an unmoved branch is a protected branch',
      () async {
        final api = FakeGitHostApi(repo)..refusesReplace = true;
        final session = gitApiTestSession(() async => api);
        await session.commit(put('one'), messagePrefix: 'Sync');
        await session.commit(put('two'), messagePrefix: 'Sync');
        await expectLater(
          session.resetHistoryIfDue(force: true),
          _fails(GitErrorCode.protectedBranch),
        );
        expect(api.calls.where((c) => c == 'replaceHistory'), hasLength(1));
        expect(await repo.commitCount(gitTestBranch), 3);
      },
    );

    test('a reset that keeps losing to other devices gives up, and drops '
        'none of their files', () async {
      var peers = 0;
      final api = FakeGitHostApi(repo);
      api.beforeReplace = () => repo.commitFiles(gitTestBranch, {
        'Submersion Sync/peer${peers++}.json': utf8.encode('p'),
      });
      final session = gitApiTestSession(
        () async => api,
        resetThresholdBytes: 1,
      );
      await session.commit(put('one'), messagePrefix: 'Sync');
      await session.commit(put('two'), messagePrefix: 'Sync');

      expect(await session.resetHistoryIfDue(), isFalse);
      expect(peers, 1, reason: 'a routine reset waits for the next sync');

      await expectLater(
        session.resetHistoryIfDue(force: true),
        _fails(GitErrorCode.staleTip),
      );
      expect(peers, 5);
      expect(session.current!.index.entries.keys, {
        path,
        for (var i = 0; i < 5; i++) 'Submersion Sync/peer$i.json',
      });
    });

    test('a branch deleted on the host is made again', () async {
      final session = gitApiTestSession(() async => FakeGitHostApi(repo));
      await session.commit(put('one'), messagePrefix: 'Sync');
      await repo.git(['update-ref', '-d', 'refs/heads/$gitTestBranch']);
      final snap = await session.refresh();
      expect(snap.index.entries, isEmpty);
      expect(await repo.tip(gitTestBranch), snap.tip.hex);
    });

    test(
      'a download that cannot be put in place leaves nothing behind',
      () async {
        final session = gitApiTestSession(() async => FakeGitHostApi(repo));
        await session.commit(put('one'), messagePrefix: 'Sync');
        final dir = tempDirForTest('git_api_');
        final taken = Directory(joinPath(dir, 'out.bin'))..createSync();
        await expectLater(
          session.readFileTo(path, File(taken.path)),
          throwsA(isA<FileSystemException>()),
        );
        expect(taken.parent.listSync(), hasLength(1));
      },
    );

    test('a forced reset the host cannot do marks the branch once', () async {
      final session = gitApiTestSession(
        () async => FakeGitHostApi(repo, canResetHistory: false),
        resetThresholdBytes: 5000,
      );
      await session.open();
      expect(await session.resetHistoryIfDue(force: true), isFalse);
      expect(await repo.commitCount(gitTestBranch), 1, reason: 'none deleted');

      await session.commit(put('one'), messagePrefix: 'Sync');
      expect(await session.resetHistoryIfDue(), isFalse);
      expect(await repo.commitCount(gitTestBranch), 2, reason: 'not due');

      expect(await session.resetHistoryIfDue(force: true), isFalse);
      expect(session.current!.meta.deletedBytesSinceReset, 5000);
      expect(await session.resetHistoryIfDue(force: true), isFalse);
      expect(await repo.commitCount(gitTestBranch), 3, reason: 'marked once');
    });
  }, skip: skipUnlessGit());

  test('what is sent counts the base64 the APIs take', () {
    final session = gitApiTestSession(() async => throw UnimplementedError());
    for (final size in [0, 1, 3, 4, 1000]) {
      expect(session.bytesToSend(size), base64.encode(Uint8List(size)).length);
    }
  });

  test(
    'the next installed app performs the reset a browser asked for',
    () async {
      final server = await startGitTestServer();
      final repo = GitBareRepo(await server.createBareRepo('sync'));
      final browser = gitApiTestSession(
        () async => FakeGitHostApi(repo, canResetHistory: false),
      );
      await browser.commit(put('secret'), messagePrefix: 'Sync');
      await browser.commit(put('sealed'), messagePrefix: 'Sync');
      await browser.resetHistoryIfDue(force: true);

      final app = gitTestSession(server.repoUrl('sync'));
      final snap = await app.open();
      expect(snap.meta.deletedBytesSinceReset, kGitHistoryResetThresholdBytes);
      expect(await app.resetHistoryIfDue(), isTrue);
      expect(await repo.commitCount(gitTestBranch), 1);
      await browser.refresh();
      expect(utf8.decode(await browser.readFile(path)), 'sealed');
    },
    skip: skipUnlessGit(),
  );
}
