import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'package:submersion/core/util/wall_clock_utc.dart';
import 'package:submersion/features/media/data/immich/immich_settings.dart';

class ImmichAsset {
  const ImmichAsset({
    required this.id,
    required this.takenAt,
    required this.isVideo,
    this.width,
    this.height,
  });

  final String id;

  /// Capture time as the camera's wall clock, stored wall-clock-as-UTC like
  /// dive times.
  final DateTime takenAt;
  final bool isVideo;

  /// Pixel size as Immich reports it; null when it does not know.
  final int? width;
  final int? height;
}

/// Why a request to the server failed; the UI words it.
enum ImmichError { unreachable, keyRejected, tooOld, badAnswer, status }

class ImmichException implements Exception {
  const ImmichException(this.error, {this.statusCode});

  final ImmichError error;

  /// The HTTP status, for [ImmichError.status].
  final int? statusCode;

  @override
  String toString() => 'ImmichException(${error.name} $statusCode)';
}

/// A wall-clock window, both ends wall-clock-as-UTC.
typedef ImmichWindow = ({DateTime start, DateTime end});

/// Read-only client for the few Immich endpoints Submersion needs.
class ImmichApi {
  ImmichApi({required http.Client client, required this.settings})
    : _client = client,
      headers = Map.unmodifiable({
        'x-api-key': settings.apiKey,
        'Accept': 'application/json',
      });

  final http.Client _client;
  final ImmichSettings settings;
  final Map<String, String> headers;

  static const _pageSize = 1000;

  /// Ends a search whose server keeps answering with more pages.
  static const _maxPages = 50;

  /// Immich filters on the UTC instant, dive windows are wall clock. Widening
  /// by the largest UTC offsets covers every time zone; the wall-clock filter
  /// below then keeps only the photos taken inside the window.
  static const _maxZoneOffset = Duration(hours: 14);

  Uri _uri(String path) => Uri.parse('${settings.serverUrl}/api$path');

  /// The 250 px thumbnail, or with [preview] the ~1440 px preview.
  Uri thumbnailUrl(String assetId, {bool preview = false}) => _uri(
    '/assets/$assetId/thumbnail?size=${preview ? 'preview' : 'thumbnail'}',
  );

  Uri videoUrl(String assetId) => _uri('/assets/$assetId/video/playback');

  /// Whether [uri] is on this server's API, so it takes [headers].
  bool owns(Uri uri) => uri.toString().startsWith('${settings.serverUrl}/api/');

  /// The signed-in user's name or email.
  Future<String> userName() async {
    final json = await _send<Map<String, Object?>>(
      http.Request('GET', _uri('/users/me')),
    );
    final name = json['name'];
    if (name is String && name.trim().isNotEmpty) return name;
    final email = json['email'];
    return email is String ? email : '';
  }

  /// The caller's own photos, those of partners shown on their timeline, and
  /// those anyone added to an album the caller owns or was shared.
  Future<List<ImmichAsset>> assetsIn(ImmichWindow window) async {
    final albumIds = await _albumIds();
    final byId = <String, ImmichAsset>{
      for (final a in await _search(window)) a.id: a,
      if (albumIds.isNotEmpty)
        for (final a in await _search(window, albumIds: albumIds)) a.id: a,
    };
    return byId.values.toList()..sort((a, b) => a.takenAt.compareTo(b.takenAt));
  }

  /// Every album the caller owns or was shared.
  Future<List<String>> _albumIds() async {
    final albums = await _send<List<Object?>>(
      http.Request('GET', _uri('/albums')),
    );
    return [
      for (final album in albums)
        if (album case {'id': final String id}) id,
    ];
  }

  /// Pages through the metadata search (Immich 3.2 and later). With
  /// [albumIds] it returns those albums' photos, whoever added them.
  Future<List<ImmichAsset>> _search(
    ImmichWindow window, {
    List<String>? albumIds,
  }) async {
    final assets = <ImmichAsset>[];
    String? cursor;
    for (var page = 0; page < _maxPages; page++) {
      final request = http.Request('POST', _uri('/search/metadata'))
        ..headers['Content-Type'] = 'application/json'
        ..body = jsonEncode({
          'filter': {
            'type': {
              'in': ['IMAGE', 'VIDEO'],
            },
            'takenAt': {
              'gte': window.start.subtract(_maxZoneOffset).toIso8601String(),
              'lte': window.end.add(_maxZoneOffset).toIso8601String(),
            },
            if (albumIds != null) 'albumIds': {'any': albumIds},
          },
          'orderBy': {'field': 'fileCreatedAt', 'direction': 'asc'},
          'size': _pageSize,
          'cursor': ?cursor,
        });
      final json = await _send<Map<String, Object?>>(request);
      // Older servers drop the unknown `filter` silently and answer with
      // their newest photos, without a cursor field.
      final result = json['assets'];
      if (result is! Map<String, Object?> ||
          !result.containsKey('nextCursor') ||
          result['items'] is! List<Object?>) {
        throw const ImmichException(ImmichError.tooOld);
      }
      for (final item in result['items']! as List<Object?>) {
        final asset = _parse(item);
        if (asset != null &&
            !asset.takenAt.isBefore(window.start) &&
            !asset.takenAt.isAfter(window.end)) {
          assets.add(asset);
        }
      }
      final next = result['nextCursor'];
      if (next is! String || next == cursor) break;
      cursor = next;
    }
    return assets;
  }

  ImmichAsset? _parse(Object? json) {
    if (json case {
      'id': final String id,
      'type': final String type,
      'localDateTime': final String local,
    } when type == 'IMAGE' || type == 'VIDEO') {
      final takenAt = parseExternalDateAsWallClockUtc(local);
      if (takenAt == null) return null;
      return ImmichAsset(
        id: id,
        takenAt: takenAt,
        isVideo: type == 'VIDEO',
        width: (json['width'] as num?)?.toInt(),
        height: (json['height'] as num?)?.toInt(),
      );
    }
    return null;
  }

  /// The photo for species identification: the original when it is a
  /// format the model reads, else the ~1440 px JPEG preview (a HEIC or RAW
  /// original, say).
  Future<Uint8List> identificationImage(String assetId) async {
    final original = await _fetch(
      http.Request('GET', _uri('/assets/$assetId/original'))
        ..headers['Accept'] = '*/*',
    );
    final type = original.headers['content-type']?.split(';').first.trim();
    if (_modelReads.contains(type)) return original.bodyBytes;
    final preview = await _fetch(
      http.Request('GET', thumbnailUrl(assetId, preview: true))
        ..headers['Accept'] = '*/*',
    );
    return preview.bodyBytes;
  }

  static const _modelReads = {'image/jpeg', 'image/png', 'image/webp'};

  /// The decoded answer, which must be a [T].
  Future<T> _send<T>(http.Request request) async {
    final response = await _fetch(request);
    try {
      if (jsonDecode(response.body) case final T json) return json;
    } on FormatException {
      // A login page or another site in front of the server.
    }
    throw const ImmichException(ImmichError.badAnswer);
  }

  /// The answer to [request] when it is 200; headers it sets itself win.
  Future<http.Response> _fetch(http.Request request) async {
    request.headers.addAll({...headers, ...request.headers});
    final http.Response response;
    try {
      response = await http.Response.fromStream(await _client.send(request));
    } on Object {
      throw const ImmichException(ImmichError.unreachable);
    }
    switch (response.statusCode) {
      case 200:
        break;
      case 401 || 403:
        throw const ImmichException(ImmichError.keyRejected);
      case 400:
        throw const ImmichException(ImmichError.tooOld);
      default:
        throw ImmichException(
          ImmichError.status,
          statusCode: response.statusCode,
        );
    }
    return response;
  }
}
