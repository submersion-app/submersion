import 'package:fake_async/fake_async.dart';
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
    // No container-wide retry; the lake providers bring their own policy
    // (lakePackRetry), which takes precedence.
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

  test('a network failure is retried for as long as it lasts', () {
    fakeAsync((async) {
      var calls = 0;
      final c = _container((req) async {
        calls++;
        // Offline for longer than Riverpod's own ten retries, then online
        // with nothing published.
        if (calls <= 12) throw http.ClientException('offline');
        return http.Response('', 404);
      });
      c.listen(lakePackManifestProvider, (_, _) {});
      async.flushMicrotasks();
      final failing = c.read(lakePackManifestProvider);
      expect(failing.error, isA<LakePackException>());
      expect(failing.isLoading, isTrue); // a retry is pending
      async.elapse(const Duration(minutes: 10));
      expect(calls, 13);
      final settled = c.read(lakePackManifestProvider);
      expect(settled.hasError, isFalse);
      expect(settled.hasValue, isTrue);
      expect(settled.value, isNull);
    });
  });

  group('lakePackRetry', () {
    const offline = LakePackException(LakePackFailure.network);

    test('backs off to at most a minute and never gives up', () {
      expect(lakePackRetry(0, offline), const Duration(milliseconds: 200));
      expect(lakePackRetry(3, offline), const Duration(milliseconds: 1600));
      expect(lakePackRetry(8, offline), const Duration(milliseconds: 51200));
      expect(lakePackRetry(9, offline), const Duration(minutes: 1));
      expect(lakePackRetry(500, offline), const Duration(minutes: 1));
      expect(
        lakePackRetry(20, const LakePackException(LakePackFailure.httpStatus)),
        const Duration(minutes: 1),
      );
    });

    test('does not retry what a retry cannot fix', () {
      expect(
        lakePackRetry(0, const LakePackException(LakePackFailure.malformed)),
        isNull,
      );
      expect(lakePackRetry(0, StateError('bug')), isNull);
    });

    test('drives both lake pack providers', () {
      expect(lakePackManifestProvider.retry, lakePackRetry);
      expect(lakeLocatorProvider.retry, lakePackRetry);
    });
  });
}
