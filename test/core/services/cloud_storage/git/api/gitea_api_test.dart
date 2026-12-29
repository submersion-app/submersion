import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:submersion/core/services/cloud_storage/git/api/gitea_api.dart';
import 'package:submersion/core/services/cloud_storage/git/git_errors.dart';
import 'package:submersion/core/services/cloud_storage/git/git_object_id.dart';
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

  test(
    'a file list the server cuts short is an error, not fewer files',
    () async {
      final id = GitObjectId.fromHex('1' * 40);
      final api = GiteaApi(
        GitRemote(
          cloneUrl: Uri.parse('https://git.example.org/you/logs.git'),
          username: 'you',
          token: FakeGitServer.token,
        ),
        client: MockClient(
          (request) async => FakeGitServer.reply(
            request.url.path.contains('/git/commits/')
                ? {
                    'commit': {
                      'committer': {'date': '2026-01-01T00:00:00Z'},
                    },
                  }
                : {'tree': <Object>[], 'truncated': true},
          ),
        ),
      );
      addTearDown(api.close);
      await expectLater(
        api.tree(id),
        failsWithGitCode(GitErrorCode.unexpected),
      );
    },
  );

  test('a history reset is refused rather than half done', () async {
    final server = FakeGiteaServer(await GitBareRepo.create());
    expect(_api(server).canResetHistory, isFalse);
  }, skip: skipUnlessGit());
}
