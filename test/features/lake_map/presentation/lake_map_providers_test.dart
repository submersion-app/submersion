import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/data/lake_pack_client.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_map_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import 'lake_map_fixtures.dart';

void main() {
  group('lakeSourcesOf', () {
    test('names the survey and the shore survey, nothing else', () {
      final manifest = lakeManifest();
      final withShore = lakeSourcesOf(manifest, manifest.waters.first);
      expect(withShore.map((s) => s.attribution), ['Survey A', 'Survey B']);
      final bedOnly = lakeSourcesOf(manifest, manifest.waters.last);
      expect(bedOnly.map((s) => s.attribution), ['Survey A']);
    });
  });

  group('lakeCreditOf', () {
    final published = lakeManifest();
    final water = published.waters.first;
    final older = water.copyWith(asset: water.asset.copyWith(sha256: 'b' * 64));
    List<String> credit(LakePackManifest? manifest, LakePackManifest? copy) => [
      for (final s in lakeCreditOf(water, published: manifest, copy: copy))
        s.attribution,
    ];

    test('the published release credits what is read from it', () {
      expect(credit(published, null), ['Survey A', 'Survey B']);
      expect(credit(null, null), isEmpty);
    });

    test('a copy of another revision credits its own survey', () {
      final copy = lakeCopy(older, attribution: 'Old survey');
      expect(credit(published, copy), ['Old survey']);
    });

    test('a copy of the current revision follows the release, which may '
        'correct a credit, and stands in for it while it is unknown', () {
      final copy = lakeCopy(water, attribution: 'Survey A, misspelt');
      expect(credit(published, copy), ['Survey A', 'Survey B']);
      expect(credit(null, copy), ['Survey A, misspelt']);
    });
  });

  group('lakeExaggerationOf', () {
    test('true to scale without an override, the override as set', () {
      expect(lakeExaggerationOf(null), 1.0);
      expect(lakeExaggerationOf(2.5), 2.5);
    });

    test('a stored override the slider cannot set is constrained as in '
        'the seascape', () {
      expect(lakeExaggerationOf(double.nan), 1.0);
      expect(lakeExaggerationOf(40), 10.0);
      expect(lakeExaggerationOf(0), 1.0);
      expect(lakeExaggerationOf(-3), 1.0);
    });
  });

  group('lakeScreenManifestProvider', () {
    test('answers from the coverage known on the device', () async {
      final container = ProviderContainer(
        overrides: [lakeCoverage(lakeManifest())],
      );
      addTearDown(container.dispose);
      final manifest = await container.read(lakeScreenManifestProvider.future);
      expect(
        manifest?.waters.map((w) => w.id),
        unorderedEquals(['ch-alpha', 'ch-test']),
      );
    });

    test('with none known, an unreachable pack is an error', () async {
      var requests = 0;
      final container = ProviderContainer(
        overrides: [
          lakePackCoverageStoreProvider.overrideWith((ref) async => null),
          lakePackClientProvider.overrideWithValue(
            LakePackClient(
              client: MockClient((_) async {
                requests++;
                throw http.ClientException('offline');
              }),
              url: Uri.parse('https://example.org/manifest.json'),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      await expectLater(
        container.read(lakeScreenManifestProvider.future),
        throwsA(isA<LakePackException>()),
      );
      // A retry asks the pack again at once, not after the background
      // resolver's wait.
      final before = requests;
      container.invalidate(lakeScreenManifestProvider);
      await expectLater(
        container.read(lakeScreenManifestProvider.future),
        throwsA(isA<LakePackException>()),
      );
      expect(requests, greaterThan(before));
    });

    test('a refused request is an error too, not "no lake data"', () async {
      final container = ProviderContainer(
        overrides: [
          lakePackCoverageStoreProvider.overrideWith((ref) async => null),
          lakePackClientProvider.overrideWithValue(
            LakePackClient(
              client: MockClient((_) async => http.Response('', 403)),
              url: Uri.parse('https://example.org/manifest.json'),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      await expectLater(
        container.read(lakeScreenManifestProvider.future),
        throwsA(isA<LakePackException>()),
      );
    });
  });

  group('lakeWaterProvider', () {
    test('shows a network failure at once', () async {
      // Not retried in the background: a retried failure stays loading,
      // which left the lake map on a spinner while the diver was offline.
      final container = ProviderContainer(
        overrides: [
          lakePackCoverageStoreProvider.overrideWith((ref) async => null),
          lakePackClientProvider.overrideWithValue(
            LakePackClient(
              client: MockClient(
                (_) async => throw http.ClientException('offline'),
              ),
              url: Uri.parse('https://example.org/manifest.json'),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      final error = Completer<Object>();
      final sub = container.listen(lakeWaterProvider('ch-alpha'), (_, next) {
        if (next.hasError && !error.isCompleted) error.complete(next.error!);
      }, fireImmediately: true);
      addTearDown(sub.close);
      expect(
        await error.future.timeout(const Duration(seconds: 5)),
        isA<LakePackException>(),
      );
    });

    test('finds a water by id, null for an unknown one or no pack', () async {
      final container = ProviderContainer(
        overrides: [
          lakeScreenManifestProvider.overrideWith(
            (ref) async => lakeManifest(),
          ),
        ],
      );
      addTearDown(container.dispose);
      final water = await container.read(lakeWaterProvider('ch-alpha').future);
      expect(water?.name, 'Alphasee');
      expect(await container.read(lakeWaterProvider('ch-gone').future), isNull);

      final empty = ProviderContainer(
        overrides: [
          lakeScreenManifestProvider.overrideWith((ref) async => null),
        ],
      );
      addTearDown(empty.dispose);
      expect(await empty.read(lakeWaterProvider('ch-test').future), isNull);
    });
  });

  group('lakeSitesProvider', () {
    test(
      'keeps the sites in the lake, drops others and unplaced ones',
      () async {
        final manifest = lakeManifest();
        final container = ProviderContainer(
          overrides: [
            lakeCoverage(manifest),
            sitesProvider.overrideWith(
              (ref) async => const [
                DiveSite(id: 'in', name: 'In', location: GeoPoint(47.05, 9.05)),
                DiveSite(id: 'out', name: 'Out', location: GeoPoint(46.0, 8.0)),
                DiveSite(id: 'none', name: 'No position'),
              ],
            ),
          ],
        );
        addTearDown(container.dispose);
        final sites = await container.read(lakeSitesProvider('ch-test').future);
        expect(sites.map((s) => s.id), ['in']);
      },
    );

    test('without a locator there are no sites', () async {
      final container = ProviderContainer(overrides: [lakeCoverage(null)]);
      addTearDown(container.dispose);
      expect(
        await container.read(lakeSitesProvider('ch-test').future),
        isEmpty,
      );
    });
  });

  group('LakeMapControlsNotifier', () {
    Future<(ProviderContainer, SharedPreferences)> setUpWith(
      Map<String, Object> stored,
    ) async {
      SharedPreferences.setMockInitialValues(stored);
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);
      return (container, prefs);
    }

    test('defaults: looking reversed, grabbing not', () async {
      final (container, _) = await setUpWith({});
      final controls = container.read(lakeMapControlsNotifierProvider);
      expect(controls.invertX, isTrue);
      expect(controls.invertY, isTrue);
      expect(controls.invertGrab, isFalse);
    });

    test('reads stored choices and stores new ones', () async {
      final (container, prefs) = await setUpWith({'lake_map_invert_x': false});
      expect(container.read(lakeMapControlsNotifierProvider).invertX, isFalse);
      await container
          .read(lakeMapControlsNotifierProvider.notifier)
          .update(const LakeMapControls(invertGrab: true));
      expect(prefs.getBool('lake_map_invert_x'), isTrue);
      expect(prefs.getBool('lake_map_invert_grab'), isTrue);
      expect(
        container.read(lakeMapControlsNotifierProvider).invertGrab,
        isTrue,
      );
    });
  });
}
