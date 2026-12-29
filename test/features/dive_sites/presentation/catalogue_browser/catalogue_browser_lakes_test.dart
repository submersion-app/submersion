import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_browse.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_site.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/site_catalogue_address.dart';
import 'package:submersion/features/lake_map/application/lake_offline_providers.dart';
import 'package:submersion/features/lake_map/application/lake_pack_providers.dart';
import 'package:submersion/features/lake_map/application/lake_tile_providers.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_browse_providers.dart';
import 'package:submersion/features/lake_map/presentation/providers/lake_map_providers.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_offline_tile.dart';

import '../../../lake_map/presentation/lake_map_fixtures.dart';
import 'catalogue_browser_harness.dart';

final _site = browseRecord(
  'reef',
  'Testsee Reef',
  kind: CatalogueKind.site,
  code: 'EG',
  country: 'Egypt',
);

LakePackManifest _pack() => lakeManifest(
  waters: [
    lakeWater(),
    lakeWater(id: 'ch-alpha', name: 'Alphasee'),
    lakeWater(id: 'at-zeller', name: 'Zeller See', country: 'AT'),
  ],
);

Future<void> _type(WidgetTester tester, String words) async {
  await tester.enterText(find.byKey(const ValueKey('catalogueSearch')), words);
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('in a build without the lake map, the lakes address shows '
      'the dive sites and offers no lakes', (tester) async {
    await pumpBrowser(
      tester,
      records: [_site],
      location: '/sites/catalogue?section=lakes',
      lakePack: _pack(),
    );

    expect(find.byKey(const ValueKey('catalogueSection_lakes')), findsNothing);
    expect(find.byKey(const ValueKey('catalogueCountry_EG')), findsOneWidget);
    expect(find.byKey(const ValueKey('lakeCatalogueCountry_CH')), findsNothing);
  });

  testWidgets('in a build without the lake map, a lakes address that '
      'names a country lists its dive sites under their own name, not as '
      'lakes', (tester) async {
    await pumpBrowser(
      tester,
      records: [_site],
      location: '/sites/catalogue?section=lakes&country=EG',
      lakePack: _pack(),
    );

    expect(find.text('Dive sites · 1'), findsOneWidget);
    expect(find.textContaining('Lakes'), findsNothing);
  });

  testWidgets('search words in a lake country\'s address narrow its lakes, '
      'and show in its field', (tester) async {
    await pumpBrowser(
      tester,
      location: '/sites/catalogue?section=lakes&country=CH&q=alpha',
      lakesUsable: true,
      lakePack: _pack(),
    );

    expect(find.text('Alphasee'), findsOneWidget);
    expect(find.text('Testsee'), findsNothing);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('lakeCatalogueNarrow')))
          .controller!
          .text,
      'alpha',
    );
  });

  testWidgets('the lakes chip counts the lake pack\'s lakes, and its '
      'section lists their countries', (tester) async {
    await pumpBrowser(
      tester,
      records: [_site],
      location: '/sites/catalogue?section=lakes',
      lakesUsable: true,
      lakePack: _pack(),
    );

    expect(find.text('Lakes · 3'), findsOneWidget);
    expect(
      tester
          .widget<ChoiceChip>(
            find.byKey(const ValueKey('catalogueSection_lakes')),
          )
          .selected,
      isTrue,
    );
    expect(
      find.byKey(const ValueKey('lakeCatalogueCountry_CH')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('lakeCatalogueCountry_AT')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('catalogueCountry_EG')), findsNothing);
  });

  testWidgets('a lake country opens its lakes over the list, under its '
      'name', (tester) async {
    await pumpBrowser(
      tester,
      location: '/sites/catalogue?section=lakes',
      lakesUsable: true,
      lakePack: _pack(),
    );

    await tester.tap(find.byKey(const ValueKey('lakeCatalogueCountry_CH')));
    await tester.pumpAndSettle();

    expect(browserPages(tester), hasLength(2));
    expect(
      shownAddress(tester),
      const SiteCatalogueAddress(
        section: CatalogueSection.lakes,
        country: 'CH',
      ),
    );
    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.text('Switzerland'),
      ),
      findsOneWidget,
    );
    expect(find.byType(LakeOfflineTile), findsNWidgets(2));

    await tester.tap(find.text('Alphasee'));
    await tester.pumpAndSettle();
    expect(find.text('lake map ch-alpha'), findsOneWidget);
  });

  testWidgets('a country with no lakes in the pack shows the lakes section', (
    tester,
  ) async {
    await pumpBrowser(
      tester,
      location: '/sites/catalogue?section=lakes&country=ZZ',
      lakesUsable: true,
      lakePack: _pack(),
    );

    expect(browserPages(tester), hasLength(1));
    expect(
      shownAddress(tester),
      const SiteCatalogueAddress(section: CatalogueSection.lakes),
    );
    expect(
      find.byKey(const ValueKey('lakeCatalogueCountry_CH')),
      findsOneWidget,
    );
  });

  testWidgets('a search lists the matching lakes as its third group', (
    tester,
  ) async {
    await pumpBrowser(
      tester,
      records: [_site],
      lakesUsable: true,
      lakePack: _pack(),
    );

    await _type(tester, 'testsee');

    final sites = tester.getTopLeft(find.text('Dive sites (1)')).dy;
    final lakes = tester.getTopLeft(find.text('Lakes (1)')).dy;
    expect(sites, lessThan(lakes));
    expect(find.byType(LakeOfflineTile), findsOneWidget);
    expect(find.text('Testsee'), findsOneWidget);
    expect(find.text('Alphasee'), findsNothing);

    await tester.tap(find.text('Testsee'));
    await tester.pumpAndSettle();
    expect(find.text('lake map ch-test'), findsOneWidget);
  });

  testWidgets('a search that only lakes match shows them, not "nothing '
      'matches", and a country\'s name finds its lakes', (tester) async {
    await pumpBrowser(
      tester,
      records: [_site],
      lakesUsable: true,
      lakePack: _pack(),
    );

    await _type(tester, 'austria');

    expect(find.text('Lakes (1)'), findsOneWidget);
    expect(find.text('Zeller See'), findsOneWidget);
    expect(find.textContaining('Nothing here matches'), findsNothing);
  });

  testWidgets('more matching lakes than a group shows are cut, and said to '
      'be', (tester) async {
    await pumpBrowser(
      tester,
      lakesUsable: true,
      lakePack: lakeManifest(
        waters: [
          for (var i = 0; i < 60; i++)
            lakeWater(id: 'ch-$i', name: 'Bergsee ${'$i'.padLeft(2, '0')}'),
        ],
      ),
    );

    await _type(tester, 'bergsee');

    expect(find.text('Lakes (50)'), findsOneWidget);
    final cut = find.text(
      'Showing the first 50. Search for something more specific to see '
      'the rest.',
    );
    await tester.scrollUntilVisible(
      cut,
      600,
      scrollable: find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      ),
    );
    expect(find.text('Bergsee 49'), findsOneWidget);
    expect(find.text('Bergsee 50', skipOffstage: false), findsNothing);
  });

  testWidgets('in a build without the lake map a search lists no lakes', (
    tester,
  ) async {
    await pumpBrowser(tester, records: [_site], lakePack: _pack());

    await _type(tester, 'testsee');

    expect(find.text('Dive sites (1)'), findsOneWidget);
    expect(find.textContaining('Lakes ('), findsNothing);
    expect(find.byType(LakeOfflineTile), findsNothing);
  });

  testWidgets('a region in a lakes address is ignored: lakes have none', (
    tester,
  ) async {
    await pumpBrowser(
      tester,
      location: '/sites/catalogue?section=lakes&country=CH&region=Florida',
      lakesUsable: true,
      lakePack: _pack(),
    );

    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.text('Switzerland'),
      ),
      findsOneWidget,
    );
    expect(find.text('Search in Switzerland'), findsOneWidget);
    expect(find.byType(LakeOfflineTile), findsNWidgets(2));
  });

  testWidgets('a wide window asks to choose a site beside dive sites, and '
      'not beside lakes, which open as pages of their own', (tester) async {
    await pumpBrowser(
      tester,
      location: '/sites/catalogue?section=lakes',
      size: kBrowserDesktop,
      lakesUsable: true,
      lakePack: _pack(),
    );
    expect(find.text('Choose a site to see its details.'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('catalogueSection_sites')));
    await tester.pumpAndSettle();
    expect(find.text('Choose a site to see its details.'), findsOneWidget);
  });

  testWidgets('a country whose lakes leave the lake pack while one of its '
      'lake maps is open leaves the map alone, also when the window '
      'changes size, and goes up once it is on top again', (tester) async {
    var pack = _pack();
    final harness = await pumpBrowser(
      tester,
      location: '/sites/catalogue?section=lakes&country=CH',
      lakesUsable: true,
      lakePack: pack,
      lakeScreen: () async => pack,
    );
    await tester.tap(find.text('Alphasee'));
    await tester.pumpAndSettle();
    expect(find.text('lake map ch-alpha'), findsOneWidget);

    // A newer pack with no lake in Switzerland.
    pack = lakeManifest(
      waters: [lakeWater(id: 'at-zeller', name: 'Zeller See', country: 'AT')],
    );
    ProviderScope.containerOf(
      tester.element(find.text('lake map ch-alpha')),
    ).invalidate(lakeScreenManifestProvider);
    await tester.pumpAndSettle();

    // A covered page is not told when a provider changes, but it is still
    // rebuilt when the window changes size or the phone is turned, and it
    // then reads what there is now.
    addTearDown(tester.view.reset);
    for (final width in [500.0, 420.0, 460.0]) {
      tester.view.physicalSize = Size(width, 844);
      await tester.pumpAndSettle();
    }

    expect(find.text('lake map ch-alpha'), findsOneWidget);

    harness.router.pop();
    await tester.pumpAndSettle();

    expect(browserPages(tester), hasLength(1));
    expect(
      shownAddress(tester),
      const SiteCatalogueAddress(section: CatalogueSection.lakes),
    );
  });

  group('on a device that cannot draw the lake map', () {
    // Its lakes still serve the 3D seascape and the depth contours offline,
    // so they must stay downloadable.
    testWidgets('the lakes are still listed, to download them', (tester) async {
      await pumpBrowser(
        tester,
        location: '/sites/catalogue?section=lakes',
        lakesOffered: true,
        lakePack: _pack(),
      );

      expect(
        tester
            .widget<ChoiceChip>(
              find.byKey(const ValueKey('catalogueSection_lakes')),
            )
            .selected,
        isTrue,
      );
      expect(
        find.byKey(const ValueKey('lakeCatalogueCountry_CH')),
        findsOneWidget,
      );
    });

    testWidgets('a lake downloads from its row, and the row opens no map', (
      tester,
    ) async {
      await pumpBrowser(
        tester,
        location: '/sites/catalogue?section=lakes&country=CH',
        lakesOffered: true,
        lakePack: _pack(),
      );

      expect(
        find.byKey(const ValueKey('lakeOfflineDownload_ch-alpha')),
        findsOneWidget,
      );
      await tester.tap(find.text('Alphasee'));
      await tester.pumpAndSettle();
      expect(find.text('lake map ch-alpha'), findsNothing);
      expect(find.byType(LakeOfflineTile), findsNWidgets(2));
    });

    testWidgets('a search lists the matching lakes', (tester) async {
      await pumpBrowser(
        tester,
        records: [_site],
        lakesOffered: true,
        lakePack: _pack(),
      );

      await _type(tester, 'testsee');

      expect(find.text('Lakes (1)'), findsOneWidget);
    });
  });

  group('a lake listed by a search of the whole catalogue', () {
    testWidgets('is read from the device, and the lake pack is not asked '
        'for', (tester) async {
      var asked = 0;
      await pumpBrowser(
        tester,
        records: [_site],
        lakesUsable: true,
        lakePack: _pack(),
        // The real reads of what is on the device, over a lake pack that
        // counts who asks for it: asking is what starts a check of the
        // published release.
        lakeOverridesWith: [
          lakePackManifestProvider.overrideWith((ref) async {
            asked++;
            return _pack();
          }),
          lakeOfflineStoreProvider.overrideWith((ref) async => null),
          lakeSiteCountsProvider.overrideWith((ref) async => const {}),
          lakeDownloadsProvider.overrideWith(RecordingLakeDownloads.new),
        ],
      );

      await _type(tester, 'testsee');

      expect(find.byType(LakeOfflineTile), findsOneWidget);
      expect(
        find.byKey(const ValueKey('lakeOfflineDownload_ch-test')),
        findsOneWidget,
      );
      expect(asked, 0);
    });

    testWidgets('shows its offline copy as the device knows it', (
      tester,
    ) async {
      await pumpBrowser(
        tester,
        records: [_site],
        lakesUsable: true,
        lakePack: _pack(),
        lakeOverridesWith: lakeListOverrides(
          _pack(),
          // What the lakes section would read differs, to show which is.
          offline: const {},
          knownOffline: {'ch-test': LakeOfflineState.current},
        ),
      );

      await _type(tester, 'testsee');

      expect(find.text('Offline · 1 B'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('lakeOfflineRemove_ch-test')),
        findsOneWidget,
      );
    });

    testWidgets('in the lakes section itself reads the lake pack as '
        'before', (tester) async {
      await pumpBrowser(
        tester,
        location: '/sites/catalogue?section=lakes&country=CH',
        lakesUsable: true,
        lakePack: _pack(),
        lakeOverridesWith: lakeListOverrides(
          _pack(),
          offline: {'ch-test': LakeOfflineState.current},
          knownOffline: const {},
        ),
      );

      expect(find.text('Offline · 1 B'), findsOneWidget);
    });
  });
}
