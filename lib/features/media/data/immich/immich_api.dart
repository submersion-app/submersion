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
    final json = await _send(http.Request('GET', _uri('/users/me')));
    return (json['name'] as String?)?.trim().isNotEmpty == true
        ? json['name']! as String
        : json['email'] as String? ?? '';
  }

  Future<List<ImmichAsset>> assetsIn(ImmichWindow window) async {
    final assets = <ImmichAsset>[];
    String? page = '1';
    while (page != null) {
      final request = http.Request('POST', _uri('/search/metadata'))
        ..headers['Content-Type'] = 'application/json'
        ..body = jsonEncode({
          'takenAfter': window.start.subtract(_maxZoneOffset).toIso8601String(),
          'takenBefore': window.end.add(_maxZoneOffset).toIso8601String(),
          'page': int.parse(page),
          'size': _pageSize,
          'order': 'asc',
        });
      final result = (await _send(request))['assets'] as Map<String, Object?>;
      for (final item in result['items']! as List<Object?>) {
        final asset = _parse(item! as Map<String, Object?>);
        if (asset != null &&
            !asset.takenAt.isBefore(window.start) &&
            !asset.takenAt.isAfter(window.end)) {
          assets.add(asset);
        }
      }
      page = result['nextPage'] as String?;
    }
    assets.sort((a, b) => a.takenAt.compareTo(b.takenAt));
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

  Future<Map<String, Object?>> _send(http.Request request) async {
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
    return jsonDecode(response.body) as Map<String, Object?>;
  }
}
