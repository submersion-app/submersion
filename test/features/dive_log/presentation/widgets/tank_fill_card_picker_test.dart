import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/fill_card_rules.dart';
import 'package:submersion/features/dive_log/presentation/widgets/edit_sections/tank_row.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/fill_gas_kind.dart';
import 'package:submersion/features/equipment/domain/services/fill_card_usage.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';

import '../../../../helpers/fill_cards.dart';
import '../../../../helpers/mock_providers.dart';
import '../../../../helpers/test_app.dart';

/// Naming the fill card a cylinder was filled from (issue #6093).
void main() {
  const ean32 = DiveTank(id: 't', gasMix: GasMix(o2: 32));
  final diveDate = DateTime.utc(2026, 12, 14, 10);
  final picker = find.byKey(const Key('tank-fill-card-picker'));
  final suggestion = find.byKey(const Key('tank-fill-card-suggestion'));

  /// [cards], each with the fills used on dives.
  FillCardChoices choices(Map<EquipmentItem, int> cards) => (
    cards: [...cards.keys],
    usages: {
      for (final MapEntry(key: card, value: used) in cards.entries)
        card.id: FillCardUsage.of(card, usedOnDives: used),
    },
    keptBy: const {},
  );

  /// Pumps a row that keeps its own tank, as the page hands each change
  /// back, and returns the tanks it reported.
  Future<List<DiveTank>> pump(
    WidgetTester tester, {
    DiveTank tank = ean32,
    FillCardChoices? cards,
    bool expanded = true,
    bool offer = true,
    VoidCallback? onDeclined,
    double width = 400,
  }) async {
    tester.view.physicalSize = Size(width, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final reported = <DiveTank>[];
    var current = tank;
    await tester.pumpWidget(
      testApp(
        locale: const Locale('en'),
        overrides: await getBaseOverrides(),
        child: SingleChildScrollView(
          // Each pump is its own row, opened or closed as asked.
          key: UniqueKey(),
          child: StatefulBuilder(
            builder: (context, setState) => TankRow(
              tank: current,
              tankNumber: 1,
              units: const UnitFormatter(AppSettings()),
              diveDate: diveDate,
              initiallyExpanded: expanded,
              fillCards: cards,
              offerFillCard: offer,
              onFillCardDeclined: onDeclined,
              onChanged: (t) {
                reported.add(t);
                setState(() => current = t);
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return reported;
  }

  Future<void> pick(WidgetTester tester, String name) async {
    await tester.ensureVisible(picker);
    await tester.tap(picker);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining(name).last);
    await tester.pumpAndSettle();
  }

  group('a diver with no card to use sees nothing', () {
    for (final (what, cards) in [
      ('no cards passed', null),
      ('no cards', choices({})),
      ('a used-up card', choices({fillCard(capacity: 2): 2})),
      (
        'a card on the wishlist',
        choices({fillCard(status: EquipmentStatus.wanted): 0}),
      ),
      (
        'a card expired by the dive',
        choices({fillCard(expires: DateTime(2026, 12, 13)): 0}),
      ),
    ]) {
      testWidgets(what, (tester) async {
        await pump(tester, cards: cards);
        expect(picker, findsNothing);
        expect(suggestion, findsNothing);
      });
    }

    testWidgets('a hose', (tester) async {
      await pump(
        tester,
        tank: const DiveTank(id: 't', role: TankRole.surfaceSupply),
        cards: choices({fillCard(): 0}),
      );
      expect(picker, findsNothing);
      expect(suggestion, findsNothing);
    });
  });

  testWidgets('cards of the gas come first, each with what is left', (
    tester,
  ) async {
    await pump(
      tester,
      cards: choices({
        fillCard(id: 'a', name: 'Air card', kind: FillGasKind.air): 1,
        fillCard(id: 'n', name: 'Nitrox card'): 3,
      }),
    );
    await tester.ensureVisible(picker);
    await tester.tap(picker);
    await tester.pumpAndSettle();
    final nitrox = find.textContaining('Nitrox card · 5 of 8 left').last;
    final air = find.textContaining('Air card · 7 of 8 left').last;
    expect(tester.getTopLeft(nitrox).dy, lessThan(tester.getTopLeft(air).dy));
  });

  testWidgets('a pick takes one fill, and the count can be changed', (
    tester,
  ) async {
    final reported = await pump(tester, cards: choices({fillCard(): 0}));
    await pick(tester, 'Nitrox card');
    expect(reported.last.fillCardId, 'c1');
    expect(reported.last.fillCardFills, 1);

    await tester.tap(find.byTooltip('One more fill'));
    await tester.pumpAndSettle();
    expect(reported.last.fillCardFills, 2);
    await tester.tap(find.byTooltip('One fewer fill'));
    await tester.pumpAndSettle();
    expect(reported.last.fillCardFills, 1);
    // A named card always took a fill.
    final before = reported.length;
    await tester.tap(find.byTooltip('One fewer fill'));
    await tester.pumpAndSettle();
    expect(reported, hasLength(before));
  });

  testWidgets('on a phone the count goes under the card, with its name', (
    tester,
  ) async {
    final linked = ean32.copyWith(fillCardId: 'c1', fillCardFills: 2);
    final cards = choices({fillCard(): 2});
    Future<(Rect, Rect)> place(double width) async {
      await pump(tester, tank: linked, cards: cards, width: width);
      expect(find.text('Fills'), findsOneWidget);
      return (
        tester.getRect(picker),
        tester.getRect(find.byTooltip('One more fill')),
      );
    }

    final (phoneCard, phoneCount) = await place(400);
    expect(phoneCount.top, greaterThanOrEqualTo(phoneCard.bottom));
    final (deskCard, deskCount) = await place(900);
    expect(deskCount.left, greaterThan(deskCard.right));
    expect(deskCount.top, lessThan(deskCard.bottom));
  });

  testWidgets('a twin set takes two', (tester) async {
    final reported = await pump(
      tester,
      tank: ean32.copyWith(role: TankRole.twinSet),
      cards: choices({fillCard(): 0}),
    );
    await pick(tester, 'Nitrox card');
    expect(reported.last.fillCardFills, 2);
  });

  testWidgets('None takes the card and its count off', (tester) async {
    final reported = await pump(
      tester,
      tank: ean32.copyWith(fillCardId: 'c1', fillCardFills: 2),
      cards: choices({fillCard(): 2}),
    );
    await pick(tester, 'None');
    expect(reported.last.fillCardId, isNull);
    expect(reported.last.fillCardFills, isNull);
    expect(find.byTooltip('One more fill'), findsNothing);
  });

  testWidgets('a used-up card stays on the cylinder that has it', (
    tester,
  ) async {
    final reported = await pump(
      tester,
      tank: ean32.copyWith(fillCardId: 'c1', fillCardFills: 1),
      cards: choices({fillCard(capacity: 1): 1}),
    );
    expect(find.textContaining('Nitrox card · Used up'), findsOneWidget);
    // Another edit of the cylinder keeps it.
    await tester.ensureVisible(find.text('EAN36'));
    await tester.tap(find.text('EAN36'));
    await tester.pumpAndSettle();
    expect(reported.last.fillCardId, 'c1');
    expect(reported.last.fillCardFills, 1);
  });

  testWidgets('a card no longer known does not break the picker', (
    tester,
  ) async {
    await pump(
      tester,
      tank: ean32.copyWith(fillCardId: 'gone', fillCardFills: 1),
      cards: choices({fillCard(): 0}),
    );
    expect(tester.takeException(), isNull);
    expect(picker, findsOneWidget);
  });

  group('the suggestion', () {
    testWidgets('links the card only on the tap', (tester) async {
      final reported = await pump(
        tester,
        cards: choices({fillCard(): 3}),
        expanded: false,
      );
      expect(find.text('Use Nitrox card? (5 of 8 left)'), findsOneWidget);
      expect(reported, isEmpty);

      await tester.tap(find.text('Use'));
      await tester.pumpAndSettle();
      expect(reported.single.fillCardId, 'c1');
      expect(reported.single.fillCardFills, 1);
      expect(suggestion, findsNothing);
      // The closed row names it, still without opening the cylinder.
      expect(find.textContaining('Nitrox card'), findsOneWidget);
      expect(picker, findsNothing);
    });

    testWidgets('can be dismissed', (tester) async {
      var declined = 0;
      final reported = await pump(
        tester,
        cards: choices({fillCard(): 0}),
        expanded: false,
        onDeclined: () => declined++,
      );
      await tester.tap(find.byTooltip('Dismiss'));
      await tester.pumpAndSettle();
      expect(declined, 1);
      expect(reported, isEmpty);
    });

    testWidgets('is absent once declined, or on a trip cylinder', (
      tester,
    ) async {
      final cards = choices({fillCard(): 0});
      await pump(tester, cards: cards, offer: false, expanded: false);
      expect(suggestion, findsNothing);
      await pump(
        tester,
        tank: ean32.copyWith(tripCylinderId: 's'),
        cards: cards,
        expanded: false,
      );
      expect(suggestion, findsNothing);
    });
  });

  for (final width in [320.0, 900.0]) {
    testWidgets('a long card name fits at $width', (tester) async {
      final card = fillCard(
        name: 'The Extremely Long Dive Shop Nitrox Card 2026',
        expires: DateTime(2026, 12, 20),
      );
      await pump(tester, cards: choices({card: 0}), width: width);
      expect(tester.takeException(), isNull);
      await pick(tester, 'Extremely Long');
      expect(tester.takeException(), isNull);
      await pump(
        tester,
        cards: choices({card: 0}),
        width: width,
        expanded: false,
      );
      expect(tester.takeException(), isNull);
    });
  }
}
