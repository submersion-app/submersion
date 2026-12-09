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

  test('pages through results and keeps only the wall-clock window', () async {
    final bodies = <Map<String, Object?>>[];
    final client = MockClient((request) async {
      expect(request.url.path, '/api/search/metadata');
      expect(request.headers['x-api-key'], 'REPLACE_ME');
      final body = jsonDecode(request.body) as Map<String, Object?>;
      bodies.add(body);
      final page = body['page'];
      return http.Response(
        jsonEncode({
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
        }),
        200,
      );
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
