import 'dart:convert';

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

  test('reading the manifest takes the captions of its sources', () async {
    addTearDown(() => lakePackSourceCaptions.remove('test-survey'));
    final c = _container(
      (req) async => http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'schemaVersion': 0,
            'release': 'v0',
            'sources': [
              {
                'id': 'test-survey',
                'name': 'Test survey',
                'attribution': 'Test office',
                'license': 'CC BY',
                'url': 'https://example.org/survey',
              },
            ],
            'waters': <Object>[],
          }),
        ),
        200,
      ),
    );
    expect(await c.read(lakePackManifestProvider.future), isNotNull);
    expect(lakePackSourceCaptions['test-survey'], 'Test survey (Test office)');
  });

  test('a network failure stays an error, so it can be retried', () async {
    final c = _container((req) async => throw http.ClientException('offline'));
    await expectLater(
      c.read(lakePackManifestProvider.future),
      throwsA(isA<LakePackException>()),
    );
  });
}
