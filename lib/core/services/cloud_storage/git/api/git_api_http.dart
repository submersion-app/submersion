import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:submersion/core/services/cloud_storage/git/git_errors.dart';
import 'package:submersion/core/services/cloud_storage/http_timeouts.dart';

/// A host's answer. Header names are lowercase.
final class GitApiReply {
  const GitApiReply(this.status, this.headers, this.bytes);

  final int status;
  final Map<String, String> headers;
  final Uint8List bytes;

  bool get ok => status >= 200 && status < 300;
  String get text => utf8.decode(bytes, allowMalformed: true);

  /// The decoded JSON. Throws [GitErrorCode.unexpected] for anything else.
  Object? get json {
    try {
      return jsonDecode(text);
    } on FormatException catch (e) {
      throw GitException(
        'The Git host gave an unexpected reply.',
        code: GitErrorCode.unexpected,
        statusCode: status,
        cause: e,
      );
    }
  }

  /// [json] as an object.
  Map<String, Object?> get object => gitJson(json);
}

/// [value] as a [T], or [GitErrorCode.unexpected] when the host sent
/// something else.
T gitJson<T>(Object? value) => value is T
    ? value
    : throw GitException(
        'The Git host gave an unexpected reply.',
        code: GitErrorCode.unexpected,
      );

/// Sends requests to one host's API with the diver's token.
final class GitApiHttp {
  /// [root] is the address every path is added to. [scheme] goes before the
  /// token in the `Authorization` header.
  GitApiHttp({
    required this.root,
    required String token,
    String scheme = 'Bearer',
    Map<String, String> headers = const {},
    http.Client? client,
  }) : _token = token,
       _scheme = scheme,
       _headers = headers,
       _client = client ?? TimeoutHttpClient.overSockets();

  final String root;
  final String _token;
  final String _scheme;
  final Map<String, String> _headers;
  final http.Client _client;

  String get host => Uri.parse(root).host;

  /// Sends one request and returns whatever came back. [fresh] adds a query
  /// value no cache has seen: hosts let a browser reuse a branch position for
  /// a minute, which would hide another device's commit.
  Future<GitApiReply> send(
    String method,
    String path, {
    Map<String, String> query = const {},
    Object? json,
    String? accept,
    bool auth = true,
    bool fresh = false,
  }) async {
    final asked = {
      ...query,
      if (fresh) '_': '${DateTime.now().microsecondsSinceEpoch}',
    };
    // Built as text: a Uri assembled from parts would encode an already
    // encoded project path again.
    final uri = Uri.parse(
      '${path.startsWith('https://') ? '' : root}$path'
      '${asked.isEmpty ? '' : '?${Uri(queryParameters: asked).query}'}',
    );
    final request = http.Request(method, uri)..headers.addAll(_headers);
    if (auth) request.headers['Authorization'] = '$_scheme $_token';
    if (accept != null) request.headers['Accept'] = accept;
    if (json != null) {
      request
        ..headers['Content-Type'] = 'application/json'
        ..bodyBytes = utf8.encode(jsonEncode(json));
    }
    try {
      final response = await http.Response.fromStream(
        await _client.send(request),
      );
      return GitApiReply(
        response.statusCode,
        response.headers,
        response.bodyBytes,
      );
    } on Object catch (e) {
      // The browser says nothing about why: a blocked request, an untrusted
      // certificate and a host that is down are all a ClientException.
      if (e is SocketException ||
          e is TimeoutException ||
          e is http.ClientException ||
          e is TlsException) {
        throw GitException(
          'Could not reach ${uri.host}.',
          code: GitErrorCode.unreachable,
          host: uri.host,
          cause: e,
        );
      }
      rethrow;
    }
  }

  /// [send], with any refusal thrown as a [GitException].
  Future<GitApiReply> call(
    String method,
    String path, {
    Map<String, String> query = const {},
    Object? json,
    String? accept,
    bool auth = true,
    bool fresh = false,
  }) async {
    final reply = await send(
      method,
      path,
      query: query,
      json: json,
      accept: accept,
      auth: auth,
      fresh: fresh,
    );
    if (!reply.ok) throw error(reply);
    return reply;
  }

  /// What a refused [reply] means, without the token should the host repeat
  /// it.
  GitException error(GitApiReply reply) => gitApiError(
    reply.status,
    reply.headers,
    _token.isEmpty ? reply.text : reply.text.replaceAll(_token, '***'),
    host: host,
  );

  void close() => _client.close();
}

/// What a refusal from a host's API means.
GitException gitApiError(
  int status,
  Map<String, String> headers,
  String body, {
  required String host,
}) {
  // GitHub limits with 403 as well as 429, so the reply's own signals decide.
  final limited =
      status == 429 ||
      status == 403 &&
          (headers.containsKey('retry-after') ||
              headers['x-ratelimit-remaining'] == '0' ||
              body.toLowerCase().contains('rate limit'));
  final (code, message) = switch (status) {
    _ when limited => (
      GitErrorCode.rateLimited,
      'The Git host is limiting requests.',
    ),
    401 => (GitErrorCode.unauthorized, 'The Git host rejected the token.'),
    // 423: Gitea's word for a repository nobody may write, such as a mirror.
    403 ||
    423 => (GitErrorCode.forbidden, 'The token cannot use this repository.'),
    404 => (GitErrorCode.notFound, 'The repository was not found.'),
    413 => (GitErrorCode.tooLarge, 'The Git host refused a file as too large.'),
    >= 500 => (GitErrorCode.server, 'The Git host reported an error.'),
    _ => (GitErrorCode.unexpected, 'The Git host gave an unexpected reply.'),
  };
  final reason = (body.length > 300 ? body.substring(0, 300) : body).trim();
  return GitException(
    message,
    code: code,
    statusCode: status,
    host: host,
    serverReason: reason.isEmpty ? null : reason,
  );
}
