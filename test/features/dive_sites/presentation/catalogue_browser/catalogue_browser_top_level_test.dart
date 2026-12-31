import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_browse.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_site.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/site_catalogue_address.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/site_catalogue_browser_page.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_catalogue_providers.dart';

import 'catalogue_browser_harness.dart';

final _records = [
  browseRecord('w1', 'Andrea Doria', region: 'New Jersey'),
  browseRecord('w2', 'Spiegel Grove', region: 'Florida'),
  browseRecord('w3', 'Thistlegorm', code: 'EG', country: 'Egypt'),
  browseRecord('w4', 'Mystery', code: null, country: null),
  browseRecord(
    's1',
    'Blue Heron Bridge',
    kind: CatalogueKind.site,
    region: 'Florida',
  ),
];

ChoiceChip _chip(WidgetTester tester, CatalogueSection section) =>
    tester.widget<ChoiceChip>(
      find.byKey(ValueKey('catalogueSection_${section.name}')),
    );

void main() {
  testWidgets('is titled and lists the dive sites section first', (
    tester,
  ) async {
    await pumpBrowser(tester, records: _records);

    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.text('Site catalogue'),
      ),
      findsOneWidget,
    );
    expect(_chip(tester, CatalogueSection.sites).selected, isTrue);
    expect(find.text('Dive sites · 1'), findsOneWidget);
    expect(find.text('Wrecks and reefs · 4'), findsOneWidget);
    expect(find.text('Search the catalogue'), findsOneWidget);
  });

  testWidgets('while the bundled catalogue is being imported for the first '
      'time the chips name their sections without a count of none', (
    tester,
  ) async {
    await pumpBrowser(tester, importing: true, settle: false);

    expect(find.text('Dive sites'), findsOneWidget);
    expect(find.text('Wrecks and reefs'), findsOneWidget);
    expect(find.textContaining('· 0'), findsNothing);
  });

  testWidgets('a catalogue that holds nothing, with no import under way, '
      'says so on its chips too', (tester) async {
    await pumpBrowser(tester);

    expect(find.text('Dive sites · 0'), findsOneWidget);
    expect(find.text('Wrecks and reefs · 0'), findsOneWidget);
  });

  testWidgets('offers the lakes only where the lake map can be drawn', (
    tester,
  ) async {
    await pumpBrowser(tester, records: _records);
    expect(find.byKey(const ValueKey('catalogueSection_lakes')), findsNothing);
    expect(find.byType(ChoiceChip), findsNWidgets(2));
  });

  testWidgets('offers the lakes where the lake map can be drawn', (
    tester,
  ) async {
    await pumpBrowser(tester, records: _records, lakesUsable: true);

    expect(find.byType(ChoiceChip), findsNWidgets(3));
    expect(_chip(tester, CatalogueSection.lakes).selected, isFalse);
  });

  testWidgets('the chosen section is the one the address names', (
    tester,
  ) async {
    await pumpBrowser(
      tester,
      records: _records,
      location: '/sites/catalogue?section=wrecks',
    );

    expect(_chip(tester, CatalogueSection.wrecks).selected, isTrue);
    expect(_chip(tester, CatalogueSection.sites).selected, isFalse);
  });

  testWidgets('lists the section\'s countries by name with their counts, '
      'the records with no country last', (tester) async {
    await pumpBrowser(
      tester,
      records: _records,
      location: '/sites/catalogue?section=wrecks',
    );

    double top(String code) =>
        tester.getTopLeft(find.byKey(ValueKey('catalogueCountry_$code'))).dy;
    expect(top('EG'), lessThan(top('US')));
    expect(top('US'), lessThan(top(kCatalogueOther)));
    expect(find.text('Egypt'), findsOneWidget);
    expect(find.text('United States'), findsOneWidget);
    expect(find.text('Other'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('catalogueCountry_US')),
        matching: find.text('2'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('a country of one record and one of thousands both show '
      'their count', (tester) async {
    await pumpBrowser(
      tester,
      location: '/sites/catalogue?section=wrecks',
      records: [
        browseRecord('only', 'Thistlegorm', code: 'EG', country: 'Egypt'),
        for (var i = 0; i < 7202; i++) browseRecord('us$i', 'Wreck $i'),
      ],
    );

    expect(
      find.descendant(
        of: find.byKey(const ValueKey('catalogueCountry_EG')),
        matching: find.text('1'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('catalogueCountry_US')),
        matching: find.text('7,202'),
      ),
      findsOneWidget,
    );
    expect(find.text('Wrecks and reefs · 7,203'), findsOneWidget);
  });

  testWidgets('a country opens over the list, so back returns to it', (
    tester,
  ) async {
    await pumpBrowser(
      tester,
      records: _records,
      location: '/sites/catalogue?section=wrecks',
    );

    await tester.tap(find.byKey(const ValueKey('catalogueCountry_US')));
    await tester.pumpAndSettle();

    expect(browserPages(tester), hasLength(2));
    expect(
      shownAddress(tester),
      const SiteCatalogueAddress(
        section: CatalogueSection.wrecks,
        country: 'US',
      ),
    );
  });

  testWidgets('another section takes the place of this one, with no page '
      'added', (tester) async {
    await pumpBrowser(tester, records: _records, lakesUsable: true);

    await tester.tap(find.byKey(const ValueKey('catalogueSection_wrecks')));
    await tester.pumpAndSettle();

    expect(browserPages(tester), hasLength(1));
    expect(
      shownAddress(tester),
      const SiteCatalogueAddress(section: CatalogueSection.wrecks),
    );
    expect(find.text('Egypt'), findsOneWidget);

    // Back leaves the browser: it does not walk the sections backwards.
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('start page'), findsOneWidget);
  });

  testWidgets('a catalogue that holds nothing says so, and does not show '
      'a blank page', (tester) async {
    await pumpBrowser(tester);

    expect(find.text('No catalogue data available.'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('a catalogue still being loaded shows that, then its '
      'countries', (tester) async {
    final harness = await pumpBrowserLoading(tester);

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byKey(const ValueKey('catalogueCountry_US')), findsNothing);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(SiteCatalogueBrowserPage)),
    );
    harness.browse.sites = _records;
    container.read(siteCatalogueRevisionProvider.notifier).state++;
    container.read(siteCatalogueImportingProvider.notifier).state = false;
    await tester.pumpAndSettle();

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.byKey(const ValueKey('catalogueCountry_US')), findsOneWidget);
    expect(find.text('Dive sites · 1'), findsOneWidget);
  });
}

/// The browser on an empty catalogue that is still being imported. The
/// spinner never settles, so this pumps a fixed time.
Future<BrowserHarness> pumpBrowserLoading(WidgetTester tester) =>
    pumpBrowser(tester, importing: true, settle: false);
