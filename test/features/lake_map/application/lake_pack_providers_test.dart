import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;

import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/data/lake_pack_client.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';

/// A manifest with one water, [id], over [bbox] (west, south, east, north).
String _manifest(String id, List<double> bbox) => jsonEncode({
  'schemaVersion': 0,
  'release': 'v0',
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
      'id': id,
      'name': id,
      'country': 'CH',
      'sourceId': 'swissbathy3d',
      'bbox': bbox,
      'waterLevelM': 400.0,
      'minZoom': 10,
      'maxZoom': 17,
      'asset': {
        'url': 'https://example.org/$id.pmtiles',
        'size': 1,
        'sha256': 'a' * 64,
      },
    },
  ],
});

ProviderContainer _container(Future<http.Response> Function(http.Request) h) {
  final container = ProviderContainer(
    overrides: [
      lakePackClientProvider.overrideWithValue(
        LakePackClient(
          client: MockClient(h),
          url: Uri.parse('https://example.org/manifest.json'),
        ),
      ),
    ],
    // No automatic retry in tests: the first outcome is what is checked.
    retry: (retryCount, error) => null,
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  test('nothing published means no pack', () async {
    final c = _container((req) async => http.Response('', 404));
    expect(await c.read(lakePackManifestProvider.future), isNull);
  });

  test('a page that is no manifest stays an error, so it is retried', () async {
    // A captive portal answers the manifest URL with its own page: turning
    // the pack off for the session would let other sources' grids be
    // cached as final for its lakes.
    final c = _container((req) async => http.Response('<html>', 200));
    await expectLater(
      c.read(lakePackManifestProvider.future),
      throwsA(
        isA<LakePackException>().having(
          (e) => e.reason,
          'reason',
          LakePackFailure.malformed,
        ),
      ),
    );
  });

  test('a manifest of a newer schema means no pack', () async {
    final c = _container(
      (req) async => http.Response('{"schemaVersion": 99}', 200),
    );
    expect(await c.read(lakePackManifestProvider.future), isNull);
  });

  test('the known waters include a newer manifest waiting for its '
      'outlines', () async {
    // The kept pair knows one lake; the next release, fetched but not yet
    // promoted, adds another far from it. A site there must still reach
    // the pack, or nothing would ever read its outlines and promote it.
    final temp = await Directory.systemTemp.createTemp('lake_known_');
    addTearDown(() => temp.delete(recursive: true));
    await File(
      p.join(temp.path, 'manifest.json'),
    ).writeAsString(_manifest('ch-zuerichsee', [8.5, 47.2, 8.9, 47.4]));
    await File(
      p.join(temp.path, 'manifest.next.json'),
    ).writeAsString(_manifest('de-starnberger-see', [11.2, 47.8, 11.4, 48.0]));
    final container = ProviderContainer(
      overrides: [
        lakePackClientProvider.overrideWithValue(
          LakePackClient(
            client: MockClient((req) async => http.Response('', 500)),
            url: Uri.parse('https://example.org/manifest.json'),
            store: () async => temp,
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    expect(
      await container.read(lakeKnownWatersProvider.future),
      unorderedEquals(const [
        LakeBbox(west: 8.5, south: 47.2, east: 8.9, north: 47.4),
        LakeBbox(west: 11.2, south: 47.8, east: 11.4, north: 48.0),
      ]),
    );
  });

  test('a network failure stays an error, so it can be retried', () async {
    final c = _container((req) async => throw http.ClientException('offline'));
    await expectLater(
      c.read(lakePackManifestProvider.future),
      throwsA(isA<LakePackException>()),
    );
  });
}
