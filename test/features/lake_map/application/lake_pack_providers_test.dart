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

    test('unreadable stored extents fall back to release v0', () async {
      final c = await withPrefs({'lake_pack_extents': 'garbage'});
      expect(
        c.read(lakePackExtentsProvider).boxes,
        LakePackExtents.releaseV0.boxes,
      );
    });
  });
}
