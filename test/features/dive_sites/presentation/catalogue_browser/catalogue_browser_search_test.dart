import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_site.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/catalogue_browser_record_row.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/site_catalogue_browser_page.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_catalogue_providers.dart';

import 'catalogue_browser_harness.dart';

final _blueHole = browseRecord(
  'hole',
  'Blue Hole',
  kind: CatalogueKind.site,
  code: 'BZ',
  country: 'Belize',
  locality: 'Lighthouse Reef',
);
final _blueHoleWreck = browseRecord('wreck', 'Blue Hole Wreck');
final _other = browseRecord('other', 'Spiegel Grove');

/// [count] dive sites that all match "reef".
List<CatalogueSite> _reefs(int count) => [
  for (var i = 0; i < count; i++)
    browseRecord(
      'reef$i',
      'Reef ${'$i'.padLeft(2, '0')}',
      kind: CatalogueKind.site,
    ),
];

/// The results list's own scrollable (the search field has one too).
Finder get _results => find.descendant(
  of: find.byType(ListView),
  matching: find.byType(Scrollable),
);

Future<void> _type(WidgetTester tester, String words) async {
  await tester.enterText(find.byKey(const ValueKey('catalogueSearch')), words);
  // Longer than the pause after typing.
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('opens on the search its address carries, with the results '
      'of each section under its name', (tester) async {
    await pumpBrowser(
      tester,
      records: [_blueHole, _blueHoleWreck, _other],
      location: '/sites/catalogue?q=blue+hole',
    );

    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('catalogueSearch')))
          .controller!
          .text,
      'blue hole',
    );
    final sites = tester.getTopLeft(find.text('Dive sites (1)')).dy;
    final wrecks = tester.getTopLeft(find.text('Wrecks and reefs (1)')).dy;
    expect(sites, lessThan(wrecks));
    expect(find.byType(CatalogueBrowserRecordRow), findsNWidgets(2));
    expect(find.text('Lighthouse Reef, Belize'), findsOneWidget);
    expect(find.text('Spiegel Grove'), findsNothing);
    // The countries give way to the results.
    expect(find.byKey(const ValueKey('catalogueCountry_BZ')), findsNothing);
  });

  testWidgets('typed words search every section once typing stops', (
    tester,
  ) async {
    final harness = await pumpBrowser(
      tester,
      records: [_blueHole, _blueHoleWreck, _other],
    );
    expect(find.byKey(const ValueKey('catalogueCountry_BZ')), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('catalogueSearch')),
      'blue',
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(harness.catalogue.searches, isEmpty);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    expect(find.text('Dive sites (1)'), findsOneWidget);
    expect(find.text('Wrecks and reefs (1)'), findsOneWidget);
  });

  testWidgets('a section with no match has no heading', (tester) async {
    await pumpBrowser(tester, records: [_blueHole, _blueHoleWreck, _other]);

    await _type(tester, 'spiegel');

    expect(find.text('Wrecks and reefs (1)'), findsOneWidget);
    expect(find.textContaining('Dive sites ('), findsNothing);
  });

  testWidgets('a section with more matches than it shows says so', (
    tester,
  ) async {
    await pumpBrowser(tester, records: [..._reefs(60), _blueHoleWreck]);

    await _type(tester, 'reef');

    expect(find.text('Dive sites (50)'), findsOneWidget);
    final cut = find.text(
      'Showing the first 50. Search for something more specific to see '
      'the rest.',
    );
    await tester.scrollUntilVisible(cut, 600, scrollable: _results);
    expect(cut, findsOneWidget);
    expect(find.text('Reef 49'), findsOneWidget);
    expect(find.text('Reef 50', skipOffstage: false), findsNothing);
  });

  testWidgets('a section whose matches all fit says nothing more', (
    tester,
  ) async {
    await pumpBrowser(tester, records: _reefs(50));

    await _type(tester, 'reef');

    expect(find.text('Dive sites (50)'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Reef 49'),
      600,
      scrollable: _results,
    );
    expect(find.textContaining('Showing the first'), findsNothing);
  });

  testWidgets('clearing the search brings the countries back', (tester) async {
    await pumpBrowser(
      tester,
      records: [_blueHole, _blueHoleWreck],
      location: '/sites/catalogue?q=blue',
    );
    expect(find.byKey(const ValueKey('catalogueCountry_BZ')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('catalogueSearchClear')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('catalogueCountry_BZ')), findsOneWidget);
    expect(find.byType(CatalogueBrowserRecordRow), findsNothing);
    expect(
      find.byKey(const ValueKey('catalogueSection_sites')),
      findsOneWidget,
    );
  });

  testWidgets('words that match nothing say so', (tester) async {
    await pumpBrowser(tester, records: [_blueHole]);

    await _type(tester, 'zzz');

    expect(find.text('Nothing here matches "zzz".'), findsOneWidget);
    expect(find.byType(CatalogueBrowserRecordRow), findsNothing);
  });

  testWidgets('a result opens its record, or the diver\'s own site when '
      'they have it', (tester) async {
    final harness = await pumpBrowser(
      tester,
      records: [_blueHole, _blueHoleWreck],
      location: '/sites/catalogue?q=blue',
      mine: const [DiveSite(id: 'mine', name: 'Mine', catalogueId: 'wreck')],
    );

    expect(
      find.descendant(
        of: find.byKey(const ValueKey('catalogueRecord_wreck')),
        matching: find.text('In my sites'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('catalogueRecord_hole')));
    await tester.pumpAndSettle();
    expect(find.text('built-in page hole'), findsOneWidget);

    harness.router.pop();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('catalogueRecord_wreck')));
    await tester.pumpAndSettle();
    expect(find.text('own site mine'), findsOneWidget);
  });

  testWidgets('a search made while the catalogue is still being imported '
      'waits for it, and for the read the import starts, and does not say '
      'that nothing matches', (tester) async {
    // A search that takes longer than a frame, as a real one does.
    final slow = SlowSiteCatalogue();
    await pumpBrowser(
      tester,
      importing: true,
      catalogueWith: slow,
      location: '/sites/catalogue?q=blue',
      settle: false,
    );

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.textContaining('Nothing here matches'), findsNothing);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(SiteCatalogueBrowserPage)),
    );
    slow
      ..gate = Completer<void>()
      ..sites = [_blueHole];
    container.read(siteCatalogueRevisionProvider.notifier).state++;
    container.read(siteCatalogueImportingProvider.notifier).state = false;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.textContaining('Nothing here matches'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    slow.gate!.complete();
    await tester.pumpAndSettle();

    expect(find.text('Dive sites (1)'), findsOneWidget);
  });

  testWidgets('words typed after words that matched nothing are not said '
      'to match nothing before they are searched for', (tester) async {
    final slow = SlowSiteCatalogue([_blueHole]);
    await pumpBrowser(tester, records: [_blueHole], catalogueWith: slow);
    await _type(tester, 'zzz');
    expect(find.text('Nothing here matches "zzz".'), findsOneWidget);

    slow.gate = Completer<void>();
    await tester.enterText(
      find.byKey(const ValueKey('catalogueSearch')),
      'blue',
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump();

    expect(find.textContaining('Nothing here matches'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    slow.gate!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Dive sites (1)'), findsOneWidget);
  });

  testWidgets('a result names its country in the app\'s language, as the '
      'list of countries does', (tester) async {
    await pumpBrowser(
      tester,
      records: [
        browseRecord(
          'dahab',
          'Blue Hole',
          kind: CatalogueKind.site,
          code: 'EG',
          country: 'Egypt',
          locality: 'Dahab',
        ),
      ],
      location: '/sites/catalogue?q=blue',
      locale: const Locale('de'),
    );

    expect(find.text('Dahab, Ägypten'), findsOneWidget);
    expect(find.textContaining('Egypt'), findsNothing);
  });

  testWidgets('a window made wide, or narrow again, keeps the search and '
      'its results', (tester) async {
    await pumpBrowser(tester, records: [_blueHole, _blueHoleWreck, _other]);
    await _type(tester, 'blue');
    expect(find.byType(CatalogueBrowserRecordRow), findsNWidgets(2));

    // The harness resets the view too; said here, where it is resized.
    addTearDown(tester.view.reset);
    tester.view.physicalSize = kBrowserDesktop;
    await tester.pumpAndSettle();

    expect(find.text('Choose a site to see its details.'), findsOneWidget);
    expect(
      tester
          .widget<TextField>(find.byKey(const ValueKey('catalogueSearch')))
          .controller!
          .text,
      'blue',
    );
    expect(find.byType(CatalogueBrowserRecordRow), findsNWidgets(2));

    tester.view.physicalSize = kBrowserPhone;
    await tester.pumpAndSettle();
    expect(find.byType(CatalogueBrowserRecordRow), findsNWidgets(2));
  });
}
