import 'dart:async';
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
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  test('nothing published means no pack', () async {
    final c = _container((req) async => http.Response('', 404));
    expect(await c.read(lakePackManifestProvider.future), isNull);
  });

  test('a broken manifest is an error that is not retried', () async {
    // Taken as "no pack", another source's grid would be cached as final
    // for the pack's lakes and kept after the pack works again.
    var requests = 0;
    final c = _container((req) async {
      requests++;
      return http.Response('<html>', 200);
    });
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
    expect(c.read(lakePackManifestProvider).isLoading, isFalse);
    expect(requests, 1);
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

  test('a network failure is retried', () async {
    final c = _container((req) async => throw http.ClientException('offline'));
    final retrying = Completer<Object?>();
    c.listen(lakePackManifestProvider, (_, next) {
      if (next.hasError && next.isLoading && !retrying.isCompleted) {
        retrying.complete(next.error);
      }
    }, fireImmediately: true);
    expect(await retrying.future, isA<LakePackException>());
  });

  test('only an unusable pack is left unretried', () {
    Duration? retry(LakePackFailure reason) =>
        lakePackRetry(0, LakePackException(reason));
    expect(retry(LakePackFailure.network), isNotNull);
    expect(retry(LakePackFailure.httpStatus), isNotNull);
    expect(retry(LakePackFailure.malformed), isNull);
    expect(retry(LakePackFailure.unsupportedFormat), isNull);
    expect(retry(LakePackFailure.checksumMismatch), isNull);
  });
}
