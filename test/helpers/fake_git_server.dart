import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'git_bare_repo.dart';

/// A Git host's REST API over a bare repository, answering in memory. Each
/// host's fake adds its own routes, copying the replies the live check
/// (`scripts/testing/git_host_api_check.py`) saw.
abstract class FakeGitServer {
  FakeGitServer(this.repo);

  static const String token = 's3cret';

  final GitBareRepo repo;
  final List<http.Request> requests = [];

  /// Whether the repository answers a request without a token.
  bool public = false;

  /// Whether the token may only read, whatever role its owner has.
  bool readOnlyToken = false;

  /// Whether the host reports the repository as archived.
  bool archived = false;

  /// Replaces the reply to the next request.
  http.Response? nextReply;

  /// Replaces the reply to the next request that writes.
  http.Response? nextWriteReply;

  /// Runs before each request that writes is answered.
  void Function()? onWrite;

  late final http.Client client = MockClient(_answer);

  /// The `Authorization` value this host expects.
  String get authorization;

  Future<http.Response> route(http.Request request);

  Future<http.Response> _answer(http.Request request) async {
    requests.add(request);
    final canned = nextReply;
    nextReply = null;
    if (canned != null) return canned;
    final sent = request.headers['Authorization'];
    if (sent == null ? !public : sent != authorization) {
      return sent == null
          ? reply({'message': 'Not Found'}, 404)
          : reply({}, 401);
    }
    if (request.method != 'GET') {
      if (readOnlyToken) return reply({'error': 'insufficient_scope'}, 403);
      onWrite?.call();
      final refusal = nextWriteReply;
      nextWriteReply = null;
      if (refusal != null) return refusal;
    }
    return route(request);
  }

  static http.Response reply(Object? json, [int status = 200]) => http.Response(
    jsonEncode(json),
    status,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );

  /// The entries of page [page] of [all], and whether more follow.
  static (List<T>, bool) page<T>(List<T> all, int page, int size) {
    final start = ((page - 1) * size).clamp(0, all.length);
    final end = (start + size).clamp(0, all.length);
    return (all.sublist(start, end), end < all.length);
  }
}
