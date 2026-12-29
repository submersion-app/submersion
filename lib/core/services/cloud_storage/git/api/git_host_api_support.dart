import 'package:submersion/core/services/cloud_storage/git/api/git_api_http.dart';
import 'package:submersion/core/services/cloud_storage/git/api/git_host_api.dart';
import 'package:submersion/core/services/cloud_storage/git/git_errors.dart';
import 'package:submersion/core/services/cloud_storage/git/git_index_reconcile.dart';
import 'package:submersion/core/services/cloud_storage/git/git_object_id.dart';
import 'package:submersion/core/services/cloud_storage/git/git_remote.dart';

/// The path of [remote]'s repository, a segment at a time, without `.git`.
List<String> gitRepoSegments(GitRemote remote) {
  final segments = [
    for (final segment in remote.cloneUrl.pathSegments)
      if (segment.isNotEmpty) segment,
  ];
  if (segments.isNotEmpty && segments.last.endsWith('.git')) {
    segments.last = segments.last.substring(0, segments.last.length - 4);
  }
  return segments;
}

/// The object a host names by [hex].
GitObjectId gitHostId(Object? hex) {
  try {
    return GitObjectId.fromHex(gitJson<String>(hex));
  } on FormatException catch (e) {
    throw GitException(
      'The Git host gave an unexpected reply.',
      code: GitErrorCode.unexpected,
      cause: e,
    );
  }
}

/// The files among the [entries] of a host's tree listing, whose blob ids are
/// under [idKey].
List<GitListedFile> gitTreeFiles(
  List<Object?> entries, {
  String idKey = 'sha',
}) {
  final files = <GitListedFile>[];
  for (final entry in entries) {
    final file = gitJson<Map<String, Object?>>(entry);
    if (file['type'] != 'blob') continue;
    files.add((
      path: gitJson<String>(file['path']),
      id: gitHostId(file[idKey]),
      mode: int.parse(gitJson<String>(file['mode']), radix: 8),
      size: file['size'] as int?,
    ));
  }
  return files;
}

/// A request that would write if anything in it were valid.
typedef GitInvalidWrite = ({String method, String path, Object body});

/// What the hosts' APIs have in common.
abstract class GitHostApiBase implements GitHostApi {
  GitHostApiBase(this.rest);

  final GitApiHttp rest;

  @override
  String get host => rest.host;

  @override
  void close() => rest.close();

  /// Asks for the repository the way a stranger would. A host hides a
  /// private one, so any plain refusal means private; an answer that says
  /// neither (a limit, a server error) is thrown.
  @override
  Future<bool> checkPubliclyReadable() async {
    final reply = await rest.send('GET', '', auth: false, fresh: true);
    if (reply.ok) return true;
    final error = rest.error(reply);
    return switch (error.code) {
      GitErrorCode.unauthorized ||
      GitErrorCode.forbidden ||
      GitErrorCode.notFound => false,
      _ => throw error,
    };
  }

  /// A write the host refuses as invalid from a token that may write, and as
  /// forbidden from one that may not.
  GitInvalidWrite get invalidWrite;

  /// Asks twice: a repository's permissions are those of the token's owner,
  /// and a token can be granted less.
  @override
  Future<void> checkWriteAccess() async {
    GitException forbidden([GitException? cause]) => GitException(
      'The token cannot use this repository.',
      code: GitErrorCode.forbidden,
      statusCode: cause?.statusCode,
      host: host,
      serverReason: cause?.serverReason,
    );
    final repo = await repository();
    if (!repo.canPush) throw forbidden();
    final (:method, :path, :body) = invalidWrite;
    final reply = await rest.send(method, path, json: body);
    if (reply.ok) return;
    final error = rest.error(reply);
    switch (error.code) {
      case GitErrorCode.unauthorized || GitErrorCode.rateLimited:
        throw error;
      case GitErrorCode.forbidden:
        throw forbidden(error);
      // A host can hide what a token may not do. In an empty repository the
      // branch itself may be what is missing.
      case GitErrorCode.notFound when !repo.isEmpty:
        throw forbidden(error);
      default:
        return;
    }
  }

  /// Runs [write], calling a refusal `staleTip` when [branch] is no longer at
  /// [expected] (null for a branch that must not exist yet).
  ///
  /// The branch decides, not the reply: hosts word this refusal differently
  /// and use 400, 409 and 422 for it, with the same statuses for mistakes no
  /// retry would mend.
  Future<GitObjectId> staleWhenMoved(
    String branch,
    GitObjectId? expected,
    Future<GitObjectId> Function() write,
  ) async {
    try {
      return await write();
    } on GitException catch (e) {
      final status = e.statusCode;
      if (status == null || status >= 500) rethrow;
      if (e.code == GitErrorCode.unauthorized ||
          e.code == GitErrorCode.rateLimited) {
        rethrow;
      }
      if (await branchTip(branch) == expected) rethrow;
      throw GitException(
        'Another device changed the branch first.',
        code: GitErrorCode.staleTip,
        statusCode: status,
        host: host,
        serverReason: e.serverReason,
        cause: e,
      );
    }
  }
}
