import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';
import 'package:submersion/features/lake_map/presentation/widgets/lake_site_list_sheet.dart';

import '../../../helpers/test_app.dart';

void main() {
  const sites = [
    DiveSite(id: 'z', name: 'Zollerbucht Ost', location: GeoPoint(47.1, 9.1)),
    DiveSite(id: 'a', name: 'alte Fähre', location: GeoPoint(47.2, 9.2)),
    DiveSite(id: 'n', name: 'No position'),
    DiveSite(id: 'b', name: 'Bad', location: GeoPoint(47.3, 9.3)),
  ];

  Future<DiveSite?> open(WidgetTester tester) async {
    DiveSite? picked;
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                picked = await showLakeSiteListSheet(context, sites),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return picked;
  }

  testWidgets('lists the sites with a position, sorted by name', (
    tester,
  ) async {
    await open(tester);
    expect(find.text('Go to a dive site'), findsOneWidget);
    expect(find.text('No position'), findsNothing);
    final names = tester
        .widgetList<ListTile>(find.byType(ListTile))
        .map((t) => (t.title! as Text).data)
        .toList();
    expect(names, ['alte Fähre', 'Bad', 'Zollerbucht Ost']);
  });

  testWidgets('a tap closes the sheet with that site', (tester) async {
    DiveSite? picked;
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                picked = await showLakeSiteListSheet(context, sites),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bad'));
    await tester.pumpAndSettle();
    expect(picked?.id, 'b');
    expect(find.text('Go to a dive site'), findsNothing);
  });
}
