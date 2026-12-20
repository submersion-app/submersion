import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;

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

    test('without a connection the last fetched files are read', () async {
      final first = kept(online);
      await first.fetchOutlines((await first.fetchManifest())!);

      final later = kept(offline);
      final m = await later.fetchManifest();
      expect(m!.waters.single.name, 'Zürichsee');
      expect((await later.fetchOutlines(m)).single.waterId, 'ch-zuerichsee');
    });

    // The next release: other outlines, so a manifest naming another file.
    final newerOutlines = utf8.encode(
      utf8.decode(_outlines).replaceFirst('"Zürichsee"', '"Zürichsee neu"'),
    );
    final newerManifest = _manifest(
      outlinesSize: newerOutlines.length,
      outlinesSha: sha256.convert(newerOutlines).toString(),
    );

    test('a newer manifest whose outlines did not arrive is read offline, '
        'its lakes located with the kept outlines', () async {
      final first = kept(online);
      await first.fetchOutlines((await first.fetchManifest())!);

      // The next release's manifest arrives, its outlines do not.
      final flaky = kept(
        (req) async => req.url == _outlinesUrl
            ? throw http.ClientException('connection lost')
            : http.Response.bytes(utf8.encode(newerManifest), 200),
      );
      final newer = await flaky.fetchManifest();
      // The kept outlines still locate the lakes for it.
      expect((await flaky.fetchOutlines(newer!)).single.name, 'Zürichsee');

      // Offline later: the newer manifest, since lakes may have been
      // downloaded from it, still located with the kept outlines.
      final later = kept(offline);
      final m = await later.fetchManifest();
      expect(m!.outlines!.sha256, sha256.convert(newerOutlines).toString());
      expect((await later.fetchOutlines(m)).single.name, 'Zürichsee');
      // The kept pair stays the pair.
      expect(
        (await later.keptManifest())!.outlines!.sha256,
        sha256.convert(_outlines).toString(),
      );
      expect(await later.keptManifests(), hasLength(2));
    });

    test('a manifest without outlines drops an older next copy', () async {
      // A next copy waits for its outlines...
      await kept(
        (req) async => req.url == _outlinesUrl
            ? throw http.ClientException('connection lost')
            : http.Response.bytes(utf8.encode(newerManifest), 200),
      ).fetchManifest();
      // ...and a later release comes without outlines.
      final plain = jsonEncode(
        (jsonDecode(_manifest()) as Map<String, Object?>)..remove('outlines'),
      );
      await kept(
        (req) async => http.Response.bytes(utf8.encode(plain), 200),
      ).fetchManifest();

      final m = await kept(offline).fetchManifest();
      expect(m!.outlines, isNull);
      expect(await kept(offline).keptManifests(), hasLength(1));
    });

    test('only a manifest fetched from the network counts as live', () async {
      final client = kept(online);
      final live = await client.fetchManifest();
      expect(client.fetchedLive(live!), isTrue);

      final down = kept(offline);
      final fromDisk = await down.fetchManifest();
      expect(fromDisk, isNotNull);
      expect(down.fetchedLive(fromDisk!), isFalse);
    });

    test(
      'once its outlines are kept, a newer manifest replaces the pair',
      () async {
        final first = kept(online);
        await first.fetchOutlines((await first.fetchManifest())!);

        final next = kept(
          (req) async => req.url == _outlinesUrl
              ? http.Response.bytes(newerOutlines, 200)
              : http.Response.bytes(utf8.encode(newerManifest), 200),
        );
        await next.fetchOutlines((await next.fetchManifest())!);

        final later = kept(offline);
        final m = await later.fetchManifest();
        expect(m!.outlines!.sha256, sha256.convert(newerOutlines).toString());
        expect((await later.fetchOutlines(m)).single.name, 'Zürichsee neu');
        // The previous outlines went with the previous manifest.
        final outlineFiles = [
          for (final e in temp.listSync())
            if (p.basename(e.path).startsWith('outlines-')) e,
        ];
        expect(outlineFiles, hasLength(1));
      },
    );

    test('without a connection and nothing kept it still fails', () {
      expect(kept(offline).fetchManifest(), _fails(LakePackFailure.network));
    });

    test('a page that is no manifest falls back to the kept copy, and is '
        'not kept itself', () async {
      await kept(online).fetchManifest();
      // A captive portal answers the manifest URL with its own page.
      final m = await kept(
        (req) async => http.Response('<html>', 200),
      ).fetchManifest();
      expect(m!.waters.single.name, 'Zürichsee');
      // The good copy is still there.
      expect(await kept(offline).fetchManifest(), isNotNull);
    });

    test('a server error falls back to the kept copy', () async {
      await kept(online).fetchManifest();
      final m = await kept(
        (req) async => http.Response('', 500),
      ).fetchManifest();
      expect(m, isNotNull);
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
  });
}
