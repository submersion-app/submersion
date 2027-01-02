import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/insights/domain/map/map_ring_records.dart';
import 'package:submersion/features/insights/presentation/map/layers/buddy_choice_dialog.dart';

import '../../../../helpers/test_app.dart';

void main() {
  /// What the dialog gave once it closed; the outer null while it is open.
  ({BuddyChoice? choice})? closed;
  setUp(() => closed = null);

  Future<void> open(
    WidgetTester tester,
    Size size, {
    double keyboard = 0,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        child: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              final choice = await showBuddyChoice(
                context,
                buddies: [
                  for (var i = 0; i < 50; i++)
                    MapBuddy(id: '$i', label: 'Buddy $i', dives: 50 - i),
                ],
                current: null,
              );
              closed = (choice: choice);
            },
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  for (final (name, size, keyboard, scale) in const [
    ('a phone upright', Size(360, 640), 290.0, 1.0),
    ('a phone upright with large text', Size(360, 640), 290.0, 2.0),
    ('a phone on its side', Size(740, 340), 180.0, 1.0),
    ('a phone on its side with large text', Size(740, 340), 180.0, 1.5),
  ]) {
    testWidgets('a search shows its results over the keyboard on $name', (
      tester,
    ) async {
      await open(tester, size, keyboard: keyboard, textScale: scale);
      await tester.enterText(find.byType(TextField), 'buddy 42');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final row = tester.getRect(find.text('Buddy 42'));
      final list = tester.getRect(find.byType(ListView));
      expect(row.top, greaterThanOrEqualTo(list.top));
      expect(row.bottom, lessThanOrEqualTo(list.bottom));
      expect(row.bottom, lessThanOrEqualTo(size.height - keyboard));
    });
  }

  testWidgets('with room, the dialog has its title and Cancel', (tester) async {
    await open(tester, const Size(360, 640));
    expect(find.text('Buddy'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);
  });

  testWidgets('Cancel is no choice, where All buddies is one', (tester) async {
    await open(tester, const Size(360, 640));
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(closed, (choice: null));

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All buddies'));
    await tester.pumpAndSettle();
    expect(closed, (choice: (id: null)));
  });

  testWidgets('a search nobody matches says so', (tester) async {
    await open(tester, const Size(360, 640));
    await tester.enterText(find.byType(TextField), 'nobody');
    await tester.pumpAndSettle();
    expect(find.byType(ListTile), findsNothing);
    expect(find.text('No buddies found'), findsOneWidget);
  });
}
