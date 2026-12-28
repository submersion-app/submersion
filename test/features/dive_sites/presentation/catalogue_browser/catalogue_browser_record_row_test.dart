import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/features/dive_sites/domain/entities/catalogue_site.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/dive_sites/domain/services/catalogue_site_visibility.dart';
import 'package:submersion/features/dive_sites/domain/entities/site_catalogue_answers.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/catalogue_browser_record_row.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/site_catalogue_browser_providers.dart';
import 'package:submersion/features/dive_sites/presentation/widgets/catalogue_kind_glyph.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import 'catalogue_browser_harness.dart';

const _wrecksOfUs = '/sites/catalogue?section=wrecks&country=US';

final _spiegel = browseRecord(
  'spiegel',
  'Spiegel Grove',
  locality: 'Key Largo',
  sea: 'Straits of Florida',
  maxDepth: 30,
);

Finder _rowOf(String id) => find.byKey(ValueKey('catalogueRecord_$id'));

void main() {
  testWidgets('shows the kind, the name, the place and the depth in '
      'metres', (tester) async {
    await pumpBrowser(tester, records: [_spiegel], location: _wrecksOfUs);

    expect(
      find.descendant(
        of: _rowOf('spiegel'),
        matching: find.byIcon(catalogueKindIcon(CatalogueKind.register)),
      ),
      findsOneWidget,
    );
    expect(find.text('Spiegel Grove'), findsOneWidget);
    expect(find.text('Key Largo · Max 30m'), findsOneWidget);
  });

  testWidgets('shows the depth in feet to a diver who uses feet', (
    tester,
  ) async {
    await pumpBrowser(
      tester,
      records: [_spiegel],
      location: _wrecksOfUs,
      settings: const AppSettings(depthUnit: DepthUnit.feet),
    );

    expect(find.text('Key Largo · Max 98ft'), findsOneWidget);
  });

  testWidgets('a wreck charted shallower than half a metre does not show '
      'as "Max 0m"', (tester) async {
    await pumpBrowser(
      tester,
      records: [browseRecord('awash', 'Awash', maxDepth: 0.3)],
      location: _wrecksOfUs,
    );

    expect(
      find.descendant(of: _rowOf('awash'), matching: find.text('Max 0.3m')),
      findsOneWidget,
    );
  });

  testWidgets('a record with only a place, only a depth, or neither shows '
      'what it has', (tester) async {
    await pumpBrowser(
      tester,
      records: [
        browseRecord('placed', 'Placed', sea: 'Gulf of Mexico'),
        browseRecord('deep', 'Deep', maxDepth: 42),
        browseRecord('bare', 'Bare'),
      ],
      location: _wrecksOfUs,
    );

    expect(
      find.descendant(
        of: _rowOf('placed'),
        matching: find.text('Gulf of Mexico'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: _rowOf('deep'), matching: find.text('Max 42m')),
      findsOneWidget,
    );
    expect(
      tester
          .widget<ListTile>(
            find.descendant(
              of: _rowOf('bare'),
              matching: find.byType(ListTile),
            ),
          )
          .subtitle,
      isNull,
    );
  });

  testWidgets('a very long name stays on one line inside its row on a '
      'narrow phone', (tester) async {
    final name = 'Wreck of the ${'very ' * 22}long name';
    expect(name.length, greaterThan(120));
    await pumpBrowser(
      tester,
      size: const Size(320, 640),
      location: _wrecksOfUs,
      records: [browseRecord('long', name, locality: 'Key Largo')],
      mine: const [DiveSite(id: 'mine', name: 'Mine', catalogueId: 'long')],
    );

    final row = tester.getRect(_rowOf('long'));
    final title = tester.getRect(find.text(name));
    final mark = tester.getRect(find.text('In my sites'));
    expect(row.width, 320);
    expect(title.left, greaterThanOrEqualTo(row.left));
    expect(title.right, lessThanOrEqualTo(row.right));
    // The mark is under the name, where it cannot squeeze it.
    expect(mark.top, greaterThanOrEqualTo(title.bottom));
    expect(mark.right, lessThanOrEqualTo(row.right));
    expect(title.width, greaterThan(200));
    expect(title.height, lessThan(30), reason: 'one line, ellipsized');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a record the diver has is marked, and opens their own site', (
    tester,
  ) async {
    await pumpBrowser(
      tester,
      records: [_spiegel, browseRecord('other', 'Benwood')],
      location: _wrecksOfUs,
      mine: const [
        DiveSite(id: 'my-spiegel', name: 'My Spiegel', catalogueId: 'spiegel'),
      ],
    );

    expect(
      find.descendant(
        of: _rowOf('spiegel'),
        matching: find.text('In my sites'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: _rowOf('other'), matching: find.text('In my sites')),
      findsNothing,
    );

    await tester.tap(_rowOf('spiegel'));
    await tester.pumpAndSettle();
    expect(find.text('own site my-spiegel'), findsOneWidget);
  });

  testWidgets('a record a merge folded into one of the diver\'s sites is '
      'theirs too', (tester) async {
    await pumpBrowser(
      tester,
      records: [_spiegel],
      location: _wrecksOfUs,
      mine: const [
        DiveSite(
          id: 'merged',
          name: 'Merged',
          catalogueId: 'another',
          catalogueAnswers: SiteCatalogueAnswers(also: {'spiegel'}),
        ),
      ],
    );

    await tester.tap(_rowOf('spiegel'));
    await tester.pumpAndSettle();
    expect(find.text('own site merged'), findsOneWidget);
  });

  testWidgets('a record the diver does not have opens its own page', (
    tester,
  ) async {
    await pumpBrowser(tester, records: [_spiegel], location: _wrecksOfUs);

    await tester.tap(_rowOf('spiegel'));
    await tester.pumpAndSettle();
    expect(find.text('built-in page spiegel'), findsOneWidget);
  });

  test('the site adopted from a record owns it before one that only took '
      'it over in a merge', () {
    final owned = catalogueOwnedRecords(const [
      DiveSite(
        id: 'merged',
        name: 'Merged',
        catalogueAnswers: SiteCatalogueAnswers(also: {'spiegel'}),
      ),
      DiveSite(id: 'adopted', name: 'Adopted', catalogueId: 'spiegel'),
    ]);

    expect(owned, {'spiegel': 'adopted'});
  });

  test('of two sites adopted from the same record the first owns it, as '
      'on the record\'s own page', () {
    // Two devices that each added the record before they synced.
    const sites = [
      DiveSite(id: 'first', name: 'First', catalogueId: 'spiegel'),
      DiveSite(id: 'second', name: 'Second', catalogueId: 'spiegel'),
    ];

    expect(catalogueOwnedRecords(sites), {'spiegel': 'first'});
    expect(catalogueOwnerSiteId(sites, 'spiegel'), 'first');
  });

  testWidgets('the row type is the one the levels build', (tester) async {
    await pumpBrowser(tester, records: [_spiegel], location: _wrecksOfUs);

    expect(find.byType(CatalogueBrowserRecordRow), findsOneWidget);
  });
}
