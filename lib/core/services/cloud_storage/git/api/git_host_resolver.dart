import 'dart:math';

import 'package:http/http.dart' as http;
import 'package:submersion/core/services/cloud_storage/git/api/git_api_http.dart';
import 'package:submersion/core/services/cloud_storage/git/api/git_api_session.dart';
import 'package:submersion/core/services/cloud_storage/git/api/git_host_api.dart';
import 'package:submersion/core/services/cloud_storage/git/api/git_host_api_support.dart';
import 'package:submersion/core/services/cloud_storage/git/api/gitea_api.dart';
import 'package:submersion/core/services/cloud_storage/git/api/github_api.dart';
import 'package:submersion/core/services/cloud_storage/git/api/gitlab_api.dart';
import 'package:submersion/core/services/cloud_storage/git/git_branch_client.dart';
import 'package:submersion/core/services/cloud_storage/git/git_config.dart';
import 'package:submersion/core/services/cloud_storage/git/git_errors.dart';
import 'package:submersion/core/services/cloud_storage/git/git_remote.dart';
import 'package:submersion/core/services/cloud_storage/http_timeouts.dart';

/// The client a browser syncs [config]'s branch with.
GitBranchClient gitBrowserClient(
  GitConfig config,
  Future<GitCommitIdentity> Function() identity,
) => GitApiSession(
  connect: () => resolveGitHostApi(config.toRemote()),
  branch: config.branch,
  identity: identity,
);

/// The API of the server [remote] is on. A host its address names is not
/// asked, except where a GitLab of the diver's own is: its address does not
/// tell a group from a path the server is under. Any other is asked which
/// server it runs. No question carries the diver's token.
///
/// Throws [GitErrorCode.hostNotInBrowser] for a server Submersion cannot use
/// from a browser, and [GitErrorCode.unreachable] when nothing could be read,
/// which is also how a server that refuses this site's requests looks.
Future<GitHostApi> resolveGitHostApi(
  GitRemote remote, {
  http.Client? client,
}) async {
  final kind = detectGitHost(remote.cloneUrl);
  switch (kind) {
    case GitHostKind.github:
      return GitHubApi(remote, client: client);
    case GitHostKind.gitlab
        when remote.host == 'gitlab.com' || _mostMounts(remote) == 0:
      return GitLabApi(remote, client: client);
    case GitHostKind.giteaLike:
      return GiteaApi(remote, client: client);
    case GitHostKind.bitbucket:
      throw _notInBrowser(remote);
    case GitHostKind.gitlab || GitHostKind.other:
      // The adapter that is chosen keeps it.
      final shared = client ?? TimeoutHttpClient.overSockets();
      try {
        return await _ask(remote, shared, kind);
      } catch (_) {
        shared.close();
        rethrow;
      }
  }
}

GitException _notInBrowser(GitRemote remote) => GitException(
  'This host is not available in a browser. GitHub, GitLab, Gitea and '
  'Forgejo are.',
  code: GitErrorCode.hostNotInBrowser,
  host: remote.host,
);

/// How many segments of [remote]'s address a GitLab can be under at most: a
/// project is always in a group.
int _mostMounts(GitRemote remote) => max(0, gitRepoSegments(remote).length - 2);

Future<GitHostApi> _ask(
  GitRemote remote,
  http.Client client,
  GitHostKind kind,
) async {
  GitException? failure;
  GitException? broken;
  var answers = 0;

  /// Whether the server's version address below [root] answers as such a
  /// server does: with its version, or, to a visitor it wants signed in, with
  /// a refusal in JSON.
  Future<bool> runs(String root) async {
    final rest = GitApiHttp(root: root, token: '', client: client);
    final GitApiReply reply;
    try {
      reply = await rest.send('GET', '/version', auth: false);
    } on GitException catch (e) {
      failure ??= e;
      return false;
    }
    if (reply.status == 429 || reply.status >= 500) {
      broken ??= rest.error(reply);
      return false;
    }
    answers++;
    final Object? body;
    try {
      body = reply.json;
    } on GitException {
      return false;
    }
    if (body is! Map) return false;
    return reply.ok
        ? body['version'] is String
        : reply.status == 401 || reply.status == 403;
  }

  final namesGitLab = kind == GitHostKind.gitlab;
  if (!namesGitLab && await runs(GiteaApi.apiRoot(remote))) {
    return GiteaApi(remote, client: client);
  }
  for (var mount = 0; mount <= _mostMounts(remote); mount++) {
    if (await runs(GitLabApi.apiRoot(remote, mount))) {
      return GitLabApi(remote, mount: mount, client: client);
    }
  }
  if (broken case final error?) throw error;
  if (namesGitLab) return GitLabApi(remote, client: client);
  throw answers == 0 ? failure! : _notInBrowser(remote);
}
