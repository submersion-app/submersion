import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_browse.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_site.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/site_catalogue_address.dart';
import 'package:submersion/features/lake_map/domain/entities/lake_pack_manifest.dart';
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
  testWidgets('where the lake map cannot be drawn, the lakes address shows '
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

  testWidgets('where the lake map cannot be drawn a search lists no lakes', (
    tester,
  ) async {
    await pumpBrowser(tester, records: [_site], lakePack: _pack());

    await _type(tester, 'testsee');

    expect(find.text('Dive sites (1)'), findsOneWidget);
    expect(find.textContaining('Lakes ('), findsNothing);
    expect(find.byType(LakeOfflineTile), findsNothing);
  });
}
