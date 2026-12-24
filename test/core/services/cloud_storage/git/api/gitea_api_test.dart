import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/services/cloud_storage/git/api/gitea_api.dart';
import 'package:submersion/core/services/cloud_storage/git/git_errors.dart';
import 'package:submersion/core/services/cloud_storage/git/git_remote.dart';

import '../../../../../helpers/fake_git_server.dart';
import '../../../../../helpers/fake_gitea_server.dart';
import '../../../../../helpers/git_bare_repo.dart';
import '../../../../../helpers/git_cli.dart';
import '../../../../../helpers/git_host_api_suite.dart';
import '../../../../../helpers/git_test_session.dart';

GiteaApi _api(
  FakeGiteaServer server, [
  String url = 'https://git.example.org/you/logs.git',
]) => GiteaApi(
  GitRemote(
    cloneUrl: Uri.parse(url),
    username: 'you',
    token: FakeGitServer.token,
  ),
  client: server.client,
);

void main() {
  runGitHostApiSuite<FakeGiteaServer>(
    'Gitea',
    newServer: FakeGiteaServer.new,
    newApi: _api,
  );

  test('a server under a path keeps the path', () async {
    final server = FakeGiteaServer(await GitBareRepo.create());
    await _api(server, 'https://example.org/git/you/logs.git').repository();
    expect(
      '${server.requests.single.url}',
      startsWith('https://example.org/git/api/v1/repos/you/logs'),
    );
  }, skip: skipUnlessGit());

  test('a repository with other content is refused, not copied', () async {
    final server = FakeGiteaServer(await GitBareRepo.create());
    await server.repo.commitFiles('main', {
      'notes.txt': [1],
    });
    final session = gitApiTestSession(() async => _api(server));
    await expectLater(
      session.open(),
      failsWithGitCode(GitErrorCode.needsEmptyRepository),
    );
    expect(await server.repo.tip(gitTestBranch), isNull);
  }, skip: skipUnlessGit());

  test('a history reset is refused rather than half done', () async {
    final server = FakeGiteaServer(await GitBareRepo.create());
    expect(_api(server).canResetHistory, isFalse);
  }, skip: skipUnlessGit());
}
