import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/data/lake_pack_client.dart';
import 'package:submersion/features/lake_map/domain/services/lake_pack_captions.dart';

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

  test('a broken manifest means no pack, not an error', () async {
    final c = _container((req) async => http.Response('<html>', 200));
    expect(await c.read(lakePackManifestProvider.future), isNull);
  });

  test('a network failure stays an error, so it can be retried', () async {
    final c = _container((req) async => throw http.ClientException('offline'));
    await expectLater(
      c.read(lakePackManifestProvider.future),
      throwsA(isA<LakePackException>()),
    );
  });

  test('a manifest read records its captions, for grids shown from the '
      'cache without asking the depth source', () async {
    const manifest = '''
{
  "schemaVersion": 0,
  "release": "v0",
  "sources": [
    {
      "id": "test-captions",
      "name": "Testsee survey",
      "attribution": "Test office (CC BY)",
      "license": "CC BY 4.0",
      "url": "https://example.org/survey"
    }
  ],
  "waters": []
}''';
    addTearDown(() => lakePackSourceCaptions.remove('test-captions'));
    final c = _container((req) async => http.Response(manifest, 200));
    expect(await c.read(lakePackManifestProvider.future), isNotNull);
    expect(
      lakePackSourceCaptions['test-captions'],
      'Testsee survey (Test office (CC BY))',
    );
  });
}
