import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:submersion/core/constants/map_style.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/domain/services/lake_locator.dart';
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

  group('lakeImageryClientProvider', () {
    test('follows the map style, and leaves the nautical chart out', () async {
      final container = ProviderContainer(
        overrides: [
          settingsProvider.overrideWith((ref) => _MapStyleSettings()),
        ],
      );
      addTearDown(container.dispose);
      final sub = container.listen(lakeImageryClientProvider, (_, _) {});
      addTearDown(sub.close);
      expect(sub.read()?.style, const AppSettings().mapStyle);

      final settings = container.read(settingsProvider.notifier);
      await settings.setMapStyle(MapStyle.esriSatellite);
      expect(sub.read()?.style, MapStyle.esriSatellite);

      await settings.setMapStyle(MapStyle.nautical);
      expect(sub.read(), isNull, reason: 'the ocean chart has no data inland');
    });
  });

  group('lakeWaterProvider', () {
    test('finds a water by id, null for an unknown one or no pack', () async {
      final container = ProviderContainer(
        overrides: [
          lakePackManifestProvider.overrideWith((ref) async => lakeManifest()),
        ],
      );
      addTearDown(container.dispose);
      final water = await container.read(lakeWaterProvider('ch-alpha').future);
      expect(water?.name, 'Alphasee');
      expect(await container.read(lakeWaterProvider('ch-gone').future), isNull);

      final empty = ProviderContainer(
        overrides: [lakePackManifestProvider.overrideWith((ref) async => null)],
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
            lakeLocatorProvider.overrideWith(
              (ref) async => lakeLocator(manifest),
            ),
            lakeKeptLocatorProvider.overrideWith((ref) async => null),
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
        // Kept alive as a page keeps it: it answers again once the pack
        // has loaded.
        container.listen(lakeSitesProvider('ch-test'), (_, _) {});
        await container.read(lakeLocatorProvider.future);
        final sites = await container.read(lakeSitesProvider('ch-test').future);
        expect(sites.map((s) => s.id), ['in']);
      },
    );

    test('while the pack is still loading, the kept copy places the sites, '
        'so a lake view never waits for the network', () async {
      final container = ProviderContainer(
        overrides: [
          // The release endpoint has not answered.
          lakeLocatorProvider.overrideWith(
            (ref) => Completer<LakeLocator?>().future,
          ),
          lakeKeptLocatorProvider.overrideWith(
            (ref) async => lakeLocator(lakeManifest()),
          ),
          sitesProvider.overrideWith(
            (ref) async => const [
              DiveSite(id: 'in', name: 'In', location: GeoPoint(47.05, 9.05)),
            ],
          ),
        ],
      );
      addTearDown(container.dispose);
      final sites = await container
          .read(lakeSitesProvider('ch-test').future)
          .timeout(const Duration(seconds: 5));
      expect(sites.map((s) => s.id), ['in']);
    });

    test('without a locator there are no sites', () async {
      final container = ProviderContainer(
        overrides: [
          lakeLocatorProvider.overrideWith((ref) async => null),
          lakeKeptLocatorProvider.overrideWith((ref) async => null),
        ],
      );
      addTearDown(container.dispose);
      container.listen(lakeSitesProvider('ch-test'), (_, _) {});
      await container.read(lakeLocatorProvider.future);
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

class _MapStyleSettings extends StateNotifier<AppSettings>
    implements SettingsNotifier {
  _MapStyleSettings() : super(const AppSettings());

  @override
  Future<void> setMapStyle(MapStyle style) async =>
      state = state.copyWith(mapStyle: style);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
