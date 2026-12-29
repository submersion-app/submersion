import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/cloud_storage/git/api/gitlab_api.dart';
import 'package:submersion/core/services/cloud_storage/git/git_branch_client.dart';
import 'package:submersion/core/services/cloud_storage/git/git_errors.dart';
import 'package:submersion/core/services/cloud_storage/git/git_remote.dart';

import '../../../../../helpers/fake_git_server.dart';
import '../../../../../helpers/fake_gitlab_server.dart';
import '../../../../../helpers/git_bare_repo.dart';
import '../../../../../helpers/git_cli.dart';
import '../../../../../helpers/git_host_api_suite.dart';
import '../../../../../helpers/git_test_session.dart';

GitLabApi _api(FakeGitLabServer server) => GitLabApi(
  GitRemote(
    cloneUrl: Uri.parse('https://gitlab.com/group/sub/logs.git'),
    username: 'you',
    token: FakeGitServer.token,
  ),
  client: server.client,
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
  }, skip: skipUnlessGit());
}
