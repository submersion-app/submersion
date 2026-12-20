import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/data/lake_pack_client.dart';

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

  test('a network failure stays an error, so it can be retried', () async {
    final c = _container((req) async => throw http.ClientException('offline'));
    await expectLater(
      c.read(lakePackManifestProvider.future),
      throwsA(isA<LakePackException>()),
    );
  });
}
