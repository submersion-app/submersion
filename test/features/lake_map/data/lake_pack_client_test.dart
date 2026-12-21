import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:submersion/features/lake_map/data/lake_pack_client.dart';

final _manifestUrl = Uri.parse('https://example.org/v0/manifest.json');
final _outlinesUrl = Uri.parse('https://example.org/v0/outlines-r1.geojson');

final _outlines = utf8.encode(
  jsonEncode({
    'type': 'FeatureCollection',
    'features': [
      {
        'type': 'Feature',
        'id': 'ch-zuerichsee',
        'properties': {'name': 'Zürichsee'},
        'geometry': {
          'type': 'Polygon',
          'coordinates': [
            [
              [8.5, 47.2],
              [8.6, 47.2],
              [8.6, 47.3],
              [8.5, 47.2],
            ],
          ],
        },
      },
    ],
  }),
);

String _manifest({int? outlinesSize, String? outlinesSha}) => jsonEncode({
  'schemaVersion': 0,
  'release': 'v0',
  'outlines': {
    'url': _outlinesUrl.toString(),
    'size': outlinesSize ?? _outlines.length,
    'sha256': outlinesSha ?? sha256.convert(_outlines).toString(),
  },
  'sources': [
    {
      'id': 'swissbathy3d',
      'name': 'swissBATHY3D',
      'attribution': '© swisstopo',
      'license': 'OGD',
      'url': 'https://www.swisstopo.admin.ch',
    },
  ],
  'waters': [
    {
      'id': 'ch-zuerichsee',
      'name': 'Zürichsee',
      'country': 'CH',
      'sourceId': 'swissbathy3d',
      'bbox': [8.5, 47.2, 8.9, 47.4],
      'waterLevelM': 405.7,
      'minZoom': 10,
      'maxZoom': 17,
      'asset': {
        'url': 'https://example.org/v0/ch-zuerichsee-r1.pmtiles',
        'size': 1,
        'sha256': sha256.convert([1]).toString(),
      },
    },
  ],
});

LakePackClient _client(
  Future<http.Response> Function(http.Request) handler, {
  Duration timeout = const Duration(seconds: 30),
}) => LakePackClient(
  client: MockClient(handler),
  url: _manifestUrl,
  timeout: timeout,
);

Matcher _fails(LakePackFailure reason) =>
    throwsA(isA<LakePackException>().having((e) => e.reason, 'reason', reason));

void main() {
  test('the app reads the pack from the organization release', () {
    // Never from a personal account (issue #1511): the pack lives in
    // submersion-app/submersion-bathymetry-pack.
    final url = Uri.parse(kLakePackManifestUrl);
    expect(url.host, 'github.com');
    expect(
      url.path,
      '/submersion-app/submersion-bathymetry-pack/releases/download/v0/'
      'manifest.json',
    );
  });

  test('fetches the manifest and reads names as UTF-8', () async {
    final client = _client(
      // Release assets come without a charset.
      (req) async => http.Response.bytes(utf8.encode(_manifest()), 200),
    );
    final m = await client.fetchManifest();
    expect(m!.waters.single.name, 'Zürichsee');
  });

  test('nothing published is null, not an error', () async {
    final client = _client((req) async => http.Response('', 404));
    expect(await client.fetchManifest(), isNull);
  });

  test('other HTTP errors, timeouts and broken JSON are typed', () async {
    expect(
      _client((req) async => http.Response('', 500)).fetchManifest(),
      _fails(LakePackFailure.httpStatus),
    );
    expect(
      _client(
        (req) => Completer<http.Response>().future,
        timeout: const Duration(milliseconds: 10),
      ).fetchManifest(),
      _fails(LakePackFailure.network),
    );
    expect(
      _client((req) async => http.Response('<html>', 200)).fetchManifest(),
      _fails(LakePackFailure.malformed),
    );
    expect(
      _client(
        (req) async => throw http.ClientException('offline'),
      ).fetchManifest(),
      _fails(LakePackFailure.network),
    );
  });

  test('fetches and verifies the outlines', () async {
    final client = _client((req) async {
      if (req.url == _outlinesUrl) return http.Response.bytes(_outlines, 200);
      return http.Response.bytes(utf8.encode(_manifest()), 200);
    });
    final m = await client.fetchManifest();
    final outlines = await client.fetchOutlines(m!);
    expect(outlines.single.waterId, 'ch-zuerichsee');
    expect(outlines.single.name, 'Zürichsee');
  });

  test('outlines that do not match the manifest are rejected', () async {
    final client = _client((req) async {
      if (req.url == _outlinesUrl) return http.Response.bytes(_outlines, 200);
      return http.Response.bytes(
        utf8.encode(_manifest(outlinesSha: sha256.convert([0]).toString())),
        200,
      );
    });
    final m = await client.fetchManifest();
    expect(client.fetchOutlines(m!), _fails(LakePackFailure.checksumMismatch));
  });

  group('kept copies', () {
    late Directory temp;

    setUp(() async {
      temp = await Directory.systemTemp.createTemp('lake_pack_');
    });

    tearDown(() async {
      if (await temp.exists()) await temp.delete(recursive: true);
    });

    LakePackClient kept(Future<http.Response> Function(http.Request) h) =>
        LakePackClient(
          client: MockClient(h),
          url: _manifestUrl,
          store: () async => temp,
        );

    Future<http.Response> online(http.Request req) async =>
        req.url == _outlinesUrl
        ? http.Response.bytes(_outlines, 200)
        : http.Response.bytes(utf8.encode(_manifest()), 200);

    Future<http.Response> offline(http.Request req) async =>
        throw http.ClientException('offline');

    /// Fetches the manifest and its outlines online, which keeps both.
    Future<void> keepPair() async {
      final client = kept(online);
      await client.fetchOutlines((await client.fetchManifest())!);
    }

    test('without a connection the last fetched files are read', () async {
      final first = kept(online);
      await first.fetchOutlines((await first.fetchManifest())!);

      final later = kept(offline);
      final m = await later.fetchManifest();
      expect(m!.waters.single.name, 'Zürichsee');
      expect((await later.fetchOutlines(m)).single.waterId, 'ch-zuerichsee');
    });

    test('without a connection and nothing kept it still fails', () {
      expect(kept(offline).fetchManifest(), _fails(LakePackFailure.network));
    });

    test('a page that is no manifest falls back to the kept copy, and is '
        'not kept itself', () async {
      await keepPair();
      // A captive portal answers the manifest URL with its own page.
      final m = await kept(
        (req) async => http.Response('<html>', 200),
      ).fetchManifest();
      expect(m!.waters.single.name, 'Zürichsee');
      // The good copy is still there.
      expect(await kept(offline).fetchManifest(), isNotNull);
    });

    test('a release that went away (404) still answers with the kept copy, '
        'so lakes kept offline stay usable', () async {
      await keepPair();
      final m = await kept(
        (req) async => http.Response('', 404),
      ).fetchManifest();
      expect(m!.waters.single.id, 'ch-zuerichsee');
    });

    test('a server error falls back to the kept copy', () async {
      await keepPair();
      final m = await kept(
        (req) async => http.Response('', 500),
      ).fetchManifest();
      expect(m, isNotNull);
    });

    test('the kept pair is read from disk alone, never the network', () async {
      final noNetwork = kept((req) async => fail('asked ${req.url}'));
      expect(await noNetwork.kept(), isNull, reason: 'nothing kept yet');

      final first = kept(online);
      final manifest = (await first.fetchManifest())!;
      // The manifest alone is not enough: the outlines place the sites.
      expect(await noNetwork.kept(), isNull);
      expect(await noNetwork.keepsOutlines(manifest), isFalse);

      await first.fetchOutlines(manifest);
      final pair = await noNetwork.kept();
      expect(pair!.$1.waters.single.id, 'ch-zuerichsee');
      expect(pair.$2.single.waterId, 'ch-zuerichsee');
      expect(await noNetwork.keepsOutlines(manifest), isTrue);
    });

    test('a new manifest is kept only with its outlines, so a failed '
        'outlines download leaves the previous pair usable offline', () async {
      await keepPair();
      final newer = utf8.encode('{"type":"FeatureCollection","features":[]}');
      final newerSha = sha256.convert(newer).toString();
      final client = kept(
        (req) async => req.url == _outlinesUrl
            ? throw http.ClientException('dropped')
            : http.Response.bytes(
                utf8.encode(
                  _manifest(outlinesSize: newer.length, outlinesSha: newerSha),
                ),
                200,
              ),
      );
      final manifest = (await client.fetchManifest())!;
      expect(manifest.outlines!.sha256, newerSha);
      await expectLater(
        client.fetchOutlines(manifest),
        _fails(LakePackFailure.network),
      );

      final noNetwork = kept((req) async => fail('asked ${req.url}'));
      final pair = await noNetwork.kept();
      expect(
        pair!.$1.outlines!.sha256,
        sha256.convert(_outlines).toString(),
        reason: 'the previous manifest and its outlines stay together',
      );
      expect(pair.$2.single.waterId, 'ch-zuerichsee');
      final offlineManifest = await kept(offline).fetchManifest();
      expect(
        (await kept(offline).fetchOutlines(offlineManifest!)).single.waterId,
        'ch-zuerichsee',
      );
    });

    test('a damaged kept outlines file does not count as kept', () async {
      final first = kept(online);
      final manifest = (await first.fetchManifest())!;
      await first.fetchOutlines(manifest);
      final outlines = temp.listSync().whereType<File>().singleWhere(
        (f) => f.path.endsWith('.geojson'),
      );
      await outlines.writeAsString('{}');
      final noNetwork = kept((req) async => fail('asked ${req.url}'));
      expect(await noNetwork.keepsOutlines(manifest), isFalse);
      expect(await noNetwork.kept(), isNull);
    });

    test('a store that cannot be located never fails a fetch', () async {
      final client = LakePackClient(
        client: MockClient(online),
        url: _manifestUrl,
        store: () async => throw const FileSystemException('no folder'),
      );
      final m = await client.fetchManifest();
      expect((await client.fetchOutlines(m!)).single.waterId, 'ch-zuerichsee');
      final down = LakePackClient(
        client: MockClient(offline),
        url: _manifestUrl,
        store: () async => throw const FileSystemException('no folder'),
      );
      expect(down.fetchManifest(), _fails(LakePackFailure.network));
    });

    test('an answer read from disk is marked as the kept copy', () async {
      await keepPair();
      final live = kept(online);
      expect(live.isKeptCopy((await live.fetchManifest())!), isFalse);
      final down = kept(offline);
      expect(down.isKeptCopy((await down.fetchManifest())!), isTrue);
      final gone = kept((req) async => http.Response('', 404));
      expect(gone.isKeptCopy((await gone.fetchManifest())!), isTrue);
    });

    test('outlines replaced or gone at the URL are reported, not hidden by '
        'the kept copy, which stays readable on its own', () async {
      await keepPair();
      for (final (answer, reason) in [
        (
          http.Response('{"type":"FeatureCollection","features":[]}', 200),
          LakePackFailure.checksumMismatch,
        ),
        (http.Response('', 404), LakePackFailure.missing),
      ]) {
        final client = kept(
          (req) async => req.url == _outlinesUrl
              ? answer
              : http.Response.bytes(utf8.encode(_manifest()), 200),
        );
        final manifest = (await client.fetchManifest())!;
        await expectLater(client.fetchOutlines(manifest), _fails(reason));
        final outlines = await client.keptOutlines(manifest);
        expect(outlines!.single.waterId, 'ch-zuerichsee');
      }
    });

    test('kept outlines are null when none match the manifest', () async {
      final client = kept(online);
      final manifest = (await client.fetchManifest())!;
      expect(await client.keptOutlines(manifest), isNull);
    });
  });

  test('a missing outlines file is missing, not a status error', () async {
    final client = _client((req) async {
      if (req.url == _outlinesUrl) return http.Response('', 404);
      return http.Response.bytes(utf8.encode(_manifest()), 200);
    });
    final m = await client.fetchManifest();
    await expectLater(
      client.fetchOutlines(m!),
      _fails(LakePackFailure.missing),
    );
  });

  test('an HTTP error carries its status code', () async {
    await expectLater(
      _client((req) async => http.Response('', 503)).fetchManifest(),
      throwsA(
        isA<LakePackException>()
            .having((e) => e.reason, 'reason', LakePackFailure.httpStatus)
            .having((e) => e.statusCode, 'statusCode', 503),
      ),
    );
  });

  group('size limits', () {
    LakePackClient streaming(
      Stream<List<int>> Function() outlines, {
      int? outlinesSize,
      int? contentLength,
      Duration timeout = const Duration(seconds: 30),
    }) => LakePackClient(
      client: MockClient.streaming((req, _) async {
        if (req.url == _outlinesUrl) {
          return http.StreamedResponse(
            outlines(),
            200,
            contentLength: contentLength,
          );
        }
        return http.StreamedResponse(
          Stream.value(utf8.encode(_manifest(outlinesSize: outlinesSize))),
          200,
        );
      }),
      url: _manifestUrl,
      timeout: timeout,
    );

    test('an outlines body longer than declared stops streaming', () async {
      // A wrong file at the outlines URL, such as a lake's PMTiles archive
      // of hundreds of MB: an unbounded read would never end here.
      var chunks = 0;
      Stream<List<int>> endless() async* {
        while (true) {
          await Future<void>.value();
          chunks++;
          yield List<int>.filled(1024, 0x20);
        }
      }

      final client = streaming(endless, outlinesSize: 4096);
      final m = await client.fetchManifest();
      await expectLater(
        client.fetchOutlines(m!),
        _fails(LakePackFailure.tooLarge),
      );
      // Five chunks of 1 KiB pass the 4096 bytes declared.
      expect(chunks, lessThan(8));
    });

    test('a Content-Length over the limit is rejected unread', () async {
      // The body itself would pass: only the header can have refused it.
      final client = streaming(
        () => Stream.value(_outlines),
        contentLength: _outlines.length + 1,
      );
      final m = await client.fetchManifest();
      await expectLater(
        client.fetchOutlines(m!),
        _fails(LakePackFailure.tooLarge),
      );
    });

    test('a manifest over the limit is rejected', () async {
      final client = _client(
        (req) async => http.Response.bytes(
          List<int>.filled(kLakePackManifestMaxBytes + 1, 0x20),
          200,
        ),
      );
      await expectLater(
        client.fetchManifest(),
        _fails(LakePackFailure.tooLarge),
      );
    });

    test('outlines declared over the limit are never requested', () async {
      var requested = false;
      final client = _client((req) async {
        if (req.url == _outlinesUrl) {
          requested = true;
          return http.Response.bytes(_outlines, 200);
        }
        return http.Response.bytes(
          utf8.encode(_manifest(outlinesSize: kLakePackOutlinesMaxBytes + 1)),
          200,
        );
      });
      final m = await client.fetchManifest();
      await expectLater(
        client.fetchOutlines(m!),
        _fails(LakePackFailure.tooLarge),
      );
      expect(requested, isFalse);
    });

    test('a slow download that keeps arriving is not cut off', () async {
      // A chunk every 100 ms: the whole file takes more than twice the
      // 300 ms timeout, which bounds only the wait for each chunk.
      Stream<List<int>> slow() async* {
        for (var i = 0; i < _outlines.length; i += 32) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
          yield _outlines.sublist(i, math.min(i + 32, _outlines.length));
        }
      }

      expect(_outlines.length, greaterThan(32 * 4));
      final client = streaming(
        slow,
        timeout: const Duration(milliseconds: 300),
      );
      final m = await client.fetchManifest();
      expect(await client.fetchOutlines(m!), hasLength(1));
    });

    test('a download that stalls times out', () async {
      final body = StreamController<List<int>>()..add(_outlines.sublist(0, 10));
      // Not awaited: the subscription is gone by then, and close only has
      // to free the controller.
      addTearDown(() => unawaited(body.close()));
      final client = streaming(
        () => body.stream,
        timeout: const Duration(milliseconds: 50),
      );
      final m = await client.fetchManifest();
      await expectLater(
        client.fetchOutlines(m!),
        _fails(LakePackFailure.network),
      );
    });
  });
}
