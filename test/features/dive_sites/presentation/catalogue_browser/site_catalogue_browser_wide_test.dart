import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/bathymetry/application/bathymetry_providers.dart';
import 'package:submersion/features/dive_sites/data/services/catalogue_adoption_service.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/catalogue_browser_record_row.dart';
import 'package:submersion/features/dive_sites/presentation/pages/catalogue_site_page.dart';
import 'package:submersion/features/dive_sites/presentation/providers/site_catalogue_providers.dart';
import 'package:submersion/features/divers/presentation/providers/diver_providers.dart';
import 'package:submersion/features/reef/domain/entities/reef_data_status.dart';
import 'package:submersion/features/reef/presentation/providers/reef_providers.dart';
import 'package:submersion/features/rules/presentation/providers/rule_providers.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/tides/presentation/providers/tide_providers.dart';

import '../pages/catalogue_site_page_harness.dart' as record_page;
import 'catalogue_browser_harness.dart';

const _wrecksOfUs = '/sites/catalogue?section=wrecks&country=US';

final _spiegel = browseRecord(
  'spiegel',
  'Spiegel Grove',
  location: const GeoPoint(25.07, -80.31),
  maxDepth: 40,
);
final _benwood = browseRecord(
  'benwood',
  'Benwood',
  location: const GeoPoint(25.05, -80.33),
);

/// The browser with the record page's cards fixed, so a record shown
/// beside the list reaches no network. Never settled: the record's map
/// animates for as long as it is up.
Future<BrowserHarness> _pump(
  WidgetTester tester, {
  Size size = kBrowserDesktop,
  List<DiveSite> mine = const [],
  List<String>? adopted,
}) async {
  final harness = await pumpBrowser(
    tester,
    size: size,
    records: [_spiegel, _benwood],
    mine: mine,
    location: _wrecksOfUs,
    settle: false,
    overrides: [
      placeNameLanguageProvider.overrideWithValue('en'),
      hasTideDataProvider.overrideWith(
        (ref, location) => Completer<bool>().future,
      ),
      reefHabitatProvider.overrideWith(
        (ref, location) async => const ReefPart.empty(),
      ),
      reefCurrentHealthProvider.overrideWith(
        (ref, location) async => const ReefPart.empty(),
      ),
      reefProtectionProvider.overrideWith(
        (ref, location) async => const ReefPart.empty(),
      ),
      bathymetryGridProvider.overrideWith((ref, cell) async => null),
      catalogueSiteAdopterProvider.overrideWithValue((record) async {
        adopted?.add(record.id);
        return CatalogueAdoption(
          site: DiveSite(
            id: 'new_site',
            name: record.name,
            location: record.location,
            catalogueId: record.id,
          ),
          created: true,
        );
      }),
      ruleEngineProvider.overrideWithValue(record_page.RecordingRuleEngine()),
      validatedCurrentDiverIdProvider.overrideWith((ref) async => 'me'),
    ],
  );
  await record_page.settle(tester);
  return harness;
}

Finder _row(String id) => find.byKey(ValueKey('catalogueRecord_$id'));

Finder get _pane => find.byType(CatalogueSitePage);

void main() {
  testWidgets('a wide window shows the list beside a prompt to choose a '
      'site', (tester) async {
    await _pump(tester);

    expect(find.text('Choose a site to see its details.'), findsOneWidget);
    expect(_pane, findsNothing);
    final list = tester.getRect(_row('spiegel'));
    final prompt = tester.getRect(
      find.text('Choose a site to see its details.'),
    );
    expect(list.right, lessThanOrEqualTo(prompt.left));
  });

  testWidgets('a record opens beside the list, with no page added and no '
      'way back in its bar', (tester) async {
    await _pump(tester);

    await tester.tap(_row('spiegel'));
    await record_page.settle(tester);

    expect(browserPages(tester), hasLength(1));
    expect(find.text('built-in page spiegel'), findsNothing);
    expect(tester.widget<CatalogueSitePage>(_pane).catalogueId, 'spiegel');
    expect(find.text('Choose a site to see its details.'), findsNothing);
    expect(
      find.descendant(of: _pane, matching: find.byType(BackButton)),
      findsNothing,
    );
    expect(
      tester.widget<CatalogueBrowserRecordRow>(_row('spiegel')).selected,
      isTrue,
    );
    expect(
      tester.widget<CatalogueBrowserRecordRow>(_row('benwood')).selected,
      isFalse,
    );
    // Selection is a fill, as in the app's other lists.
    final tile = tester.widget<ListTile>(
      find.descendant(of: _row('spiegel'), matching: find.byType(ListTile)),
    );
    expect(tile.selected, isTrue);
    expect(
      tile.selectedTileColor,
      Theme.of(tester.element(_row('spiegel'))).colorScheme.secondaryContainer,
    );
    // Beside the list, not over it.
    expect(
      tester.getRect(_row('spiegel')).right,
      lessThanOrEqualTo(tester.getRect(_pane).left),
    );
  });

  testWidgets('another record takes the first one\'s place', (tester) async {
    await _pump(tester);
    await tester.tap(_row('spiegel'));
    await record_page.settle(tester);

    await tester.tap(_row('benwood'));
    await record_page.settle(tester);

    expect(_pane, findsOneWidget);
    expect(tester.widget<CatalogueSitePage>(_pane).catalogueId, 'benwood');
    expect(browserPages(tester), hasLength(1));
  });

  testWidgets('adding the record shown beside the list opens the diver\'s '
      'new site over the browser, which is still beneath it', (tester) async {
    final adopted = <String>[];
    final harness = await _pump(tester, adopted: adopted);
    await tester.tap(_row('spiegel'));
    await record_page.settle(tester);

    await tester.tap(find.byKey(const ValueKey('catalogueAddAction')));
    await record_page.settle(tester);

    expect(adopted, ['spiegel']);
    expect(find.text('own site new_site'), findsOneWidget);

    harness.router.pop();
    await record_page.settle(tester);
    expect(browserPages(tester), hasLength(1));
    expect(_row('spiegel'), findsOneWidget);
    // The record is no longer shown beside the list: it is the diver's.
    expect(_pane, findsNothing);
    expect(find.text('own site new_site'), findsNothing);
  });

  testWidgets('a record the diver already has opens their own site, also '
      'in a wide window', (tester) async {
    await _pump(
      tester,
      mine: const [
        DiveSite(id: 'mine', name: 'My Spiegel', catalogueId: 'spiegel'),
      ],
    );

    await tester.tap(_row('spiegel'));
    await record_page.settle(tester);

    expect(find.text('own site mine'), findsOneWidget);
    expect(_pane, findsNothing);
  });

  testWidgets('on a phone a record opens as a page of its own', (tester) async {
    await _pump(tester, size: kBrowserPhone);

    expect(find.text('Choose a site to see its details.'), findsNothing);
    await tester.tap(_row('spiegel'));
    await record_page.settle(tester);

    expect(find.text('built-in page spiegel'), findsOneWidget);
    expect(_pane, findsNothing);
  });
}
