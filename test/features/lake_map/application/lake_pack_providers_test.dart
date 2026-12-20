import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/data/lake_pack_client.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/services/lake_pack_extents.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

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
  test('nothing published (HTTP 404) means no pack', () async {
    // A withdrawn release must not leave every lake region uncached.
    final c = _container((req) async => http.Response('', 404));
    expect(await c.read(lakePackManifestProvider.future), isNull);
  });

  // An unreadable manifest (a captive portal's login page) is not taken as
  // "no pack": that would turn the pack off for the session and let other
  // sources' grids be cached as final for its lakes.
  test('a broken manifest (a login page) is an error too', () async {
    final c = _container((req) async => http.Response('<html>', 200));
    await expectLater(
      c.read(lakePackManifestProvider.future),
      throwsA(isA<LakePackException>()),
    );
  });

  test('a schema this build does not know means no pack', () async {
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

  test('a failure is read again a minute later, without a last try', () {
    fakeAsync((async) {
      var requests = 0;
      final c = _container((req) async {
        requests++;
        throw http.ClientException('offline');
      });
      c.listen(lakePackManifestProvider, (_, _) {});
      async.flushMicrotasks();
      expect(requests, 1);
      // Riverpod's own retry would stop after 10 tries; this never does.
      for (var i = 0; i < 12; i++) {
        async.elapse(lakePackRetryDelay);
      }
      expect(requests, 13);
    });
  });

  group('lake pack extents', () {
    Future<ProviderContainer> withPrefs(Map<String, Object> stored) async {
      SharedPreferences.setMockInitialValues(stored);
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);
      return container;
    }

    const walensee = LakeBbox(
      west: 9.09914,
      south: 47.11047,
      east: 9.30196,
      north: 47.13974,
    );
    final manifest = LakePackManifest(
      schemaVersion: 0,
      release: 'v0',
      prototype: true,
      sources: const [],
      waters: [
        LakeWater(
          id: 'ch-walensee',
          name: 'Walensee',
          country: 'CH',
          sourceId: 'swissbathy3d',
          bbox: walensee,
          waterLevelM: 419,
          minZoom: 10,
          maxZoom: 17,
          asset: LakePackAsset(
            url: Uri.parse('https://example.org/w.pmtiles'),
            size: 1,
            sha256: 'a' * 64,
          ),
        ),
      ],
    );

    test('before any manifest, the release v0 region', () async {
      final c = await withPrefs({});
      expect(
        c.read(lakePackExtentsProvider).boxes,
        LakePackExtents.releaseV0.boxes,
      );
    });

    test('a manifest read is remembered across launches', () async {
      final first = await withPrefs({});
      first.read(lakePackExtentsProvider.notifier).remember(manifest);
      expect(first.read(lakePackExtentsProvider).boxes, [walensee]);

      final prefs = await SharedPreferences.getInstance();
      final next = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(next.dispose);
      final extents = next.read(lakePackExtentsProvider);
      expect(extents.boxes, [walensee]);
      // Bonaire is outside, so its bathymetry never waits on the pack.
      expect(extents.mayCover(const GeoPoint(12.16, -68.29)), isFalse);
    });

    test('remember names each water only the first time it appears', () async {
      final c = await withPrefs({});
      final notifier = c.read(lakePackExtentsProvider.notifier);
      List<LakeBbox> boxes(List<LakeWater> waters) => [
        for (final w in waters) w.bbox,
      ];
      final first = notifier.remember(manifest);
      expect(boxes(first), [walensee]);
      // Not seen until marked: a cleanup that failed comes back next time.
      expect(boxes(notifier.remember(manifest)), [walensee]);
      notifier.markSeen(first);
      expect(notifier.remember(manifest), isEmpty);
      const zuerichsee = LakeBbox(
        west: 8.533,
        south: 47.19949,
        east: 8.81703,
        north: 47.3666,
      );
      final more = manifest.copyWith(
        waters: [
          ...manifest.waters,
          manifest.waters.first.copyWith(id: 'ch-zuerichsee', bbox: zuerichsee),
        ],
      );
      expect(boxes(notifier.remember(more)), [zuerichsee]);
    });

    test('unreadable stored extents fall back to release v0', () async {
      final c = await withPrefs({'lake_pack_extents': 'garbage'});
      expect(
        c.read(lakePackExtentsProvider).boxes,
        LakePackExtents.releaseV0.boxes,
      );
    });
  });
}
