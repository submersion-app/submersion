import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_providers.dart';
import 'package:submersion/features/lake_map/application/lake_offline_providers.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/domain/services/lake_locator.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_browse_providers.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_map_providers.dart';

import 'lake_map_fixtures.dart';

/// A locator over the fixture's one outlined lake (ch-test, 47.0 to 47.1
/// north, 9.0 to 9.1 east) that counts how often it is asked.
class _CountingLocator extends LakeLocator {
  _CountingLocator(LakePackManifest manifest)
    : super(
        manifest: manifest,
        outlines: [lakeLocator(manifest).outlineOf('ch-test')!],
      );

  int calls = 0;

  @override
  LakeWater? waterAt(GeoPoint point, {double? toleranceMeters}) {
    calls++;
    return super.waterAt(point, toleranceMeters: toleranceMeters);
  }
}

const _inLake = GeoPoint(47.05, 9.05);
const _atSea = GeoPoint(10, 10);

void main() {
  group('lakeCatalogueCountProvider', () {
    test('counts the lakes of the coverage this device knows, and asks for '
        'no lake pack', () async {
      var asked = 0;
      final container = ProviderContainer(
        overrides: [
          lakeLocatorProvider.overrideWith(
            () => FixedLakeCoverage(lakeLocator(lakeManifest())),
          ),
          lakeScreenManifestProvider.overrideWith((ref) async {
            asked++;
            return lakeManifest();
          }),
        ],
      );
      addTearDown(container.dispose);
      container.listen(lakeCatalogueCountProvider, (_, _) {});
      await container.read(lakeLocatorProvider.future);
      await container.pump();

      expect(container.read(lakeCatalogueCountProvider), 2);
      expect(asked, 0);
    });

    test('is unknown while the device knows no coverage', () async {
      var asked = 0;
      final container = ProviderContainer(
        overrides: [
          lakeLocatorProvider.overrideWith(() => FixedLakeCoverage(null)),
          lakeScreenManifestProvider.overrideWith((ref) async {
            asked++;
            return lakeManifest();
          }),
        ],
      );
      addTearDown(container.dispose);
      container.listen(lakeCatalogueCountProvider, (_, _) {});
      await container.read(lakeLocatorProvider.future);
      await container.pump();

      expect(container.read(lakeCatalogueCountProvider), isNull);
      expect(asked, 0);
    });
  });

  group('lakeSiteCountsProvider', () {
    Future<Map<String, int>> counts(
      List<DiveSite> sites, {
      LakeLocator? locator,
    }) {
      final container = ProviderContainer(
        overrides: [
          lakeLocatorProvider.overrideWith(() => FixedLakeCoverage(locator)),
          sitesProvider.overrideWith((ref) async => sites),
        ],
      );
      addTearDown(container.dispose);
      return container.read(lakeSiteCountsProvider.future);
    }

    test('counts the diver\'s located sites in each lake, asking the lake '
        'pack once per site', () async {
      final locator = _CountingLocator(lakeManifest());
      final sites = [
        for (var i = 0; i < 1200; i++)
          DiveSite(id: 'in$i', name: 'In $i', location: _inLake),
        for (var i = 0; i < 800; i++)
          DiveSite(id: 'out$i', name: 'Out $i', location: _atSea),
      ];

      expect(await counts(sites, locator: locator), {'ch-test': 1200});
      expect(locator.calls, 2000);
    });

    test('a site with no location is in no lake', () async {
      final locator = _CountingLocator(lakeManifest());

      expect(
        await counts(const [
          DiveSite(id: 'a', name: 'Placed', location: _inLake),
          DiveSite(id: 'b', name: 'Unplaced'),
        ], locator: locator),
        {'ch-test': 1},
      );
      expect(locator.calls, 1);
    });

    test('with no lake pack no site is in a lake', () async {
      expect(
        await counts(const [
          DiveSite(id: 'a', name: 'Placed', location: _inLake),
        ]),
        isEmpty,
      );
    });
  });

  group('lakeCountryOfflineProvider', () {
    Future<ProviderContainer> containerOf({
      Map<String, LakeOfflineState> offline = const {},
      Map<String, int> partial = const {},
      Map<String, LakeDownloadProgress> running = const {},
    }) async {
      final container = ProviderContainer(
        overrides: lakeListOverrides(
          lakeManifest(
            waters: [
              lakeWater(),
              lakeWater(id: 'ch-alpha', name: 'Alphasee'),
              lakeWater(id: 'ch-beta', name: 'Betasee'),
              lakeWater(
                id: 'ch-border',
                name: 'Bodensee',
                otherCountries: const ['DE'],
              ),
              lakeWater(id: 'at-zeller', name: 'Zeller See', country: 'AT'),
            ],
          ),
          offline: offline,
          partial: partial,
          downloads: RecordingLakeDownloads(running),
        ),
      );
      addTearDown(container.dispose);
      for (final code in ['CH', 'DE', 'AT']) {
        container.listen(lakeCountryOfflineProvider(code), (_, _) {});
      }
      await container.pump();
      await container.pump();
      return container;
    }

    test(
      'a country with nothing on the device has nothing to report',
      () async {
        final container = await containerOf();

        expect(container.read(lakeCountryOfflineProvider('CH')), (
          offline: 0,
          unfinished: 0,
        ));
      },
    );

    test('counts the lakes kept offline, and apart from them the downloads '
        'stopped or running', () async {
      final container = await containerOf(
        offline: const {
          'ch-test': LakeOfflineState.current,
          'at-zeller': LakeOfflineState.outdated,
        },
        partial: const {'ch-alpha': 512},
        running: const {'ch-beta': LakeDownloadProgress(1, 2)},
      );

      expect(container.read(lakeCountryOfflineProvider('CH')), (
        offline: 1,
        unfinished: 2,
      ));
      expect(container.read(lakeCountryOfflineProvider('AT')), (
        offline: 1,
        unfinished: 0,
      ));
    });

    test('a border lake counts in each of its countries', () async {
      final container = await containerOf(
        offline: const {'ch-border': LakeOfflineState.current},
      );

      expect(container.read(lakeCountryOfflineProvider('CH')).offline, 1);
      expect(container.read(lakeCountryOfflineProvider('DE')).offline, 1);
    });

    test('a stopped download of a lake that also has an older copy is not '
        'counted twice', () async {
      final container = await containerOf(
        offline: const {'ch-test': LakeOfflineState.outdated},
        partial: const {'ch-test': 512},
      );

      expect(container.read(lakeCountryOfflineProvider('CH')), (
        offline: 1,
        unfinished: 0,
      ));
    });
  });
}
