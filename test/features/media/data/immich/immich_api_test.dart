import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:submersion/features/media/data/immich/immich_api.dart';
import 'package:submersion/features/media/data/immich/immich_settings.dart';

void main() {
  const settings = ImmichSettings(
    serverUrl: 'https://photos.example.com',
    apiKey: 'REPLACE_ME',
  );
  final window = (
    start: DateTime.utc(2026, 5, 1, 9),
    end: DateTime.utc(2026, 5, 1, 11),
  );

  Map<String, Object?> asset(
    String id,
    String local, {
    String type = 'IMAGE',
  }) => {'id': id, 'type': type, 'localDateTime': local};

  http.Response json(Object body) => http.Response(jsonEncode(body), 200);

  test('searches by filter and cursor, own photos and shared albums', () async {
    final bodies = <Map<String, Object?>>[];
    final client = MockClient((request) async {
      if (request.url.path == '/api/albums') {
        return json([
          {'id': 'owned'},
          {'id': 'shared'},
        ]);
      }
      final body = jsonDecode(request.body) as Map<String, Object?>;
      bodies.add(body);
      final first = body['cursor'] == null;
      return json({
        'assets': {
          'items': [asset(first ? 'a' : 'b', '2026-05-01T10:00:00.000Z')],
          'nextPage': null,
          'nextCursor': first ? 'c2' : null,
        },
      });
    });

    final result = await ImmichApi(
      client: client,
      settings: settings,
    ).assetsIn(window);

    expect(result.map((a) => a.id).toSet(), {'a', 'b'});
    expect(bodies, hasLength(4));
    final filter = bodies.first['filter']! as Map<String, Object?>;
    expect(filter['takenAt'], {
      'gte': '2026-04-30T19:00:00.000Z',
      'lte': '2026-05-02T01:00:00.000Z',
    });
    expect(filter.containsKey('albumIds'), isFalse);
    expect(bodies.first.containsKey('takenAfter'), isFalse);
    expect(bodies[1]['cursor'], 'c2');
    // Every album, owned or shared, in one search.
    expect((bodies[2]['filter']! as Map)['albumIds'], {
      'any': ['owned', 'shared'],
    });
  });

  test('stops when the server repeats its cursor', () async {
    var searches = 0;
    final client = MockClient((request) async {
      if (request.url.path == '/api/albums') return json([]);
      searches++;
      return json({
        'assets': {'items': [], 'nextCursor': 'same'},
      });
    });

    await ImmichApi(client: client, settings: settings).assetsIn(window);

    expect(searches, 2);
  });

  test('a login page in front of the server reads as badAnswer', () async {
    final client = MockClient(
      (_) async => http.Response('<html>Sign in</html>', 200),
    );
    expect(
      ImmichApi(client: client, settings: settings).userName(),
      throwsA(
        isA<ImmichException>().having(
          (e) => e.error,
          'error',
          ImmichError.badAnswer,
        ),
      ),
    );
  });

  test('a server without the 3.2 search reads as tooOld', () async {
    final client = MockClient((request) async {
      if (request.url.path == '/api/albums') return json([]);
      return json({
        'assets': {'items': [], 'nextPage': null},
      });
    });
    expect(
      ImmichApi(client: client, settings: settings).assetsIn(window),
      throwsA(
        isA<ImmichException>().having(
          (e) => e.error,
          'error',
          ImmichError.tooOld,
        ),
      ),
    );
  });

  test('a refused key reads as an ImmichException', () async {
    final client = MockClient((_) async => http.Response('', 401));
    expect(
      ImmichApi(client: client, settings: settings).userName(),
      throwsA(
        isA<ImmichException>().having(
          (e) => e.error,
          'error',
          ImmichError.keyRejected,
        ),
      ),
    );
  });

  test('normalizeUrl adds a scheme and drops a trailing /api', () {
    expect(
      ImmichSettings.normalizeUrl(' photos.example.com/api/ '),
      'https://photos.example.com',
    );
    expect(
      ImmichSettings.normalizeUrl('http://192.168.1.5:2283/'),
      'http://192.168.1.5:2283',
    );
  });

  group('identificationImage', () {
    final jpeg = Uint8List.fromList([0xFF, 0xD8, 0xFF]);
    final preview = Uint8List.fromList([1, 2, 3]);

    MockClient server(String originalType) => MockClient((request) async {
      expect(request.headers['x-api-key'], 'REPLACE_ME');
      if (request.url.path.endsWith('/original')) {
        return http.Response.bytes(
          jpeg,
          200,
          headers: {'content-type': originalType},
        );
      }
      expect(request.url.queryParameters['size'], 'preview');
      return http.Response.bytes(
        preview,
        200,
        headers: {'content-type': 'image/jpeg'},
      );
    });

    test('is the original when the model reads its format', () async {
      final api = ImmichApi(client: server('image/jpeg'), settings: settings);
      expect(await api.identificationImage('a1'), jpeg);
    });

    test('is the preview for a HEIC or RAW original', () async {
      final api = ImmichApi(client: server('image/heic'), settings: settings);
      expect(await api.identificationImage('a1'), preview);
    });
  });
}
