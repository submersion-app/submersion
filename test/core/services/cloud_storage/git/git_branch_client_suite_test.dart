import '../../../../helpers/fake_git_host_api.dart';
import '../../../../helpers/git_bare_repo.dart';
import '../../../../helpers/git_branch_client_suite.dart';
import '../../../../helpers/git_http_backend_server.dart';
import '../../../../helpers/git_test_session.dart';

void main() {
  runGitBranchClientSuite('GitBranchSession', () async {
    final server = await startGitTestServer();
    final dir = await server.createBareRepo('suite');
    return (
      repo: GitBareRepo(dir),
      newClient: ({String branch = gitTestBranch}) =>
          gitTestSession(server.repoUrl('suite'), branch: branch),
    );
  });

  runGitBranchClientSuite('GitApiSession', () async {
    final repo = await GitBareRepo.create();
    return (
      repo: repo,
      newClient: ({String branch = gitTestBranch}) =>
          gitApiTestSession(() async => FakeGitHostApi(repo), branch: branch),
    );
  });
}
