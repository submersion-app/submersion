import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/cloud_storage/git/api/git_api_session.dart';
import 'package:submersion/core/services/cloud_storage/git/api/gitlab_api.dart';
import 'package:submersion/core/services/cloud_storage/git/api/git_host_api.dart';
import 'package:submersion/core/services/cloud_storage/git/git_branch_client.dart';
import 'package:submersion/core/services/cloud_storage/git/git_branch_files.dart';
import 'package:submersion/core/services/cloud_storage/git/git_errors.dart';
import 'package:submersion/core/services/cloud_storage/git/git_object_id.dart';
import 'package:submersion/core/services/cloud_storage/git/git_remote.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';

import '../../../../../helpers/fake_git_server.dart';
import '../../../../../helpers/fake_gitlab_server.dart';
import '../../../../../helpers/git_bare_repo.dart';
import '../../../../../helpers/git_cli.dart';
import '../../../../../helpers/git_host_api_suite.dart';
import '../../../../../helpers/git_test_session.dart';
import '../../../../../helpers/global_test_defaults.dart';

GitLabApi _api(FakeGitLabServer server) => GitLabApi(
  GitRemote(
    cloneUrl: Uri.parse('https://gitlab.com/group/sub/logs.git'),
    username: 'you',
    token: FakeGitServer.token,
  ),
  client: server.client,
);

GitHostCommit _deleting(String path, GitObjectId id, GitObjectId tip) =>
    GitHostCommit(
      branch: gitTestBranch,
      parent: tip,
      message: 'Sync',
      author: const GitCommitIdentity(name: 'n', messageLabel: 'n'),
      when: DateTime.utc(2026),
      puts: const {},
      deletes: {path},
      known: {path: id},
    );

void main() {
  runGitHostApiSuite<FakeGitLabServer>(
    'GitLab',
    newServer: FakeGitLabServer.new,
    newApi: _api,
  );

  group('GitLab', () {
    test('a nested project is asked for as one encoded name', () async {
      final server = FakeGitLabServer(await GitBareRepo.create());
      expect((await _api(server).repository()).isEmpty, isTrue);
      expect(
        '${server.requests.single.url}',
        startsWith('https://gitlab.com/api/v4/projects/group%2Fsub%2Flogs'),
      );
    });

    test('a public project is refused, since it would show the '
        "diver's email", () async {
      final server = FakeGitLabServer(await GitBareRepo.create())
        ..public = true;
      final session = gitApiTestSession(() async => _api(server));
      await expectLater(
        session.open(),
        failsWithGitCode(GitErrorCode.committerExposed),
      );
      expect(await server.repo.isEmpty(), isTrue);
    });

    test('a server under a path keeps it out of the project', () async {
      final server = FakeGitLabServer(
        await GitBareRepo.create(),
        accessLevel: 30,
        listsAccess: false,
        mount: '/gitlab',
      );
      final api = GitLabApi(
        GitRemote(
          cloneUrl: Uri.parse(
            'https://git.example.org/gitlab/group/sub/logs.git',
          ),
          username: 'you',
          token: FakeGitServer.token,
        ),
        mount: 1,
        client: server.client,
      );
      await api.checkWriteAccess();
      expect(
        {for (final request in server.requests) request.url.path},
        {
          '/gitlab/api/v4/projects/group%2Fsub%2Flogs',
          '/gitlab/api/v4/projects',
          '/gitlab/api/v4/projects/group%2Fsub%2Flogs/repository/commits',
        },
      );
    });

    test('a project with other content is refused, not copied', () async {
      final server = FakeGitLabServer(await GitBareRepo.create());
      await server.repo.commitFiles('main', {
        'notes.txt': [1],
      });
      final session = gitApiTestSession(() async => _api(server));
      await expectLater(
        session.open(),
        failsWithGitCode(GitErrorCode.needsEmptyRepository),
      );
      expect(await server.repo.tip(gitTestBranch), isNull);
    });

    test('a role below Developer cannot push', () async {
      final repo = await GitBareRepo.create();
      await _api(FakeGitLabServer(repo, accessLevel: 30)).checkWriteAccess();
      await expectLater(
        _api(FakeGitLabServer(repo, accessLevel: 20)).checkWriteAccess(),
        failsWithGitCode(GitErrorCode.forbidden),
      );
    });

    test('a role from a parent or shared group counts', () async {
      final repo = await GitBareRepo.create();
      await _api(
        FakeGitLabServer(repo, accessLevel: 30, listsAccess: false),
      ).checkWriteAccess();
      await expectLater(
        _api(
          FakeGitLabServer(repo, accessLevel: 20, listsAccess: false),
        ).checkWriteAccess(),
        failsWithGitCode(GitErrorCode.forbidden),
      );
    });

    test("a peer's commit that slips in behind GitLab's check is seen at "
        'once', () async {
      const mine = 'Submersion Sync/mine.json';
      const theirs = 'Submersion Sync/theirs.json';
      final server = FakeGitLabServer(await GitBareRepo.create());
      final session = gitApiTestSession(() async => _api(server));
      await session.open();
      server.onChecked = () => server.repo.commitFiles(gitTestBranch, {
        theirs: [1],
      });
      final after = await session.commit(
        GitChange(puts: {mine: gitText('mine')}),
        messagePrefix: 'Sync',
      );
      expect(after.index.entries.keys, {mine, theirs});
      expect(await server.repo.commitCount(gitTestBranch), 3);
      expect((await session.refresh()).index.entries.keys, {mine, theirs});
    });

    group("a peer's commit slipping in behind the check of a delete", () {
      const path = 'Submersion Sync/shared.json';
      late FakeGitLabServer server;
      late GitApiSession session;

      setUp(() async {
        server = FakeGitLabServer(await GitBareRepo.create());
        session = gitApiTestSession(() async => _api(server));
        await session.open();
        await session.commit(
          GitChange(puts: {path: gitText('old')}),
          messagePrefix: 'Sync',
        );
      });

      Future<void> peerWrites(String text, [String to = path]) => server.repo
          .commitFiles(gitTestBranch, {to: utf8.encode(text)})
          .then((_) {});

      Future<GitApiSnapshot> delete({bool seen = true}) => session.commit(
        GitChange(
          deletes: {
            path: seen ? session.current!.index.entries[path]!.blobId : null,
          },
        ),
        messagePrefix: 'Sync',
      );

      Future<List<String>> held() async => [
        for (final file in await server.repo.files(gitTestBranch))
          if (file.path.startsWith('$kGitDeletingFolder/')) file.path,
      ];

      Future<String> onBranch() async =>
          utf8.decode(await server.repo.blob('$gitTestBranch:$path'));

      test('puts back the version the peer wrote', () async {
        server.onChecked = () => peerWrites('new');
        final after = await delete();
        expect(after.index.entries.keys, {path});
        expect(await onBranch(), 'new');
        expect(utf8.decode(await session.readFile(path)), 'new');
      });

      test('leaves a version newer than the one put back', () async {
        server.onChecked = () async {
          await peerWrites('new');
          server.onChecked = () => peerWrites('newest');
        };
        expect((await delete()).index.entries.keys, {path});
        expect(await onBranch(), 'newest');
        expect(await held(), isEmpty);
      });

      test('puts it back although the reply was lost', () async {
        server
          ..onChecked = (() => peerWrites('new'))
          ..losesCommitReply = true;
        await expectLater(delete(), failsWithGitCode(GitErrorCode.unreachable));
        expect((await session.refresh()).index.entries.keys, {path});
        expect(await onBranch(), 'new');
        expect(await held(), isEmpty);
      });

      test('is put right by the next visit when the tab closed', () async {
        server
          ..onChecked = (() => peerWrites('new'))
          ..losesCommitReply = true;
        final id = session.current!.index.entries[path]!.blobId;
        final gone = _api(server);
        await expectLater(
          gone.commit(_deleting(path, id, session.current!.tip)),
          failsWithGitCode(GitErrorCode.unreachable),
        );
        gone.close();
        expect(await held(), hasLength(1));

        // Reading only must not write, so the file waits.
        final before = await server.repo.tip(gitTestBranch);
        ViewOnlyMode.instance.debugActive = true;
        addTearDown(applyGlobalTestDefaults);
        final reader = gitApiTestSession(() async => _api(server));
        expect((await reader.open()).index.entries, isEmpty);
        expect(await server.repo.tip(gitTestBranch), before);
        ViewOnlyMode.instance.debugActive = false;

        final next = gitApiTestSession(() async => _api(server));
        expect((await next.open()).index.entries.keys, {path});
        expect(await onBranch(), 'new');
        expect(await held(), isEmpty);
      });

      test('a delete another visit left halfway is finished', () async {
        server.losesCommitReply = true;
        final id = session.current!.index.entries[path]!.blobId;
        await expectLater(
          _api(server).commit(_deleting(path, id, session.current!.tip)),
          failsWithGitCode(GitErrorCode.unreachable),
        );
        final next = gitApiTestSession(() async => _api(server));
        expect((await next.open()).index.entries, isEmpty);
        expect(await held(), isEmpty);
      });

      test('still deletes a file the peer left alone', () async {
        const other = 'Submersion Sync/other.json';
        server.onChecked = () => peerWrites('x', other);
        expect((await delete()).index.entries.keys, {other});
        expect(await held(), isEmpty);
        expect(
          (await server.repo.files(gitTestBranch)).map((file) => file.path),
          isNot(contains(path)),
        );
      });

      test('still deletes whatever a file holds when asked to', () async {
        server.onChecked = () => peerWrites('new');
        expect((await delete(seen: false)).index.entries, isEmpty);
        expect(
          (await server.repo.files(gitTestBranch)).map((file) => file.path),
          isNot(contains(path)),
        );
      });
    });
  }, skip: skipUnlessGit());
}
