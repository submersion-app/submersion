import 'dart:async';
import 'dart:math' as math;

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

  /// Called at each ask, for a test that watches when the asks are made.
  void Function()? onAsk;

  @override
  LakeWater? waterAt(GeoPoint point, {double? toleranceMeters}) {
    calls++;
    onAsk?.call();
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

  group('lakeCatalogueMatchesProvider', () {
    ProviderContainer containerOf(LakeLocator? known, void Function() onAsk) {
      final container = ProviderContainer(
        overrides: [
          lakeLocatorProvider.overrideWith(() => FixedLakeCoverage(known)),
          lakeScreenManifestProvider.overrideWith((ref) async {
            onAsk();
            return lakeManifest();
          }),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    test('finds lakes in the coverage this device knows, by name or by '
        'country, and asks for no lake pack', () async {
      var asked = 0;
      final container = containerOf(
        lakeLocator(
          lakeManifest(
            waters: [
              lakeWater(),
              lakeWater(id: 'ch-alpha', name: 'Alphasee'),
              lakeWater(id: 'at-zeller', name: 'Zeller See', country: 'AT'),
            ],
          ),
        ),
        () => asked++,
      );
      await container.read(lakeLocatorProvider.future);
      List<String> found(String words) {
        final key = (words: words, language: 'en');
        container.listen(lakeCatalogueMatchesProvider(key), (_, _) {});
        return [
          for (final water in container.read(lakeCatalogueMatchesProvider(key)))
            water.id,
        ];
      }

      expect(found('alpha'), ['ch-alpha']);
      expect(found('austria'), ['at-zeller']);
      expect(found('switzerland'), ['ch-alpha', 'ch-test']);
      // A country named in another language than the app's, as a search
      // of the catalogue's records reads it.
      expect(found('Schweiz'), ['ch-alpha', 'ch-test']);
      expect(found('alphasee switzerland'), ['ch-alpha']);
      // Not by its code, which is only the start of a lake's name being
      // typed: "che" is Switzerland's, and the start of no lake here.
      expect(found('che'), isEmpty);
      expect(found('ch'), isEmpty);
      await container.pump();
      expect(asked, 0);
    });

    test('finds nothing while the device knows no coverage', () async {
      var asked = 0;
      final container = containerOf(null, () => asked++);
      await container.read(lakeLocatorProvider.future);
      const key = (words: 'see', language: 'en');
      container.listen(lakeCatalogueMatchesProvider(key), (_, _) {});

      expect(container.read(lakeCatalogueMatchesProvider(key)), isEmpty);
      await container.pump();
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

    test('a long pass over the sites stops for the app to draw: no more '
        'than a batch of sites is asked about in one go', () async {
      // The turns of the event loop, which is where a frame is drawn.
      var turn = 0;
      final ticker = Timer.periodic(Duration.zero, (_) => turn++);
      addTearDown(ticker.cancel);
      final asksByTurn = <int, int>{};
      final locator = _CountingLocator(lakeManifest())
        ..onAsk = () => asksByTurn[turn] = (asksByTurn[turn] ?? 0) + 1;
      final sites = [
        for (var i = 0; i < 3 * kLakeSiteCountBatch + 10; i++)
          DiveSite(id: 'out$i', name: 'Out $i', location: _atSea),
      ];

      expect(await counts(sites, locator: locator), isEmpty);
      expect(locator.calls, sites.length);
      expect(
        asksByTurn.values.reduce(math.max),
        lessThanOrEqualTo(kLakeSiteCountBatch),
      );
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
