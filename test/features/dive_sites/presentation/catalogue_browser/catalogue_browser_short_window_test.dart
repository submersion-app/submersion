import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_sites/presentation/catalogue_browser/catalogue_browser_parts.dart';

import '../../../lake_map/presentation/lake_map_fixtures.dart';
import 'catalogue_browser_harness.dart';

/// Every level of the browser: a field, and chips or a count line, over a
/// list.
const _levels = {
  'the top level': '/sites/catalogue',
  'a search': '/sites/catalogue?q=wreck',
  'a country': '/sites/catalogue?section=wrecks&country=US',
  'the lakes': '/sites/catalogue?section=lakes',
  'a country of lakes': '/sites/catalogue?section=lakes&country=CH',
};

final _records = [for (var i = 0; i < 3; i++) browseRecord('US$i', 'Wreck $i')];

Future<void> _pump(WidgetTester tester, String location, Size size) =>
    pumpBrowser(
      tester,
      records: _records,
      location: location,
      lakesUsable: true,
      lakePack: lakeManifest(),
      size: size,
    );

void main() {
  for (final MapEntry(key: name, value: location) in _levels.entries) {
    testWidgets('$name keeps inside a phone held sideways with the keyboard '
        'up', (tester) async {
      await _pump(tester, location, const Size(640, 360));

      // The keyboard leaves the page less than its field and chips need.
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      addTearDown(tester.view.reset);
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });

    testWidgets('$name keeps inside a wide window made very short', (
      tester,
    ) async {
      await _pump(tester, location, const Size(1100, 200));

      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('with the keyboard up the level scrolls as a whole, so the '
      'list under the field can be reached', (tester) async {
    await _pump(tester, _levels['a country']!, const Size(640, 360));
    tester.view.viewInsets = const FakeViewPadding(bottom: 220);
    addTearDown(tester.view.reset);
    await tester.pumpAndSettle();
    final row = find.byKey(const ValueKey('catalogueRecord_US0'));
    expect(row.hitTestable(), findsNothing, reason: 'under the keyboard');

    await tester.drag(find.byType(CatalogueShortWindow), const Offset(0, -120));
    await tester.pumpAndSettle();

    expect(row.hitTestable(), findsOneWidget);
  });

  testWidgets('with room to spare a level does not scroll as a whole: its '
      'list does', (tester) async {
    await _pump(tester, _levels['a country']!, kBrowserPhone);
    final field = find.byKey(const ValueKey('catalogueNarrow'));
    final before = tester.getTopLeft(field);

    await tester.drag(find.byType(CatalogueShortWindow), const Offset(0, -120));
    await tester.pumpAndSettle();

    expect(tester.getTopLeft(field), before);
  });
}
