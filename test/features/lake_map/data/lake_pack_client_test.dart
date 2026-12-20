import 'dart:async';
import 'dart:convert';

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

  test('nothing published is no release', () async {
    final client = _client((req) async => http.Response('', 404));
    expect(await client.fetchRelease(), isNull);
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
}
