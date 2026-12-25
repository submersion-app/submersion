import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:submersion/core/services/immich/immich_api_client.dart';
import 'package:submersion/core/services/immich/immich_models.dart';

void main() {
  const baseUrl = 'https://photos.example.com';
  const apiKey = 'REPLACE_ME';

  http.Response json(Object body) => http.Response(jsonEncode(body), 200);

  Map<String, Object?> asset(String id, {String type = 'IMAGE'}) => {
    'id': id,
    'type': type,
    'originalFileName': '$id.jpg',
    'localDateTime': '2026-05-01T10:00:00.000Z',
  };

  ImmichApiClient client(MockClientHandler handler) =>
      ImmichApiClient(baseUrl, apiKey, client: MockClient(handler));

  Matcher throwsKind(ImmichErrorKind kind) =>
      throwsA(isA<ImmichApiException>().having((e) => e.kind, 'kind', kind));

  group('me', () {
    test('sends the key in x-api-key and reads the user', () async {
      late http.Request sent;
      final user = await client((request) async {
        sent = request;
        return json({'id': 'u1', 'name': 'Ada', 'email': 'ada@example.com'});
      }).me();

      expect(sent.method, 'GET');
      expect(sent.url.toString(), '$baseUrl/api/users/me');
      expect(sent.headers['x-api-key'], apiKey);
      expect(user.id, 'u1');
      expect(user.displayName, 'Ada');
    });

    test('falls back to the email when the name is blank', () async {
      final user = await client(
        (_) async => json({'id': 'u1', 'name': ' ', 'email': 'a@example.com'}),
      ).me();
      expect(user.displayName, 'a@example.com');
    });
  });

  group('searchByTakenRange', () {
    test('pages through nextPage and sends the range', () async {
      final bodies = <Map<String, Object?>>[];
      final assets = await client((request) async {
        final body = jsonDecode(request.body) as Map<String, Object?>;
        bodies.add(body);
        final page = body['page'];
        return json({
          'assets': {
            'items': [asset('a$page')],
            'nextPage': page == 1 ? '2' : null,
          },
        });
      }).searchByTakenRange(DateTime.utc(2026, 5, 1), DateTime.utc(2026, 5, 2));

      expect(assets.map((a) => a.id), ['a1', 'a2']);
      expect(bodies, hasLength(2));
      expect(bodies.first, {
        'takenAfter': '2026-05-01T00:00:00.000Z',
        'takenBefore': '2026-05-02T00:00:00.000Z',
        'withExif': true,
        'size': 1000,
        'page': 1,
      });
      expect(bodies.last['page'], 2);
    });

    test('stops after 50 pages', () async {
      var calls = 0;
      await client((_) async {
        calls++;
        return json({
          'assets': {'items': [], 'nextPage': '${calls + 1}'},
        });
      }).searchByTakenRange(DateTime.utc(2026), DateTime.utc(2027));

      expect(calls, 50);
    });

    test('drops assets of other types', () async {
      final assets = await client(
        (_) async => json({
          'assets': {
            'items': [asset('photo'), asset('sound', type: 'AUDIO')],
            'nextPage': null,
          },
        }),
      ).searchByTakenRange(DateTime.utc(2026), DateTime.utc(2027));

      expect(assets.map((a) => a.id), ['photo']);
    });
  });

  test('albums reads the albums shared with the user', () async {
    final queries = <String>[];
    final albums = await client((request) async {
      queries.add(request.url.query);
      return json([
        {'id': 'b', 'albumName': 'Both', 'ownerId': 'u1'},
        {'id': 'c', 'albumName': 'Club', 'ownerId': 'u2'},
      ]);
    }).albums();

    expect(queries, ['shared=true']);
    expect(albums.map((a) => (a.id, a.ownerId)), [('b', 'u1'), ('c', 'u2')]);
  });

  test('albumAssets searches by album, since albums list none', () async {
    final assets =
        await client((request) async {
          expect(request.method, 'POST');
          expect(request.url.path, '/api/search/metadata');
          final body = jsonDecode(request.body) as Map<String, Object?>;
          expect(body['albumIds'], ['x1']);
          expect(body['takenAfter'], '2026-07-01T00:00:00.000Z');
          expect(body['takenBefore'], '2026-07-02T00:00:00.000Z');
          return json({
            'assets': {
              'items': [asset('a'), asset('v', type: 'VIDEO')],
              'nextPage': null,
            },
          });
        }).albumAssets(
          'x1',
          after: DateTime.utc(2026, 7, 1),
          before: DateTime.utc(2026, 7, 2),
        );

    expect(assets.map((a) => (a.id, a.isVideo)), [('a', false), ('v', true)]);
  });

  test('allAlbums lists every album, without the shared filter', () async {
    final queries = <String>[];
    final albums = await client((request) async {
      expect(request.url.path, '/api/albums');
      queries.add(request.url.query);
      return json([
        {'id': 'a', 'albumName': 'Mine', 'ownerId': 'u1'},
        {'id': 'b', 'ownerId': 'u2'},
      ]);
    }).allAlbums();

    expect(queries, ['']);
    expect(albums.map((a) => (a.id, a.name)), [('a', 'Mine'), ('b', '')]);
  });

  test('asset reads one asset, null when the server has none', () async {
    final api = client((request) async {
      expect(request.method, 'GET');
      return request.url.path == '/api/assets/v1'
          ? json(asset('v1', type: 'VIDEO'))
          : http.Response('', 400);
    });

    expect((await api.asset('v1'))!.isVideo, isTrue);
    expect(await api.asset('gone'), isNull);
  });

  test('asset lets a rejected key through', () async {
    final api = client((_) async => http.Response('', 401));

    await expectLater(
      api.asset('v1'),
      throwsA(
        isA<ImmichApiException>().having(
          (e) => e.kind,
          'kind',
          ImmichErrorKind.keyRejected,
        ),
      ),
    );
  });

  test('original reads the file as uploaded', () async {
    final bytes = await client((request) async {
      expect(request.url.path, '/api/assets/x1/original');
      expect(request.headers['x-api-key'], isNotEmpty);
      return http.Response.bytes([1, 2, 3], 200);
    }).original('x1');

    expect(bytes, [1, 2, 3]);
  });

  group('originalStream', () {
    test('streams the file as uploaded, with the key', () async {
      late http.Request sent;
      final stream = await client((request) async {
        sent = request;
        return http.Response.bytes([1, 2, 3], 200);
      }).originalStream('v1');

      expect(await stream.expand((chunk) => chunk).toList(), [1, 2, 3]);
      expect(sent.url.toString(), '$baseUrl/api/assets/v1/original');
      expect(sent.headers['x-api-key'], apiKey);
    });

    test('a key without asset.download reads as keyRejected', () async {
      expect(
        client((_) async => http.Response('', 403)).originalStream('v1'),
        throwsKind(ImmichErrorKind.keyRejected),
      );
    });
  });

  test('originalDownload streams the uploaded file with its length, for a '
      'scan of the original (issue #6158)', () async {
    late http.Request sent;
    final api = client((request) async {
      sent = request;
      return http.Response.bytes([1, 2, 3], 200);
    });
    final download = await api.originalDownload('v1');

    expect(await download.bytes.expand((chunk) => chunk).toList(), [1, 2, 3]);
    expect(download.length, 3);
    expect(sent.url, api.originalUri('v1'));
    expect(sent.url.toString(), '$baseUrl/api/assets/v1/original');
    expect(sent.headers['x-api-key'], apiKey);
  });

  group('playbackDownload', () {
    test('streams the playback copy with its length and type, for the '
        'scan\'s progress and file name', () async {
      late http.Request sent;
      final download = await client((request) async {
        sent = request;
        return http.Response.bytes(
          [1, 2, 3, 4],
          200,
          headers: {'content-type': 'video/mp4'},
        );
      }).playbackDownload('v1');

      expect(await download.bytes.expand((chunk) => chunk).toList(), [
        1,
        2,
        3,
        4,
      ]);
      expect(download.length, 4);
      expect(download.type, 'video/mp4');
      expect(sent.url.toString(), '$baseUrl/api/assets/v1/video/playback');
      expect(sent.headers['x-api-key'], apiKey);
    });

    test('a refused key reads as keyRejected, as for the other calls', () {
      expect(
        client((_) async => http.Response('', 401)).playbackDownload('v1'),
        throwsKind(ImmichErrorKind.keyRejected),
      );
    });
  });

  test('partners lists who shares their library with the user', () async {
    late Uri sent;
    final partners = await client((request) async {
      sent = request.url;
      return json([
        {
          'id': 'p1',
          'name': 'Ana',
          'email': 'ana@example.com',
          'inTimeline': true,
        },
        {
          'id': 'p2',
          'name': '',
          'email': 'ben@example.com',
          'inTimeline': false,
        },
        {'name': 'no id'},
      ]);
    }).partners();

    expect(sent.path, '/api/partners');
    expect(sent.queryParameters['direction'], 'shared-with');
    expect(
      [for (final p in partners) (p.id, p.name, p.inTimeline)],
      [('p1', 'Ana', true), ('p2', 'ben@example.com', false)],
    );
  });

  test('thumbnails return bytes from their endpoint', () async {
    final urls = <String>[];
    final api = client((request) async {
      urls.add(request.url.toString());
      expect(request.headers['x-api-key'], apiKey);
      return http.Response.bytes([1, 2, 3], 200);
    });

    expect(await api.thumbnail('a'), [1, 2, 3]);
    expect(await api.thumbnail('a', preview: true), [1, 2, 3]);
    expect(urls, [
      '$baseUrl/api/assets/a/thumbnail?size=thumbnail',
      '$baseUrl/api/assets/a/thumbnail?size=preview',
    ]);
    expect(
      api.playbackUri('a').toString(),
      '$baseUrl/api/assets/a/video/playback',
    );
    expect(api.headers, {'x-api-key': apiKey});
  });

  group('errors', () {
    test('401 and 403 read as keyRejected', () async {
      for (final status in [401, 403]) {
        expect(
          client((_) async => http.Response('', status)).me(),
          throwsKind(ImmichErrorKind.keyRejected),
        );
      }
    });

    test('400 and 404 read as tooOld', () async {
      for (final status in [400, 404]) {
        expect(
          client((_) async => http.Response('', status)).me(),
          throwsKind(ImmichErrorKind.tooOld),
        );
      }
    });

    test('another status keeps its code', () async {
      expect(
        client((_) async => http.Response('', 502)).me(),
        throwsA(
          isA<ImmichApiException>()
              .having((e) => e.kind, 'kind', ImmichErrorKind.status)
              .having((e) => e.statusCode, 'statusCode', 502),
        ),
      );
    });

    test('a login page in front of the server reads as badAnswer', () async {
      expect(
        client((_) async => http.Response('<html>Sign in</html>', 200)).me(),
        throwsKind(ImmichErrorKind.badAnswer),
      );
    });

    test('no connection reads as unreachable', () async {
      expect(
        client((_) async => throw http.ClientException('refused')).me(),
        throwsKind(ImmichErrorKind.unreachable),
      );
    });
  });

  group('ImmichAsset.fromJson', () {
    test('a field of an unexpected type reads as missing, never throws', () {
      final a = ImmichAsset.fromJson({
        'id': 'p1',
        'type': 'IMAGE',
        'originalFileName': 7,
        'ownerId': 3,
        'localDateTime': '2026-05-01T10:00:00.000Z',
        'exifInfo': {
          'exifImageWidth': '4032',
          'latitude': '27.9',
          'longitude': true,
        },
      })!;

      expect(a.originalFileName, '');
      expect(a.ownerId, isNull);
      expect(a.width, isNull);
      expect(a.latitude, isNull);
      expect(a.longitude, isNull);
      expect(ImmichUser.fromJson({'id': 'u1', 'name': 5})!.name, '');
      expect(
        ImmichAlbum.fromJson({'id': 'al1', 'albumName': 1, 'ownerId': 2}),
        isA<ImmichAlbum>()
            .having((a) => a.name, 'name', '')
            .having((a) => a.ownerId, 'ownerId', isNull),
      );
    });

    test('reads localDateTime as wall clock and the exif details', () {
      final a = ImmichAsset.fromJson({
        'id': 'v1',
        'type': 'VIDEO',
        'originalFileName': 'GOPR0001.MP4',
        'fileCreatedAt': '2026-05-01T08:00:00.000Z',
        'localDateTime': '2026-05-01T10:00:00.000Z',
        'duration': '0:01:02.500000',
        'exifInfo': {
          'exifImageWidth': 3840,
          'exifImageHeight': 2160,
          'latitude': 27.9,
          'longitude': 34.3,
        },
      })!;

      expect(a.takenAt, DateTime.utc(2026, 5, 1, 10));
      expect(a.isVideo, isTrue);
      expect(a.originalFileName, 'GOPR0001.MP4');
      expect((a.width, a.height), (3840, 2160));
      expect((a.latitude, a.longitude), (27.9, 34.3));
      expect(
        a.duration,
        const Duration(minutes: 1, seconds: 2, milliseconds: 500),
      );
    });

    test('a photo turned a quarter keeps the size it shows at', () {
      ImmichAsset asset(Object? orientation) => ImmichAsset.fromJson({
        'id': 'p1',
        'type': 'IMAGE',
        'localDateTime': '2026-05-01T10:00:00.000Z',
        'exifInfo': {
          'exifImageWidth': 4032,
          'exifImageHeight': 3024,
          'orientation': orientation,
        },
      })!;

      // Held upright: EXIF 6 and 8 (and Immich's 90 and -90) turn it.
      for (final turned in ['6', '8', '5', '7', '90', '-90', 6]) {
        expect((asset(turned).width, asset(turned).height), (3024, 4032));
      }
      for (final upright in ['1', '3', null, 'sideways']) {
        expect((asset(upright).width, asset(upright).height), (4032, 3024));
      }
    });

    test('a size is one source\'s pair, never half of each', () {
      // EXIF lacks the height: the asset's own pair stands, turned or not.
      ImmichAsset asset(Object? orientation) => ImmichAsset.fromJson({
        'id': 'p1',
        'type': 'IMAGE',
        'localDateTime': '2026-05-01T10:00:00.000Z',
        'width': 3024,
        'height': 4032,
        'exifInfo': {'exifImageWidth': 4032, 'orientation': orientation},
      })!;

      for (final orientation in ['6', '1']) {
        expect(
          (asset(orientation).width, asset(orientation).height),
          (3024, 4032),
        );
      }
    });

    test('an offset-less localDateTime keeps its digits', () {
      final a = ImmichAsset.fromJson({
        'id': 'p1',
        'type': 'IMAGE',
        'localDateTime': '2026-05-01T10:00:00',
      })!;
      expect(a.takenAt, DateTime.utc(2026, 5, 1, 10));
      expect(a.duration, isNull);
      expect(a.width, isNull);
    });

    test('reads the owner', () {
      final parsed = ImmichAsset.fromJson({...asset('a'), 'ownerId': 'u2'});
      expect(parsed!.ownerId, 'u2');
      expect(ImmichAsset.fromJson(asset('b'))!.ownerId, isNull);
    });

    test('rejects assets without a readable capture time', () {
      expect(
        ImmichAsset.fromJson({
          'id': 'x',
          'type': 'IMAGE',
          'localDateTime': 'no',
        }),
        isNull,
      );
      expect(ImmichAsset.fromJson({'id': 'x', 'type': 'IMAGE'}), isNull);
    });
  });

  test('parseImmichDuration', () {
    expect(parseImmichDuration('1:00:00.000'), const Duration(hours: 1));
    expect(parseImmichDuration('0:00:00.00000'), isNull);
    expect(parseImmichDuration('soon'), isNull);
    expect(parseImmichDuration(null), isNull);
  });

  // An odd answer reads as no duration: rounding NaN or infinity throws an
  // Error, which a scan's handlers would not catch.
  test('parseImmichDuration reads no duration from non-finite or negative '
      'parts', () {
    for (final raw in [
      '0:00:NaN',
      '0:00:Infinity',
      '0:00:-Infinity',
      '-1:00:00',
      '0:-5:00',
      '0:00:-3.5',
    ]) {
      expect(parseImmichDuration(raw), isNull, reason: raw);
    }
  });

  // One server typed with and without its default port is one account.
  test('normalizeImmichBaseUrl drops a default port', () {
    expect(
      normalizeImmichBaseUrl('https://photos.example.com:443'),
      'https://photos.example.com',
    );
    expect(
      normalizeImmichBaseUrl('http://photos.example.com:80/immich'),
      'http://photos.example.com/immich',
    );
    expect(
      normalizeImmichBaseUrl('https://photos.example.com:8443'),
      'https://photos.example.com:8443',
    );
  });

  test('normalizeImmichBaseUrl', () {
    expect(
      normalizeImmichBaseUrl(' https://photos.example.com/api/ '),
      'https://photos.example.com',
    );
    expect(
      normalizeImmichBaseUrl('http://192.168.1.5:2283//'),
      'http://192.168.1.5:2283',
    );
    expect(
      normalizeImmichBaseUrl('https://example.com/immich'),
      'https://example.com/immich',
    );
    expect(normalizeImmichBaseUrl('photos.example.com'), isNull);
    expect(normalizeImmichBaseUrl('ftp://photos.example.com'), isNull);
    expect(normalizeImmichBaseUrl(''), isNull);
    // The /api paths would land in the query or fragment.
    expect(normalizeImmichBaseUrl('https://photos.example.com/?tab=1'), isNull);
    expect(normalizeImmichBaseUrl('https://photos.example.com/#/'), isNull);
    // A password in the address would sync and show; requests never send it.
    expect(
      normalizeImmichBaseUrl('https://me:secret@photos.example.com'),
      isNull,
    );
    expect(normalizeImmichBaseUrl('https://me@photos.example.com'), isNull);
  });

  test('normalizeImmichBaseUrl gives one server one address', () {
    // The account is keyed on it: case and a default port mint none.
    expect(
      normalizeImmichBaseUrl('HTTPS://Photos.Example.COM/'),
      'https://photos.example.com',
    );
    expect(
      normalizeImmichBaseUrl('https://photos.example.com:443'),
      'https://photos.example.com',
    );
    expect(
      normalizeImmichBaseUrl('http://Photos.local:2283'),
      'http://photos.local:2283',
    );
  });

  test('a body that stops arriving reads as unreachable, in time', () async {
    // Headers come, then nothing: each wait for the body is bounded too.
    final api = ImmichApiClient(
      baseUrl,
      apiKey,
      client: _StalledBodyClient(),
      responseTimeout: const Duration(milliseconds: 20),
    );
    await expectLater(api.me(), throwsKind(ImmichErrorKind.unreachable));
    await expectLater(
      api.thumbnail('a1'),
      throwsKind(ImmichErrorKind.unreachable),
    );
  });

  test('a shared original that stops arriving fails its stream', () async {
    final api = ImmichApiClient(
      baseUrl,
      apiKey,
      client: _StalledBodyClient(),
      responseTimeout: const Duration(milliseconds: 20),
    );
    final body = await api.originalStream('a1');
    await expectLater(body.drain<void>(), throwsA(isA<TimeoutException>()));
  });

  test('a server that never answers reads as unreachable, in time', () async {
    final hung = Completer<http.StreamedResponse>();
    final api = ImmichApiClient(
      baseUrl,
      apiKey,
      client: _HangingClient(hung.future),
      responseTimeout: const Duration(milliseconds: 20),
    );
    await expectLater(api.me(), throwsKind(ImmichErrorKind.unreachable));
    await expectLater(
      api.originalStream('a1'),
      throwsKind(ImmichErrorKind.unreachable),
    );
  });

  test('immichKeyRejectedMessage knows a kept refusal from other errors', () {
    expect(
      immichKeyRejectedMessage(
        const ImmichApiException(ImmichErrorKind.keyRejected).toString(),
      ),
      isTrue,
    );
    expect(
      immichKeyRejectedMessage(
        const ImmichApiException(
          ImmichErrorKind.status,
          statusCode: 500,
        ).toString(),
      ),
      isFalse,
    );
    expect(immichKeyRejectedMessage('SocketException: keyRejected'), isFalse);
  });
}

/// A client whose requests wait on [response], which never completes.
class _HangingClient extends http.BaseClient {
  _HangingClient(this.response);

  final Future<http.StreamedResponse> response;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) => response;
}

/// A client that answers every request with a 200 and a body that never
/// arrives.
class _StalledBodyClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async =>
      http.StreamedResponse(StreamController<List<int>>().stream, 200);
}
