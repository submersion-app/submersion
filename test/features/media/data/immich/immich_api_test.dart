import 'dart:convert';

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
  http.Response version(int major, int minor) =>
      json({'major': major, 'minor': minor, 'patch': 0});

  test('pages through results and keeps only the wall-clock window', () async {
    final bodies = <Map<String, Object?>>[];
    final client = MockClient((request) async {
      expect(request.headers['x-api-key'], 'REPLACE_ME');
      if (request.url.path == '/api/server/version') return version(2, 5);
      if (request.url.path == '/api/albums') return json([]);
      final body = jsonDecode(request.body) as Map<String, Object?>;
      bodies.add(body);
      final page = body['page'];
      return json({
        'assets': {
          'items': page == 1
              ? [
                  asset('early', '2026-05-01T08:59:00.000Z'),
                  asset('in', '2026-05-01T10:00:00.000Z'),
                ]
              : [
                  asset('video', '2026-05-01T09:30:00.000Z', type: 'VIDEO'),
                  asset('audio', '2026-05-01T09:40:00.000Z', type: 'AUDIO'),
                ],
          'nextPage': page == 1 ? '2' : null,
        },
      });
    });

    final result = await ImmichApi(
      client: client,
      settings: settings,
    ).assetsIn(window);

    expect(result.map((a) => a.id), ['video', 'in']);
    expect(result.first.isVideo, isTrue);
    expect(bodies, hasLength(2));
    expect(bodies.first['takenAfter'], '2026-04-30T19:00:00.000Z');
    expect(bodies.first['takenBefore'], '2026-05-02T01:00:00.000Z');
    expect(bodies.first.containsKey('albumIds'), isFalse);
  });

  test('adds photos from albums shared with the caller that overlap', () async {
    final searchedAlbums = <Object?>[];
    final client = MockClient((request) async {
      if (request.url.path == '/api/server/version') return version(3, 1);
      if (request.url.path == '/api/albums') {
        expect(request.url.queryParameters['isOwned'], 'false');
        return json([
          {
            'id': 'shared',
            'startDate': '2026-05-01T08:00:00.000Z',
            'endDate': '2026-05-03T00:00:00.000Z',
          },
          {
            'id': 'other-trip',
            'startDate': '2026-06-01T00:00:00.000Z',
            'endDate': '2026-06-05T00:00:00.000Z',
          },
          {'id': 'empty'},
        ]);
      }
      final body = jsonDecode(request.body) as Map<String, Object?>;
      searchedAlbums.add(body['albumIds']);
      return json({
        'assets': {
          'items': body['albumIds'] == null
              ? [asset('own', '2026-05-01T10:00:00.000Z')]
              : [
                  asset('own', '2026-05-01T10:00:00.000Z'),
                  asset('buddy', '2026-05-01T09:15:00.000Z'),
                ],
          'nextPage': null,
        },
      });
    });

    final result = await ImmichApi(
      client: client,
      settings: settings,
    ).assetsIn(window);

    expect(result.map((a) => a.id), ['buddy', 'own']);
    expect(searchedAlbums, [
      null,
      ['shared'],
    ]);
  });

  test('Immich 3.2 and later get the filter shape and a cursor', () async {
    final bodies = <Map<String, Object?>>[];
    final client = MockClient((request) async {
      if (request.url.path == '/api/server/version') return version(3, 2);
      if (request.url.path == '/api/albums') {
        return json([
          {
            'id': 'shared',
            'startDate': '2026-05-01T08:00:00.000Z',
            'endDate': '2026-05-01T12:00:00.000Z',
          },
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
    expect((bodies[2]['filter']! as Map)['albumIds'], {
      'any': ['shared'],
    });
  });

  test('a refused key reads as an ImmichException', () async {
    final client = MockClient((_) async => http.Response('', 401));
    expect(
      ImmichApi(client: client, settings: settings).userName(),
      throwsA(isA<ImmichException>()),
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
}
