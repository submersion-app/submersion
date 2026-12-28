import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:submersion/features/lake_map/data/lake_outlines_reader.dart';
import 'package:submersion/features/lake_map/data/lake_pack_client.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';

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

  test('fetches a release with the bytes to keep', () async {
    final client = _client((req) async {
      if (req.url == _outlinesUrl) return http.Response.bytes(_outlines, 200);
      return http.Response.bytes(utf8.encode(_manifest()), 200);
    });
    final release = await client.fetchRelease();
    expect(release!.manifest.waters.single.id, 'ch-zuerichsee');
    expect(release.outlines.single.waterId, 'ch-zuerichsee');
    expect(release.manifestSource, _manifest());
    expect(release.outlinesSource, _outlines);
  });

  test('outlines already known are not fetched again', () async {
    final asked = <Uri>[];
    final client = _client((req) async {
      asked.add(req.url);
      if (req.url == _outlinesUrl) return http.Response.bytes(_outlines, 200);
      return http.Response.bytes(utf8.encode(_manifest()), 200);
    });
    final first = (await client.fetchRelease())!;
    asked.clear();
    final again = (await client.fetchRelease(
      known: (manifest: first.manifest, outlines: first.outlines),
    ))!;
    expect(asked, [_manifestUrl]);
    expect(again.outlines, same(first.outlines));
    expect(again.outlinesSource, isNull, reason: 'the kept file stands');
  });

  test('outlines replaced since are fetched', () async {
    final client = _client((req) async {
      if (req.url == _outlinesUrl) return http.Response.bytes(_outlines, 200);
      return http.Response.bytes(utf8.encode(_manifest()), 200);
    });
    final old = LakePackManifest.parse(_manifest(outlinesSha: 'f' * 64));
    final release = await client.fetchRelease(
      known: (manifest: old, outlines: const []),
    );
    expect(release!.outlines.single.waterId, 'ch-zuerichsee');
    expect(release.outlinesSource, _outlines);
  });

  test('nothing published is no release', () async {
    final client = _client((req) async => http.Response('', 404));
    expect(await client.fetchRelease(), isNull);
  });

  test('a release reads a manifest replaced under it once more', () async {
    // The pack re-uploads its release in place: the outlines were replaced
    // after the first manifest was read, which still names the old ones.
    var manifests = 0;
    final client = _client((req) async {
      if (req.url == _outlinesUrl) return http.Response.bytes(_outlines, 200);
      manifests++;
      return http.Response.bytes(
        utf8.encode(
          manifests == 1 ? _manifest(outlinesSha: 'f' * 64) : _manifest(),
        ),
        200,
      );
    });
    final release = await client.fetchRelease();
    expect(release!.outlines.single.waterId, 'ch-zuerichsee');
    expect(release.manifestSource, _manifest());
    expect(manifests, 2);
  });

  test('longer outlines than declared also read the manifest again', () async {
    // The replaced outlines are longer than the old manifest declares.
    var manifests = 0;
    final client = _client((req) async {
      if (req.url == _outlinesUrl) return http.Response.bytes(_outlines, 200);
      manifests++;
      return http.Response.bytes(
        utf8.encode(
          manifests == 1
              ? _manifest(outlinesSize: _outlines.length - 1)
              : _manifest(),
        ),
        200,
      );
    });
    final release = await client.fetchRelease();
    expect(release!.outlines.single.waterId, 'ch-zuerichsee');
    expect(manifests, 2);
  });

  test('a release whose manifest is unchanged keeps the failure', () async {
    var manifests = 0;
    final client = _client((req) async {
      if (req.url == _outlinesUrl) return http.Response('', 404);
      manifests++;
      return http.Response.bytes(utf8.encode(_manifest()), 200);
    });
    await expectLater(client.fetchRelease(), _fails(LakePackFailure.missing));
    expect(manifests, 2);
  });

  test('a manifest only written out anew also keeps the failure', () async {
    // Other whitespace, same manifest: not a replaced release.
    var manifests = 0;
    final client = _client((req) async {
      if (req.url == _outlinesUrl) return http.Response('', 404);
      manifests++;
      final text = manifests == 1
          ? _manifest()
          : const JsonEncoder.withIndent('  ').convert(jsonDecode(_manifest()));
      return http.Response.bytes(utf8.encode(text), 200);
    });
    await expectLater(client.fetchRelease(), _fails(LakePackFailure.missing));
    expect(manifests, 2);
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

  test('outlines that match but are no outlines file are malformed, whatever '
      'their size', () async {
    // The larger one is read on a background isolate.
    for (final size in [2, kLakeOutlinesInlineMaxBytes + 1]) {
      final file = utf8.encode('{}'.padRight(size));
      final client = _client((req) async {
        if (req.url == _outlinesUrl) return http.Response.bytes(file, 200);
        return http.Response.bytes(
          utf8.encode(
            _manifest(
              outlinesSize: file.length,
              outlinesSha: sha256.convert(file).toString(),
            ),
          ),
          200,
        );
      });
      await expectLater(
        client.fetchRelease(),
        _fails(LakePackFailure.malformed),
      );
    }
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
        _fails(LakePackFailure.checksumMismatch),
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
        _fails(LakePackFailure.checksumMismatch),
      );
    });

    test('a manifest of a pack with thousands of lakes is read', () async {
      // The published manifest passed 1 MiB with 1,954 lakes. Each lake here
      // takes about 330 bytes, less than there.
      final one = jsonDecode(_manifest()) as Map<String, dynamic>;
      final water = (one['waters'] as List).single as Map<String, dynamic>;
      one['waters'] = [
        for (var i = 0; i < 6000; i++) {...water, 'id': 'ch-lake-$i'},
      ];
      final bytes = utf8.encode(jsonEncode(one));
      expect(bytes.length, greaterThan(1500000));
      final client = _client((req) async => http.Response.bytes(bytes, 200));
      expect((await client.fetchManifest())!.waters, hasLength(6000));
    });

    test('a manifest over the limit is rejected', () async {
      final client = _client(
        (req) async =>
            http.Response.bytes(Uint8List(kLakePackManifestMaxBytes + 1), 200),
      );
      await expectLater(
        client.fetchManifest(),
        _fails(LakePackFailure.tooLarge),
      );
    });

    test('a manifest that outgrows the limit while streaming is cut off', () {
      // No Content-Length to refuse it up front: reading stops at the limit.
      final chunk = Uint8List(1024 * 1024);
      final client = LakePackClient(
        client: MockClient.streaming(
          (req, _) async => http.StreamedResponse(
            Stream.fromIterable(
              List.generate(
                kLakePackManifestMaxBytes ~/ chunk.length + 1,
                (_) => chunk,
              ),
            ),
            200,
          ),
        ),
        url: _manifestUrl,
      );
      return expectLater(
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
