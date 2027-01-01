import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/shared/widgets/country_flag.dart';
import 'package:submersion/shared/widgets/group_count_row.dart';

import '../../helpers/mock_providers.dart';
import '../../helpers/test_app.dart';

Future<void> _pump(
  WidgetTester tester,
  Widget row, {
  double width = 390,
}) async {
  tester.view.devicePixelRatio = 1.0;
  tester.view.physicalSize = Size(width, 600);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    testApp(
      locale: const Locale('en'),
      overrides: await getBaseOverrides(),
      child: ListView(children: [row]),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shows the label, the count with the locale\'s grouping and '
      'a summary, and opens on a tap', (tester) async {
    var taps = 0;
    await _pump(
      tester,
      GroupCountRow(
        label: 'United States',
        count: 7202,
        summary: '2 offline',
        onTap: () => taps++,
      ),
    );

    expect(find.text('United States'), findsOneWidget);
    expect(find.text('7,202'), findsOneWidget);
    expect(find.text('2 offline'), findsOneWidget);
    await tester.tap(find.byType(GroupCountRow));
    expect(taps, 1);
  });

  testWidgets('a country leads with its flag, and a row with no country '
      'keeps the same place for a globe, so labels line up', (tester) async {
    await _pump(
      tester,
      Column(
        children: [
          GroupCountRow(
            key: const ValueKey('us'),
            flagCode: 'US',
            label: 'United States',
            count: 2,
            onTap: () {},
          ),
          GroupCountRow(
            key: const ValueKey('other'),
            label: 'Other',
            count: 1,
            onTap: () {},
          ),
        ],
      ),
    );

    expect(
      find.descendant(
        of: find.byKey(const ValueKey('us')),
        matching: find.byType(CountryFlag),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('other')),
        matching: find.byIcon(Icons.public),
      ),
      findsOneWidget,
    );
    expect(
      tester.getTopLeft(find.text('United States')).dx,
      tester.getTopLeft(find.text('Other')).dx,
    );
  });

  testWidgets('a row that is not a country keeps no place for a flag', (
    tester,
  ) async {
    await _pump(
      tester,
      GroupCountRow(
        showsFlags: false,
        label: 'Florida',
        count: 3533,
        onTap: () {},
      ),
    );

    expect(find.byType(CountryFlag), findsNothing);
    expect(find.byIcon(Icons.public), findsNothing);
  });

  testWidgets('a very long label stays on one line beside its count on a '
      'narrow phone', (tester) async {
    final label = 'A very long name of a place ' * 5;
    await _pump(
      tester,
      GroupCountRow(
        showsFlags: false,
        label: label,
        count: 12345,
        onTap: () {},
      ),
      width: 320,
    );

    final title = tester.getRect(find.text(label));
    final count = tester.getRect(find.text('12,345'));
    expect(title.right, lessThanOrEqualTo(count.left));
    expect(title.height, lessThan(30));
    expect(count.right, lessThanOrEqualTo(320));
    expect(tester.takeException(), isNull);
  });
}
