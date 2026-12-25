import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:submersion/core/utils/currency.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/data/repositories/fill_card_repository.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/services/fill_card_usage.dart';
import 'package:submersion/features/equipment/presentation/providers/fill_card_providers.dart';
import 'package:submersion/features/equipment/presentation/widgets/fill_card_fills_card.dart';
import 'package:submersion/shared/widgets/record_editing/record_edit_controller.dart';

import '../../../../helpers/fill_cards.dart';
import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';
import '../../../../helpers/test_database.dart';

/// The Fills section of a fill card's page (issue #6093).
void main() {
  setUp(setUpTestDatabase);
  tearDown(tearDownTestDatabase);

  FillCardDive dive(int n, {String? site, int fills = 1}) => FillCardDive(
    diveId: 'd$n',
    diveNumber: n,
    date: DateTime.utc(2026, 1, n, 10),
    siteName: site,
    fills: fills,
  );

  Future<void> pump(
    WidgetTester tester,
    EquipmentItem card, {
    int used = 0,
    List<FillCardDive> dives = const [],
    int otherProfileFills = 0,
    bool? unlocked,
    double width = 400,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 3000);
    addTearDown(tester.view.reset);
    Widget section = FillCardFillsCard(card: card);
    if (unlocked != null) {
      final controller = RecordEditController<EquipmentItem>(
        onSave: (_) async {},
      );
      addTearDown(controller.dispose);
      if (unlocked) controller.unlock(card);
      section = RecordEditScope<EquipmentItem>(
        controller: controller,
        child: section,
      );
    }
    await tester.pumpWidget(
      testAppRouter(
        locale: const Locale('en'),
        router: GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) =>
                  Scaffold(body: SingleChildScrollView(child: section)),
            ),
            GoRoute(
              path: '/dives/:id',
              builder: (_, state) =>
                  Scaffold(body: Text('dive ${state.pathParameters['id']}')),
            ),
          ],
        ),
        overrides: [
          ...await getBaseOverrides(),
          fillCardProvider(card.id).overrideWith(
            (ref) async =>
                (card: card, usage: FillCardUsage.of(card, usedOnDives: used)),
          ),
          fillCardDivesProvider(card.id).overrideWith(
            (ref) async => (dives: dives, otherProfileFills: otherProfileFills),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a card in use shows its count, price, expiry and dives', (
    tester,
  ) async {
    final now = DateTime.now();
    await pump(
      tester,
      fillCard(
        other: 1,
        price: 80,
        expires: DateTime(now.year, now.month, now.day + 77),
      ),
      used: 2,
      dives: [
        dive(12, site: 'Vobster Quay'),
        dive(9),
      ],
    );
    expect(find.text('5 of 8 left'), findsOneWidget);
    expect(find.text('Used on dives'), findsOneWidget);
    expect(find.text('Other fills used'), findsOneWidget);
    expect(find.text(formatMoney(10, 'EUR')), findsOneWidget);
    expect(find.textContaining('Expires in 77 days'), findsOneWidget);
    final newest = find.textContaining('Vobster Quay');
    expect(newest, findsOneWidget);
    expect(
      tester.getTopLeft(newest).dy,
      lessThan(tester.getTopLeft(find.textContaining('#9')).dy),
    );
    await tester.tap(newest);
    await tester.pumpAndSettle();
    expect(find.text('dive d12'), findsOneWidget);
  });

  testWidgets('a bare card shows only what it knows', (tester) async {
    await pump(tester, fillCard(capacity: null, price: 80));
    expect(find.text('0 used'), findsOneWidget);
    expect(find.text('Price per fill'), findsNothing);
    expect(find.text('Expires'), findsNothing);
    expect(find.text('Dives on this card'), findsNothing);
  });

  testWidgets('a long history folds to ten dives', (tester) async {
    await pump(
      tester,
      fillCard(capacity: 100),
      used: 12,
      dives: [for (var n = 12; n > 0; n--) dive(n)],
    );
    expect(find.textContaining('#3 '), findsOneWidget);
    expect(find.textContaining('#2 '), findsNothing);
    await tester.tap(find.text('Show all (12)'));
    await tester.pumpAndSettle();
    expect(find.textContaining('#1 '), findsOneWidget);
    expect(find.textContaining('Show all'), findsNothing);
  });

  testWidgets('fills on dives the viewer cannot open are one row', (
    tester,
  ) async {
    await pump(tester, fillCard(), used: 3, otherProfileFills: 3);
    expect(find.text("3 fills on other profiles' dives"), findsOneWidget);
  });

  testWidgets('a long site name fits a small phone', (tester) async {
    await pump(
      tester,
      fillCard(),
      dives: [
        dive(8, site: 'The Wreck of the Very Long Named Steam Ship', fills: 2),
      ],
      width: 320,
    );
    expect(tester.takeException(), isNull);
  });

  group('other fills used', () {
    Future<int> stored() async =>
        (await EquipmentRepository().getEquipmentById('c1'))!.otherFillsUsed;

    testWidgets('changes in place and keeps the rest of the card', (
      tester,
    ) async {
      final card = fillCard(other: 1);
      await tester.runAsync(() => EquipmentRepository().createEquipment(card));
      await pump(tester, card);
      await tester.tap(find.byTooltip('One more fill'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();
      final read = await tester.runAsync(stored);
      expect(read, 2);
      final whole = await tester.runAsync(
        () => EquipmentRepository().getEquipmentById('c1'),
      );
      expect(whole!.fillCapacity, 8);
    });

    testWidgets('cannot go below none', (tester) async {
      await pump(tester, fillCard());
      final minus = tester.widget<IconButton>(
        find.ancestor(
          of: find.byIcon(Icons.remove_circle_outline),
          matching: find.byType(IconButton),
        ),
      );
      expect(minus.onPressed, isNull);
    });

    testWidgets('waits for a locked page to be unlocked', (tester) async {
      IconButton plus() => tester.widget<IconButton>(
        find.ancestor(
          of: find.byIcon(Icons.add_circle_outline),
          matching: find.byType(IconButton),
        ),
      );
      await pump(tester, fillCard(), unlocked: false);
      expect(plus().onPressed, isNull);
      expect(plus().tooltip, 'Unlock to use this');
      await pump(tester, fillCard(), unlocked: true);
      expect(plus().onPressed, isNotNull);
    });
  });
}
