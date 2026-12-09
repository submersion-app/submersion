import 'dart:convert';

import 'package:http/http.dart' as http;

import 'package:submersion/core/util/wall_clock_utc.dart';
import 'package:submersion/features/media/data/immich/immich_settings.dart';

class ImmichAsset {
  const ImmichAsset({
    required this.id,
    required this.takenAt,
    required this.isVideo,
  });

  final String id;

  /// Capture time as the camera's wall clock, stored wall-clock-as-UTC like
  /// dive times.
  final DateTime takenAt;
  final bool isVideo;
}

class ImmichException implements Exception {
  const ImmichException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// A wall-clock window, both ends wall-clock-as-UTC.
typedef ImmichWindow = ({DateTime start, DateTime end});

/// Read-only client for the few Immich endpoints the photo strip needs.
class ImmichApi {
  ImmichApi({required http.Client client, required this.settings})
    : _client = client;

  final http.Client _client;
  final ImmichSettings settings;

  static const _pageSize = 1000;

  /// Immich filters on the UTC instant, dive windows are wall clock. Widening
  /// by the largest UTC offsets covers every time zone; the wall-clock filter
  /// below then keeps only the photos taken inside the window.
  static const _maxZoneOffset = Duration(hours: 14);

  Map<String, String> get headers => {
    'x-api-key': settings.apiKey,
    'Accept': 'application/json',
  };

  Uri _uri(String path) => Uri.parse('${settings.serverUrl}/api$path');

  String thumbnailUrl(String assetId, {bool preview = false}) => _uri(
    '/assets/$assetId/thumbnail?size=${preview ? 'preview' : 'thumbnail'}',
  ).toString();

  /// The signed-in user's name or email; throws when the server or key fail.
  Future<String> userName() async {
    final json =
        await _send(http.Request('GET', _uri('/users/me')))
            as Map<String, Object?>;
    return (json['name'] as String?)?.trim().isNotEmpty == true
        ? json['name']! as String
        : json['email'] as String? ?? '';
  }

  /// The caller's own photos, those of partners shown on their timeline, and
  /// those other users added to albums shared with the caller.
  Future<List<ImmichAsset>> assetsIn(ImmichWindow window) async {
    final byId = <String, ImmichAsset>{
      for (final a in await _search(window)) a.id: a,
    };
    for (final albumId in await _sharedAlbumsOverlapping(window)) {
      for (final a in await _search(window, albumId: albumId)) {
        byId[a.id] = a;
      }
    }
    return byId.values.toList()..sort((a, b) => a.takenAt.compareTo(b.takenAt));
  }

  /// Albums other users shared with the caller whose photos span [window].
  /// Their date range is wall clock, like the window.
  Future<List<String>> _sharedAlbumsOverlapping(ImmichWindow window) async {
    final albums =
        await _send(http.Request('GET', _uri('/albums?isOwned=false')))
            as List<Object?>;
    return [
      for (final album in albums.cast<Map<String, Object?>>())
        if (_overlaps(album, window)) album['id']! as String,
    ];
  }

  bool _overlaps(Map<String, Object?> album, ImmichWindow window) {
    final start = album['startDate'] as String?;
    final end = album['endDate'] as String?;
    if (start == null || end == null) return false;
    final first = parseExternalDateAsWallClockUtc(start);
    final last = parseExternalDateAsWallClockUtc(end);
    return first != null &&
        last != null &&
        !first.isAfter(window.end) &&
        !last.isBefore(window.start);
  }

  /// Whether the server takes the search shape of Immich 3.2 (`filter`,
  /// `orderBy`, `cursor`); older servers only take the flat fields.
  late final Future<bool> _hasFilterSearch = () async {
    final v =
        await _send(http.Request('GET', _uri('/server/version')))
            as Map<String, Object?>;
    final major = v['major']! as int;
    return major > 3 || (major == 3 && (v['minor']! as int) >= 2);
  }();

  /// Pages through the metadata search. With [albumId] the search is not
  /// limited to the caller's own photos.
  Future<List<ImmichAsset>> _search(
    ImmichWindow window, {
    String? albumId,
  }) async {
    final after = window.start.subtract(_maxZoneOffset).toIso8601String();
    final before = window.end.add(_maxZoneOffset).toIso8601String();
    final filterSearch = await _hasFilterSearch;
    final assets = <ImmichAsset>[];
    Object? next = filterSearch ? null : 1;
    do {
      final request = http.Request('POST', _uri('/search/metadata'))
        ..headers['Content-Type'] = 'application/json'
        ..body = jsonEncode(
          filterSearch
              ? {
                  'filter': {
                    'type': {
                      'in': ['IMAGE', 'VIDEO'],
                    },
                    'takenAt': {'gte': after, 'lte': before},
                    if (albumId != null)
                      'albumIds': {
                        'any': [albumId],
                      },
                  },
                  'orderBy': {'field': 'fileCreatedAt', 'direction': 'asc'},
                  'size': _pageSize,
                  'cursor': ?next,
                }
              : {
                  'takenAfter': after,
                  'takenBefore': before,
                  if (albumId != null) 'albumIds': [albumId],
                  'page': next,
                  'size': _pageSize,
                  'order': 'asc',
                },
        );
      final json = await _send(request) as Map<String, Object?>;
      final result = json['assets']! as Map<String, Object?>;
      for (final item in result['items']! as List<Object?>) {
        final asset = _parse(item! as Map<String, Object?>);
        if (asset != null &&
            !asset.takenAt.isBefore(window.start) &&
            !asset.takenAt.isAfter(window.end)) {
          assets.add(asset);
        }
      }
      next = filterSearch
          ? result['nextCursor']
          : switch (result['nextPage']) {
              final String page => int.parse(page),
              _ => null,
            };
    } while (next != null);
    return assets;
  }

  ImmichAsset? _parse(Map<String, Object?> json) {
    final type = json['type'];
    if (type != 'IMAGE' && type != 'VIDEO') return null;
    final raw = json['localDateTime'] as String?;
    final takenAt = raw == null ? null : parseExternalDateAsWallClockUtc(raw);
    if (takenAt == null) return null;
    return ImmichAsset(
      id: json['id']! as String,
      takenAt: takenAt,
      isVideo: type == 'VIDEO',
    );
  }

  Future<Object?> _send(http.Request request) async {
    request.headers.addAll(headers);
    final http.Response response;
    try {
      response = await http.Response.fromStream(await _client.send(request));
    } on Object catch (e) {
      throw ImmichException('Server not reachable: $e');
    }
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw const ImmichException('The server did not accept the API key');
    }
    if (response.statusCode != 200) {
      throw ImmichException('Server answered ${response.statusCode}');
    }
    return jsonDecode(response.body);
  }
}
