import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/buddies/domain/constants/buddy_field.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/buddies/domain/entities/buddy_with_dive_count.dart';
import 'package:submersion/features/buddies/presentation/providers/buddy_providers.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_list_tile.dart';
import 'package:submersion/features/buddies/presentation/widgets/buddy_name.dart';
import 'package:submersion/features/buddies/presentation/widgets/compact_buddy_list_tile.dart';
import 'package:submersion/features/buddies/presentation/widgets/dense_buddy_list_tile.dart';
import 'package:submersion/shared/models/entity_card_view_config.dart';
import 'package:submersion/shared/providers/entity_card_config_providers.dart';

import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

/// Buddy rows show the name suffix after the name, muted, and build the
/// avatar initials from the name alone (issue #5795).
void main() {
  const config = EntityCardViewConfig<BuddyField>(
    slots: [
      EntityCardSlotConfig(slotId: 'title', field: BuddyField.buddyName),
      EntityCardSlotConfig(slotId: 'subtitle', field: BuddyField.email),
      EntityCardSlotConfig(slotId: 'stat1', field: BuddyField.diveCount),
      EntityCardSlotConfig(slotId: 'stat2', field: BuddyField.lastDive),
    ],
  );

  Future<List<dynamic>> overrides() async => [
    ...await getBaseOverrides(),
    for (final provider in [
      buddyDetailedCardConfigProvider,
      buddyCompactCardConfigProvider,
    ])
      provider.overrideWith(
        (ref) => EntityCardConfigNotifier<BuddyField>(
          defaultConfig: config,
          fieldFromName: BuddyFieldAdapter.instance.fieldFromName,
        ),
      ),
  ];

  final buddy = Buddy(
    id: 'b1',
    name: 'Test Buddy',
    nameSuffix: 'Egypt',
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );
  final entry = BuddyWithDiveCount(buddy: buddy, diveCount: 3);

  String plainOf(WidgetTester tester, Finder finder) =>
      tester.widget<RichText>(finder).text.toPlainText();

  Future<void> pump(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(
      testApp(
        overrides: await overrides(),
        locale: const Locale('en'),
        child: child,
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the detailed row shows the suffix and TB initials', (
    tester,
  ) async {
    await pump(tester, BuddyListTile(entry: entry, onTap: () {}));

    expect(
      find.byWidgetPredicate(
        (w) =>
            w is RichText &&
            w.text.toPlainText().startsWith('Test Buddy (Egypt)'),
      ),
      findsOneWidget,
    );
    expect(find.text('TB'), findsOneWidget);
  });

  testWidgets('the compact row shows the suffix', (tester) async {
    await pump(tester, CompactBuddyListTile(entry: entry, onTap: () {}));

    expect(find.byType(BuddyName), findsOneWidget);
    expect(
      plainOf(
        tester,
        find.descendant(
          of: find.byType(BuddyName),
          matching: find.byType(RichText),
        ),
      ),
      'Test Buddy (Egypt)',
    );
  });

  testWidgets('the dense row shows the suffix', (tester) async {
    await pump(tester, DenseBuddyListTile(buddy: buddy, onTap: () {}));

    expect(find.byType(BuddyName), findsOneWidget);
    expect(
      find.bySemanticsLabel(RegExp('Test Buddy \\(Egypt\\)')),
      findsWidgets,
    );
  });

  test('the table Name column reads the name with its suffix', () {
    expect(
      BuddyFieldAdapter.instance.extractValue(BuddyField.buddyName, entry),
      'Test Buddy (Egypt)',
    );
  });

  testWidgets('a long name and suffix fit a phone-width row', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 800);
    addTearDown(tester.view.reset);
    final long = BuddyWithDiveCount(
      buddy: buddy.copyWith(
        name: 'Alexandra Konstantinopoulou-Vanderbilt Jr',
        nameSuffix: 'Sharm el Sheikh liveaboard week, guide on the north trip',
      ),
      diveCount: 3,
    );
    await pump(
      tester,
      Column(
        children: [
          BuddyListTile(entry: long, onTap: () {}),
          CompactBuddyListTile(entry: long, onTap: () {}),
          DenseBuddyListTile(buddy: long.buddy, onTap: () {}),
        ],
      ),
    );

    expect(tester.takeException(), isNull);
  });
}
