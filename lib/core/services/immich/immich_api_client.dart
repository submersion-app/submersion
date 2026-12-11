import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'package:submersion/core/services/immich/immich_models.dart';

/// Why a request to an Immich server failed; the UI words it.
enum ImmichErrorKind {
  /// No answer: wrong address, server down, no network.
  unreachable,

  /// The server refused the API key (401 or 403).
  keyRejected,

  /// The server does not know the endpoint (400 or 404): too old a version.
  tooOld,

  /// An answer that is not Immich's JSON, such as a login page in front.
  badAnswer,

  /// Any other HTTP status; see [ImmichApiException.statusCode].
  status,
}

class ImmichApiException implements Exception {
  const ImmichApiException(this.kind, {this.statusCode});

  final ImmichErrorKind kind;
  final int? statusCode;

  @override
  String toString() => 'ImmichApiException(${kind.name}, $statusCode)';
}

/// The server's base URL as the client stores it: trimmed, without trailing
/// slashes or a trailing `/api`. Null unless it is an http or https URL with
/// a host.
String? normalizeImmichBaseUrl(String raw) {
  var url = raw.trim().replaceAll(RegExp(r'/+$'), '');
  if (url.endsWith('/api')) {
    url = url.substring(0, url.length - 4).replaceAll(RegExp(r'/+$'), '');
  }
  final uri = Uri.tryParse(url);
  if (uri == null || uri.host.isEmpty) return null;
  if (uri.scheme != 'http' && uri.scheme != 'https') return null;
  return url;
}

/// Read-only client for the Immich endpoints Submersion needs. The API key
/// travels in the `x-api-key` header and is never logged.
class ImmichApiClient {
  ImmichApiClient(this.baseUrl, String apiKey, {http.Client? client})
    : _client = client ?? http.Client(),
      headers = Map.unmodifiable({'x-api-key': apiKey});

  /// Normalized, see [normalizeImmichBaseUrl].
  final String baseUrl;

  /// Auth headers for requests made outside this client (video streaming).
  final Map<String, String> headers;

  final http.Client _client;

  static const _pageSize = 1000;

  /// Ends a search whose server keeps answering with more pages.
  static const _maxPages = 50;

  Uri _uri(String path, [Map<String, String>? query]) =>
      Uri.parse('$baseUrl/api$path').replace(queryParameters: query);

  /// The user the key belongs to; also the connection test.
  Future<ImmichUser> me() async {
    final user = ImmichUser.fromJson(await _json(_get(_uri('/users/me'))));
    if (user == null) throw const ImmichApiException(ImmichErrorKind.badAnswer);
    return user;
  }

  /// Every asset whose capture instant lies in [after, before]. Immich
  /// filters on the real UTC instant, not on `localDateTime`, so callers
  /// widen the window and filter on [ImmichAsset.takenAt] themselves.
  Future<List<ImmichAsset>> searchByTakenRange(
    DateTime after,
    DateTime before,
  ) async {
    final assets = <ImmichAsset>[];
    final seen = <int>{};
    int? page = 1;
    for (var i = 0; i < _maxPages && page != null; i++) {
      final request = http.Request('POST', _uri('/search/metadata'))
        ..headers['Content-Type'] = 'application/json'
        ..body = jsonEncode({
          'takenAfter': after.toUtc().toIso8601String(),
          'takenBefore': before.toUtc().toIso8601String(),
          'withExif': true,
          'size': _pageSize,
          'page': page,
        });
      final json = await _json(request);
      final result = json is Map ? json['assets'] : null;
      final items = result is Map ? result['items'] : null;
      if (items is! List) {
        throw const ImmichApiException(ImmichErrorKind.badAnswer);
      }
      assets.addAll(items.map(ImmichAsset.fromJson).nonNulls);
      seen.add(page);
      // Immich sends the next page number as a string, null on the last.
      final next = int.tryParse('${result['nextPage']}');
      page = next == null || seen.contains(next) ? null : next;
    }
    return assets;
  }

  /// The albums the user owns plus those shared with the user, each once.
  Future<List<ImmichAlbum>> albums() async {
    final owned = await _json(_get(_uri('/albums')));
    final shared = await _json(_get(_uri('/albums', {'shared': 'true'})));
    final byId = <String, ImmichAlbum>{};
    for (final list in [owned, shared]) {
      if (list is! List) {
        throw const ImmichApiException(ImmichErrorKind.badAnswer);
      }
      for (final album in list.map(ImmichAlbum.fromJson).nonNulls) {
        byId.putIfAbsent(album.id, () => album);
      }
    }
    return byId.values.toList();
  }

  /// The assets in album [id].
  Future<List<ImmichAsset>> albumAssets(String id) async {
    final json = await _json(_get(_uri('/albums/$id')));
    final assets = json is Map ? json['assets'] : null;
    if (assets is! List) {
      throw const ImmichApiException(ImmichErrorKind.badAnswer);
    }
    return assets.map(ImmichAsset.fromJson).nonNulls.toList();
  }

  /// The small thumbnail (about 250 px), or with [preview] the preview
  /// (about 1440 px).
  Future<Uint8List> thumbnail(String id, {bool preview = false}) async =>
      (await _send(
        _get(
          _uri('/assets/$id/thumbnail', {
            'size': preview ? 'preview' : 'thumbnail',
          }),
        ),
      )).bodyBytes;

  /// The original file.
  Future<Uint8List> original(String id) async =>
      (await _send(_get(originalUri(id)))).bodyBytes;

  /// The original file's address, for streaming with [headers].
  Uri originalUri(String id) => _uri('/assets/$id/original');

  /// The asset's page in Immich's web app on the server at [baseUrl]
  /// (normalized). Needs no key: the browser signs in itself.
  static String assetWebUrl(String baseUrl, String assetId) =>
      '$baseUrl/photos/$assetId';

  http.Request _get(Uri uri) => http.Request('GET', uri);

  Future<Object?> _json(http.Request request) async {
    request.headers['Accept'] = 'application/json';
    final response = await _send(request);
    try {
      return jsonDecode(response.body);
    } on FormatException {
      throw const ImmichApiException(ImmichErrorKind.badAnswer);
    }
  }

  Future<http.Response> _send(http.Request request) async {
    request.headers.addAll(headers);
    final http.Response response;
    try {
      response = await http.Response.fromStream(await _client.send(request));
    } on Object {
      throw const ImmichApiException(ImmichErrorKind.unreachable);
    }
    final status = response.statusCode;
    if (status >= 200 && status < 300) return response;
    throw switch (status) {
      401 || 403 => const ImmichApiException(ImmichErrorKind.keyRejected),
      400 || 404 => const ImmichApiException(ImmichErrorKind.tooOld),
      _ => ImmichApiException(ImmichErrorKind.status, statusCode: status),
    };
  }
}
