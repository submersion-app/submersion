import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_browse.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_site.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/catalogue_browser_record_row.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/site_catalogue_address.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/site_catalogue_browser_page.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/site_catalogue_browser_providers.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_catalogue_providers.dart';

import 'catalogue_browser_harness.dart';

/// [count] wrecks of one country, the first [inFlorida] of them in
/// Florida, the next [inJersey] in New Jersey and the rest in no region.
List<CatalogueSite> _wrecks(
  int count, {
  int inFlorida = 0,
  int inJersey = 0,
  String code = 'US',
  String country = 'United States',
}) => [
  for (var i = 0; i < count; i++)
    browseRecord(
      '$code$i',
      'Wreck ${'$i'.padLeft(4, '0')}',
      code: code,
      country: country,
      region: i < inFlorida
          ? 'Florida'
          : i < inFlorida + inJersey
          ? 'New Jersey'
          : null,
    ),
];

Finder get _rows => find.byType(CatalogueBrowserRecordRow, skipOffstage: false);

void main() {
  group('catalogueShowsRegions', () {
    const florida = CatalogueRegionCount(region: 'Florida', count: 30);
    const unnamed = CatalogueRegionCount(count: 21);

    test('a country of 50 records lists them, however they are spread', () {
      expect(catalogueShowsRegions(50, const [florida, unnamed]), isFalse);
    });

    test('a country of 51 records with a named region lists its regions', () {
      expect(catalogueShowsRegions(51, const [florida, unnamed]), isTrue);
    });

    test('a country whose records all share one region lists them: a '
        'list of one region is no choice', () {
      expect(
        catalogueShowsRegions(82, const [
          CatalogueRegionCount(region: 'Sark', count: 82),
        ]),
        isFalse,
      );
    });

    test('a country whose records name no region lists them, however '
        'many', () {
      expect(
        catalogueShowsRegions(5000, const [CatalogueRegionCount(count: 5000)]),
        isFalse,
      );
    });
  });

  testWidgets('a country of more than 50 records lists its regions by name '
      'under its name, the records with no region last', (tester) async {
    await pumpBrowser(
      tester,
      records: _wrecks(51, inFlorida: 30, inJersey: 15),
      location: '/sites/catalogue?section=wrecks&country=US',
    );

    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.text('United States'),
      ),
      findsOneWidget,
    );
    expect(find.text('Wrecks and reefs · 51'), findsOneWidget);
    double top(String region) =>
        tester.getTopLeft(find.byKey(ValueKey('catalogueRegion_$region'))).dy;
    expect(top('Florida'), lessThan(top('New Jersey')));
    expect(top('New Jersey'), lessThan(top(kCatalogueOther)));
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('catalogueRegion_Florida')),
        matching: find.text('30'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('catalogueRegion_other')),
        matching: find.text('Other'),
      ),
      findsOneWidget,
    );
    expect(_rows, findsNothing);
  });

  testWidgets('a region opens its records over the list of regions', (
    tester,
  ) async {
    await pumpBrowser(
      tester,
      records: _wrecks(51, inFlorida: 3, inJersey: 15),
      location: '/sites/catalogue?section=wrecks&country=US',
    );

    await tester.tap(find.byKey(const ValueKey('catalogueRegion_Florida')));
    await tester.pumpAndSettle();

    expect(browserPages(tester), hasLength(2));
    expect(
      shownAddress(tester),
      const SiteCatalogueAddress(
        section: CatalogueSection.wrecks,
        country: 'US',
        region: 'Florida',
      ),
    );
    expect(
      find.descendant(of: find.byType(AppBar), matching: find.text('Florida')),
      findsOneWidget,
    );
    expect(find.byType(CatalogueBrowserRecordRow), findsNWidgets(3));
    expect(find.text('Search in Florida'), findsOneWidget);
  });

  testWidgets('a country of 50 records lists them, with no regions', (
    tester,
  ) async {
    await pumpBrowser(
      tester,
      records: _wrecks(50, inFlorida: 30),
      location: '/sites/catalogue?section=wrecks&country=US',
    );

    expect(find.byKey(const ValueKey('catalogueRegion_Florida')), findsNothing);
    expect(find.text('Wreck 0000'), findsOneWidget);
    expect(find.text('Search in United States'), findsOneWidget);
    expect(find.text('Wrecks and reefs · 50'), findsOneWidget);
  });

  testWidgets('the records with no country are listed under "Other"', (
    tester,
  ) async {
    await pumpBrowser(
      tester,
      records: [
        browseRecord('lost', 'Mystery', code: null, country: null),
        ..._wrecks(3),
      ],
      location: '/sites/catalogue?section=wrecks&country=other',
    );

    expect(
      find.descendant(of: find.byType(AppBar), matching: find.text('Other')),
      findsOneWidget,
    );
    expect(find.byType(CatalogueBrowserRecordRow), findsOneWidget);
    expect(find.text('Mystery'), findsOneWidget);
  });

  testWidgets('the records with no region are listed under "Other"', (
    tester,
  ) async {
    await pumpBrowser(
      tester,
      records: _wrecks(51, inFlorida: 49),
      location: '/sites/catalogue?section=wrecks&country=US&region=other',
    );

    expect(
      find.descendant(of: find.byType(AppBar), matching: find.text('Other')),
      findsOneWidget,
    );
    expect(find.byType(CatalogueBrowserRecordRow), findsNWidgets(2));
    expect(find.text('Wreck 0049'), findsOneWidget);
  });

  testWidgets('a country the catalogue does not hold shows the section', (
    tester,
  ) async {
    await pumpBrowser(
      tester,
      records: _wrecks(3),
      location: '/sites/catalogue?section=wrecks&country=ZZ',
    );

    expect(browserPages(tester), hasLength(1));
    expect(
      shownAddress(tester),
      const SiteCatalogueAddress(section: CatalogueSection.wrecks),
    );
    expect(find.byKey(const ValueKey('catalogueCountry_US')), findsOneWidget);
  });

  testWidgets('a region the country does not hold shows the country', (
    tester,
  ) async {
    await pumpBrowser(
      tester,
      records: _wrecks(51, inFlorida: 30),
      location: '/sites/catalogue?section=wrecks&country=US&region=Atlantis',
    );

    expect(browserPages(tester), hasLength(1));
    expect(
      shownAddress(tester),
      const SiteCatalogueAddress(
        section: CatalogueSection.wrecks,
        country: 'US',
      ),
    );
    expect(
      find.byKey(const ValueKey('catalogueRegion_Florida')),
      findsOneWidget,
    );
  });

  testWidgets('a region the catalogue does not hold yet is waited for '
      'while the catalogue is being imported and read again, and not '
      'left for the country', (tester) async {
    // An update whose catalogue adds a region: until its import lands,
    // the country's regions are the old catalogue's.
    final slow = SlowSiteCatalogueBrowse(_wrecks(51, inFlorida: 30));
    await pumpBrowser(
      tester,
      importing: true,
      browseWith: slow,
      location: '/sites/catalogue?section=wrecks&country=US&region=Texas',
      settle: false,
    );
    const region = SiteCatalogueAddress(
      section: CatalogueSection.wrecks,
      country: 'US',
      region: 'Texas',
    );
    expect(shownAddress(tester), region);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(SiteCatalogueBrowserPage)),
    );
    slow
      ..gate = Completer<void>()
      ..sites = [
        ..._wrecks(51, inFlorida: 30),
        browseRecord('tx', 'Texas Tower', region: 'Texas'),
      ];
    container.read(siteCatalogueRevisionProvider.notifier).state++;
    container.read(siteCatalogueImportingProvider.notifier).state = false;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(shownAddress(tester), region, reason: 'still being read');

    slow.gate!.complete();
    await tester.pumpAndSettle();

    expect(shownAddress(tester), region);
    expect(find.text('Texas Tower'), findsOneWidget);
  });

  testWidgets('a region of thousands builds only the rows on screen', (
    tester,
  ) async {
    await pumpBrowser(
      tester,
      records: _wrecks(5000, inFlorida: 5000),
      location: '/sites/catalogue?section=wrecks&country=US&region=Florida',
    );

    expect(find.text('Wrecks and reefs · 5,000'), findsOneWidget);
    expect(find.text('Wreck 0000'), findsOneWidget);
    expect(_rows.evaluate().length, lessThan(40));
  });

  testWidgets('words narrow the list once the diver stops typing, and '
      'words that match nothing say so', (tester) async {
    await pumpBrowser(
      tester,
      records: [
        browseRecord('a', 'Pinnacle Wreck', region: 'Florida'),
        browseRecord('b', 'Pinta', region: 'Florida'),
        browseRecord('c', 'Spiegel Grove', region: 'Florida'),
      ],
      location: '/sites/catalogue?section=wrecks&country=US',
    );
    expect(find.byType(CatalogueBrowserRecordRow), findsNWidgets(3));

    await tester.enterText(find.byType(TextField), 'pin');
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      find.byType(CatalogueBrowserRecordRow),
      findsNWidgets(3),
      reason: 'not read on every keystroke',
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.byType(CatalogueBrowserRecordRow), findsNWidgets(2));
    expect(find.text('Spiegel Grove'), findsNothing);

    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.byType(CatalogueBrowserRecordRow), findsNothing);
    expect(find.text('Nothing here matches "zzz".'), findsOneWidget);
  });

  testWidgets('a country whose records all share one region lists its '
      'records, not a list of one region', (tester) async {
    await pumpBrowser(
      tester,
      records: _wrecks(60, inFlorida: 60),
      location: '/sites/catalogue?section=wrecks&country=US',
    );

    expect(find.byKey(const ValueKey('catalogueRegion_Florida')), findsNothing);
    expect(find.text('Wreck 0000'), findsOneWidget);
    expect(find.text('Wrecks and reefs · 60'), findsOneWidget);
  });

  testWidgets('a country opened while the catalogue is still being '
      'imported waits for it, and for the read the import starts, and does '
      'not leave for the level above', (tester) async {
    // A read that takes longer than a frame, as a real one does: when the
    // import lands the page is built with the old, empty answer still in
    // hand and the new read under way.
    final slow = SlowSiteCatalogueBrowse();
    await pumpBrowser(
      tester,
      importing: true,
      browseWith: slow,
      location: '/sites/catalogue?section=wrecks&country=US',
      settle: false,
    );
    const country = SiteCatalogueAddress(
      section: CatalogueSection.wrecks,
      country: 'US',
    );
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(shownAddress(tester), country);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(SiteCatalogueBrowserPage)),
    );
    slow
      ..gate = Completer<void>()
      ..sites = _wrecks(3);
    container.read(siteCatalogueRevisionProvider.notifier).state++;
    container.read(siteCatalogueImportingProvider.notifier).state = false;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(shownAddress(tester), country, reason: 'still being read');
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    slow.gate!.complete();
    await tester.pumpAndSettle();

    expect(find.byType(CatalogueBrowserRecordRow), findsNWidgets(3));
    expect(browserPages(tester), hasLength(1));
  });

  testWidgets('words typed after words that matched nothing are not said '
      'to match nothing before they are searched for', (tester) async {
    final records = [
      browseRecord('a', 'Pinnacle Wreck'),
      browseRecord('b', 'Pinta'),
    ];
    final slow = SlowSiteCatalogueBrowse(records);
    await pumpBrowser(
      tester,
      records: records,
      browseWith: slow,
      location: '/sites/catalogue?section=wrecks&country=US',
    );
    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text('Nothing here matches "zzz".'), findsOneWidget);

    slow.gate = Completer<void>();
    await tester.enterText(find.byType(TextField), 'pin');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();

    expect(find.textContaining('Nothing here matches'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    slow.gate!.complete();
    await tester.pumpAndSettle();
    expect(find.byType(CatalogueBrowserRecordRow), findsNWidgets(2));
  });

  testWidgets('search words in a country\'s address narrow its list, and '
      'show in its field', (tester) async {
    await pumpBrowser(
      tester,
      records: [
        browseRecord('a', 'Pinnacle Wreck'),
        browseRecord('b', 'Pinta'),
        browseRecord('c', 'Spiegel Grove'),
      ],
      location: '/sites/catalogue?section=wrecks&country=US&q=pin',
    );

    expect(find.byType(CatalogueBrowserRecordRow), findsNWidgets(2));
    expect(find.text('Spiegel Grove'), findsNothing);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'pin',
    );
  });

  testWidgets('a country that vanishes from the catalogue while another '
      'page is open over it leaves that page alone, also when the window '
      'changes size, and goes up a level once it is on top again', (
    tester,
  ) async {
    final harness = await pumpBrowser(
      tester,
      records: _wrecks(3),
      mine: const [DiveSite(id: 'mine', name: 'Mine', catalogueId: 'US0')],
      location: '/sites/catalogue?section=wrecks&country=US',
    );
    await tester.tap(find.byKey(const ValueKey('catalogueRecord_US0')));
    await tester.pumpAndSettle();
    expect(find.text('own site mine'), findsOneWidget);

    // The catalogue no longer holds the country: a newer catalogue, or a
    // read that failed and answered as an empty one.
    final container = ProviderScope.containerOf(
      tester.element(find.text('own site mine')),
    );
    harness.browse.sites = [
      browseRecord('eg', 'Thistlegorm', code: 'EG', country: 'Egypt'),
    ];
    container.read(siteCatalogueRevisionProvider.notifier).state++;
    await tester.pumpAndSettle();

    // A covered page is not told when a provider changes, but it is still
    // rebuilt when the window changes size or the phone is turned, and it
    // then reads what there is now.
    addTearDown(tester.view.reset);
    for (final width in [500.0, 420.0, 460.0]) {
      tester.view.physicalSize = Size(width, 844);
      await tester.pumpAndSettle();
    }

    expect(
      find.text('own site mine'),
      findsOneWidget,
      reason: 'the page on top is not the browser\'s to replace',
    );

    harness.router.pop();
    await tester.pumpAndSettle();

    expect(browserPages(tester), hasLength(1));
    expect(
      shownAddress(tester),
      const SiteCatalogueAddress(section: CatalogueSection.wrecks),
    );
    expect(find.byKey(const ValueKey('catalogueCountry_EG')), findsOneWidget);
  });

  group('search words in the address of a country that lists its regions', () {
    final records = [
      ..._wrecks(51, inFlorida: 30, inJersey: 15),
      browseRecord('r1', 'Molasses Reef', region: 'Florida'),
      browseRecord('r2', 'Shark River Reef', region: 'New Jersey'),
      browseRecord('r3', 'Lost Reef'),
    ];

    testWidgets('open on the matching records of the whole country, not on '
        'its regions', (tester) async {
      await pumpBrowser(
        tester,
        records: records,
        location: '/sites/catalogue?section=wrecks&country=US&q=reef',
      );

      expect(
        find.byKey(const ValueKey('catalogueRegion_Florida')),
        findsNothing,
      );
      expect(find.byType(CatalogueBrowserRecordRow), findsNWidgets(3));
      expect(find.text('Molasses Reef'), findsOneWidget);
      expect(find.text('Shark River Reef'), findsOneWidget);
      expect(find.text('Lost Reef'), findsOneWidget);
      expect(find.text('Wrecks and reefs · 3'), findsOneWidget);
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller!.text, 'reef');
      expect(field.decoration!.hintText, 'Search in United States');
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.text('United States'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('that match nothing in the country say so, and do not fall '
        'back to its regions', (tester) async {
      await pumpBrowser(
        tester,
        records: records,
        location: '/sites/catalogue?section=wrecks&country=US&q=zzz',
      );

      expect(
        find.byKey(const ValueKey('catalogueRegion_Florida')),
        findsNothing,
      );
      expect(find.text('Nothing here matches "zzz".'), findsOneWidget);
    });

    testWidgets('that are blank leave the country to its regions', (
      tester,
    ) async {
      await pumpBrowser(
        tester,
        records: records,
        location: '/sites/catalogue?section=wrecks&country=US&q=%20%20',
      );

      expect(
        find.byKey(const ValueKey('catalogueRegion_Florida')),
        findsOneWidget,
      );
      expect(find.byType(CatalogueBrowserRecordRow), findsNothing);
    });
  });
}
