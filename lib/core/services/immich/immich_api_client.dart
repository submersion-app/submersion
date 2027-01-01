import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'package:submersion/core/services/immich/immich_models.dart';
import 'package:submersion/core/services/logger_service.dart';

/// Why a request to an Immich server failed; the UI words it.
enum ImmichErrorKind {
  /// No answer: wrong address, server down, no network.
  unreachable,

  /// The server refused the API key: 401 for the key itself, 403 for a key
  /// without the permission the request needs. See
  /// [ImmichApiException.statusCode].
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

/// Whether [message], an exception's text as a scan state keeps it, is an
/// [ImmichApiException] saying the server refused the key.
bool immichKeyRejectedMessage(String message) => message.startsWith(
  'ImmichApiException(${ImmichErrorKind.keyRejected.name},',
);

/// Trims [raw] and strips trailing slashes and `/api`, with the scheme and
/// host in lower case and no default port: the account is keyed on this,
/// so one server typed two ways is one account. Null unless it is an http
/// or https URL with a host, and for one carrying a user name or password.
String? normalizeImmichBaseUrl(String raw) {
  var url = raw.trim().replaceAll(RegExp(r'/+$'), '');
  if (url.endsWith('/api')) {
    url = url.substring(0, url.length - 4).replaceAll(RegExp(r'/+$'), '');
  }
  final uri = Uri.tryParse(url);
  if (uri == null || uri.host.isEmpty) return null;
  if (uri.scheme != 'http' && uri.scheme != 'https') return null;
  // The address syncs to every device and shows on screen, and requests
  // never send it as a sign-in: a password in it would only leak.
  if (uri.userInfo.isNotEmpty) return null;
  // The /api paths go after the address: a query or fragment would take
  // them in, and every request would reach the server's home page.
  if (uri.hasQuery || uri.hasFragment) return null;
  return uri.toString();
}

/// Read-only Immich client. The API key travels in the `x-api-key` header
/// and is never logged.
class ImmichApiClient {
  ImmichApiClient(
    this.baseUrl,
    String apiKey, {
    http.Client? client,
    this.responseTimeout = defaultResponseTimeout,
  }) : _client = client ?? http.Client(),
       headers = Map.unmodifiable({'x-api-key': apiKey});

  /// How long a request waits for the server to start answering, and then
  /// for each next part of the answer. A body that keeps arriving takes as
  /// long as it needs (a video's original streams for minutes).
  static const Duration defaultResponseTimeout = Duration(seconds: 30);

  /// Normalized, see [normalizeImmichBaseUrl].
  final String baseUrl;

  /// Auth headers for requests made outside this client (video streaming).
  final Map<String, String> headers;

  final http.Client _client;

  /// See [defaultResponseTimeout]. A server that accepts the connection and
  /// never answers would otherwise hold a scan, and every later scan of the
  /// account waiting behind it, for good.
  final Duration responseTimeout;

  static const _pageSize = 1000;

  /// Ends a search whose server keeps answering with more pages.
  static const _maxPages = 50;

  static final _log = LoggerService.forClass(ImmichApiClient);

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
  ) => _search({
    'takenAfter': after.toUtc().toIso8601String(),
    'takenBefore': before.toUtc().toIso8601String(),
  });

  /// The assets of album [id] whose capture instant lies in [after,
  /// before], whoever added them. Albums no longer list their assets
  /// themselves, so this asks the search, bounded like
  /// [searchByTakenRange] so a large album is not read whole.
  /// [onTruncated] is called when the read stopped at the page limit with
  /// more to come, so the caller can read the range again in parts.
  /// [onPage] is given each page as it arrives, so a caller keeps those
  /// before one that fails.
  Future<List<ImmichAsset>> albumAssets(
    String id, {
    required DateTime after,
    required DateTime before,
    void Function()? onTruncated,
    void Function(List<ImmichAsset> page)? onPage,
  }) => _search(
    {
      'albumIds': [id],
      'takenAfter': after.toUtc().toIso8601String(),
      'takenBefore': before.toUtc().toIso8601String(),
    },
    onTruncated: onTruncated,
    onPage: onPage,
  );

  Future<List<ImmichAsset>> _search(
    Map<String, Object?> filter, {
    void Function()? onTruncated,
    void Function(List<ImmichAsset> page)? onPage,
  }) async {
    final assets = <ImmichAsset>[];
    int? page = 1;
    for (var i = 0; i < _maxPages && page != null; i++) {
      final request = http.Request('POST', _uri('/search/metadata'))
        ..headers['Content-Type'] = 'application/json'
        ..body = jsonEncode({
          ...filter,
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
      final found = items.map(ImmichAsset.fromJson).nonNulls.toList();
      assets.addAll(found);
      onPage?.call(found);
      // Immich sends the next page number as a string, null on the last.
      page = int.tryParse('${result['nextPage']}');
    }
    if (page != null) {
      // The rest is unread: say so, as the scan reports what it found.
      _log.warning(
        'Immich search stopped after $_maxPages pages of $_pageSize assets',
      );
      onTruncated?.call();
    }
    return assets;
  }

  /// One asset with its EXIF, or null when the server no longer has it.
  Future<ImmichAsset?> asset(String id) async {
    try {
      return ImmichAsset.fromJson(await _json(_get(_uri('/assets/$id'))));
    } on ImmichApiException catch (e) {
      if (e.kind == ImmichErrorKind.tooOld) return null;
      rethrow;
    }
  }

  /// Every album the user sees: their own, shared or not, and those shared
  /// with them. For choosing which albums a scan reads.
  Future<List<ImmichAlbum>> allAlbums() async {
    final list = await _json(_get(_uri('/albums')));
    if (list is! List) {
      throw const ImmichApiException(ImmichErrorKind.badAnswer);
    }
    return list.map(ImmichAlbum.fromJson).nonNulls.toList();
  }

  /// The shared albums the user sees: those shared with the user, and
  /// those the user shares (which the caller tells apart by owner).
  Future<List<ImmichAlbum>> albums() async {
    final list = await _json(_get(_uri('/albums', {'shared': 'true'})));
    if (list is! List) {
      throw const ImmichApiException(ImmichErrorKind.badAnswer);
    }
    return list.map(ImmichAlbum.fromJson).nonNulls.toList();
  }

  /// The users who share their library with this one (partner sharing).
  /// Needs `partner.read`.
  Future<List<ImmichPartner>> partners() async {
    final list = await _json(
      _get(_uri('/partners', {'direction': 'shared-with'})),
    );
    if (list is! List) {
      throw const ImmichApiException(ImmichErrorKind.badAnswer);
    }
    return list.map(ImmichPartner.fromJson).nonNulls.toList();
  }

  /// The small thumbnail (about 250 px), or the preview (about 1440 px).
  Future<Uint8List> thumbnail(String id, {bool preview = false}) async =>
      (await _send(
        _get(
          _uri('/assets/$id/thumbnail', {
            'size': preview ? 'preview' : 'thumbnail',
          }),
        ),
      )).bodyBytes;

  /// The original file as uploaded (a HEIC, a RAW, a video), for sharing
  /// and export. Needs `asset.download`.
  Future<Uint8List> original(String id) async =>
      (await _send(_get(_uri('/assets/$id/original')))).bodyBytes;

  /// The original as a stream of bytes, for a file too big to hold in
  /// memory (a video being shared). Needs `asset.download`.
  Future<Stream<List<int>>> originalStream(String id) async =>
      (await _stream(originalUri(id))).bytes;

  /// The video at [playbackUri] as a stream of bytes, with its length and
  /// media type when the server gives them, for a scan that reads its
  /// frames from a file here. Needs only `asset.view`.
  Future<({Stream<List<int>> bytes, int? length, String? type})>
  playbackDownload(String id) => _stream(playbackUri(id));

  Future<({Stream<List<int>> bytes, int? length, String? type})> _stream(
    Uri uri,
  ) async {
    final request = _get(uri)..headers.addAll(headers);
    final http.StreamedResponse response;
    try {
      response = await _client.send(request).timeout(responseTimeout);
    } on Object {
      throw const ImmichApiException(ImmichErrorKind.unreachable);
    }
    final status = response.statusCode;
    final body = _paced(response.stream);
    if (status >= 200 && status < 300) {
      return (
        bytes: body,
        length: response.contentLength,
        type: response.headers['content-type'],
      );
    }
    try {
      await body.drain<void>();
    } on Object {
      // The status already says what went wrong.
    }
    throw _statusError(status);
  }

  /// The video to play, for streaming with [headers]: Immich's encoded
  /// copy when it made one, else the original. Needs only `asset.view`.
  Uri playbackUri(String id) => _uri('/assets/$id/video/playback');

  /// The file that was uploaded, for streaming with [headers]. Needs
  /// `asset.download`.
  Uri originalUri(String id) => _uri('/assets/$id/original');

  /// The connection pool, for a request made outside this client with
  /// [headers].
  http.Client get httpClient => _client;

  /// The asset's page in Immich's web app. Needs no key: the browser signs
  /// in itself.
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
      final streamed = await _client.send(request).timeout(responseTimeout);
      response = await http.Response.fromStream(
        http.StreamedResponse(
          _paced(streamed.stream),
          streamed.statusCode,
          contentLength: streamed.contentLength,
          request: streamed.request,
          headers: streamed.headers,
          isRedirect: streamed.isRedirect,
          persistentConnection: streamed.persistentConnection,
          reasonPhrase: streamed.reasonPhrase,
        ),
      );
    } on Object {
      throw const ImmichApiException(ImmichErrorKind.unreachable);
    }
    final status = response.statusCode;
    if (status >= 200 && status < 300) return response;
    throw _statusError(status);
  }

  /// [body] failing with a `TimeoutException` once no part of it arrives
  /// for [responseTimeout]: a server that sends its headers and then stops
  /// would otherwise hold the read for good.
  Stream<List<int>> _paced(Stream<List<int>> body) =>
      body.timeout(responseTimeout);

  static ImmichApiException _statusError(int status) => switch (status) {
    401 ||
    403 => ImmichApiException(ImmichErrorKind.keyRejected, statusCode: status),
    400 || 404 => const ImmichApiException(ImmichErrorKind.tooOld),
    _ => ImmichApiException(ImmichErrorKind.status, statusCode: status),
  };
}
