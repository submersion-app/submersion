import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/fill_card_rules.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/fill_gas_kind.dart';
import 'package:submersion/features/equipment/domain/services/fill_card_usage.dart';

import '../../../../helpers/fill_cards.dart';

/// Which fill card a tank is offered and what its fills cost (issue #6093).
void main() {
  const ean32 = GasMix(o2: 32);
  const tank = DiveTank(id: 't', gasMix: ean32);
  // Dive times are the wall clock held as UTC.
  final diveDate = DateTime.utc(2026, 12, 14, 10);

  FillCardUsage used(EquipmentItem card, int fills) =>
      FillCardUsage.of(card, usedOnDives: fills);
  Map<String, FillCardUsage> unused(List<EquipmentItem> cards) => {
    for (final c in cards) c.id: used(c, 0),
  };

  group('gas kinds', () {
    test('each mix has its kind, and pure oxygen has none', () {
      expect(gasKindOfMix(const GasMix()), FillGasKind.air);
      expect(gasKindOfMix(ean32), FillGasKind.nitrox);
      expect(gasKindOfMix(const GasMix(o2: 18, he: 45)), FillGasKind.trimix);
      expect(gasKindOfMix(const GasMix(o2: 100)), isNull);
    });

    test('an any-gas card matches every mix, oxygen included', () {
      const oxygen = GasMix(o2: 100);
      expect(cardMatchesMix(FillGasKind.any, oxygen), isTrue);
      expect(cardMatchesMix(FillGasKind.nitrox, oxygen), isFalse);
      expect(cardMatchesMix(FillGasKind.nitrox, ean32), isTrue);
      expect(cardMatchesMix(FillGasKind.air, ean32), isFalse);
    });
  });

  group('cardIsPickable', () {
    bool pickable(EquipmentItem card, {int fills = 0}) =>
        cardIsPickable(card, used(card, fills), diveDate);

    test('needs a fill left', () {
      expect(pickable(fillCard(capacity: 2), fills: 1), isTrue);
      expect(pickable(fillCard(capacity: 2), fills: 2), isFalse);
      expect(pickable(fillCard(capacity: null), fills: 40), isTrue);
    });

    test('needs a card in use', () {
      for (final status in [
        EquipmentStatus.retired,
        EquipmentStatus.sold,
        EquipmentStatus.lost,
        EquipmentStatus.wanted,
      ]) {
        expect(pickable(fillCard(status: status)), isFalse, reason: '$status');
      }
    });

    test('holds through the expiry day and no longer', () {
      expect(pickable(fillCard(expires: DateTime(2026, 12, 14))), isTrue);
      expect(pickable(fillCard(expires: DateTime(2026, 12, 13))), isFalse);
    });
  });

  test('cards are listed by kind match, then any gas, then the rest', () {
    final cards = [
      fillCard(id: 'air', name: 'A air', kind: FillGasKind.air),
      fillCard(id: 'any', name: 'B any', kind: FillGasKind.any),
      fillCard(id: 'n2', name: 'Z nitrox'),
      fillCard(id: 'n1', name: 'C nitrox'),
    ];
    expect(
      [for (final c in orderCardsForMix(cards, ean32)) c.id],
      ['n1', 'n2', 'any', 'air'],
    );
  });

  test('one cylinder logged twice keeps one card and one count', () {
    const none = (cardId: null, fills: null);
    // The first row with a card gives it.
    expect(
      foldFillCardLinks((cardId: 'a', fills: 1), (cardId: 'b', fills: 2)),
      (cardId: 'a', fills: 1),
    );
    expect(foldFillCardLinks(none, (cardId: 'b', fills: 2)), (
      cardId: 'b',
      fills: 2,
    ));
    // Both naming one card is one fill recorded twice, not two fills.
    expect(
      foldFillCardLinks((cardId: 'a', fills: 1), (cardId: 'a', fills: 1)),
      (cardId: 'a', fills: 1),
    );
    expect(
      foldFillCardLinks((cardId: 'a', fills: 1), (cardId: 'a', fills: 2)),
      (cardId: 'a', fills: 2),
    );
    expect(foldFillCardLinks(none, none), none);
  });

  test('a twin set takes two fills, any other cylinder one', () {
    for (final role in TankRole.values) {
      expect(
        defaultFillsFor(role),
        role == TankRole.twinSet ? 2 : 1,
        reason: role.name,
      );
    }
  });

  group('suggestedFillCard', () {
    String? suggested(
      List<EquipmentItem> cards, {
      DiveTank of = tank,
      Map<String, FillCardUsage>? usages,
    }) => suggestedFillCard(
      tank: of,
      diveDate: diveDate,
      cards: cards,
      usages: usages ?? unused(cards),
    )?.id;

    test('offers a card of the gas with fills left', () {
      expect(suggested([fillCard()]), 'c1');
      expect(suggested([fillCard(kind: FillGasKind.air)]), isNull);
      final spent = fillCard(capacity: 1);
      expect(suggested([spent], usages: {'c1': used(spent, 1)}), isNull);
    });

    test('never for a tank that has a card, a rental slot or a hose', () {
      final cards = [fillCard()];
      expect(suggested(cards, of: tank.copyWith(fillCardId: 'x')), isNull);
      expect(suggested(cards, of: tank.copyWith(tripCylinderId: 's')), isNull);
      expect(
        suggested(cards, of: tank.copyWith(role: TankRole.surfaceSupply)),
        isNull,
      );
    });

    test('never for a dive before the card was bought', () {
      expect(suggested([fillCard(bought: DateTime(2026, 12, 15))]), isNull);
      expect(suggested([fillCard(bought: DateTime(2026, 12, 14))]), 'c1');
    });

    test('a card of the exact gas goes before an any-gas card', () {
      expect(
        suggested([
          fillCard(
            id: 'any',
            kind: FillGasKind.any,
            expires: DateTime(2026, 12, 20),
          ),
          fillCard(id: 'exact'),
        ]),
        'exact',
      );
    });

    test('then the one expiring soonest, then the one bought first', () {
      final late = fillCard(id: 'late', expires: DateTime(2027, 6));
      final soon = fillCard(id: 'soon', expires: DateTime(2027, 2));
      final old = fillCard(id: 'old', bought: DateTime(2026));
      final recent = fillCard(id: 'recent', bought: DateTime(2026, 6));
      expect(suggested([recent, late, old, soon]), 'soon');
      expect(suggested([recent, old]), 'old');
    });
  });

  test('an edit counts its own unsaved fills, once', () {
    final card = fillCard(capacity: 8);
    final other = fillCard(id: 'c2', capacity: 8);
    const none = DiveTank(id: 'x');
    DiveTank on(String id, String card, int fills) =>
        DiveTank(id: id, fillCardId: card, fillCardFills: fills);
    // Three fills stored, two of them this dive's.
    final usages = {'c1': used(card, 3), 'c2': used(other, 0)};

    final edited = fillCardUsagesInEdit(
      usages,
      stored: [on('a', 'c1', 2), none],
      working: [on('a', 'c1', 1), on('b', 'c2', 2), none],
    );
    expect(edited['c1']!.usedOnDives, 2);
    expect(edited['c2']!.usedOnDives, 2);
  });

  test('a cylinder made a hose in the edit gives its fill back', () {
    final card = fillCard(capacity: 1);
    const stored = DiveTank(id: 'a', fillCardId: 'c1', fillCardFills: 1);
    // The editor keeps the card on a hose, so switching back restores it.
    final edited = fillCardUsagesInEdit(
      {'c1': used(card, 1)},
      stored: const [stored],
      working: [stored.copyWith(role: TankRole.surfaceSupply)],
    );
    expect(edited['c1']!.left, 1);
  });

  test('a tank is listed the cards it can use, and the one it has', () {
    final spent = fillCard(id: 'spent', name: 'Spent', capacity: 1);
    final open = fillCard(id: 'open', name: 'Open');
    final choices = (
      cards: [spent, open],
      usages: {'spent': used(spent, 1), 'open': used(open, 0)},
      keptBy: const <String, Set<String>>{},
    );
    List<String> listed(DiveTank tank) => [
      for (final c in fillCardsForTank(tank, choices, diveDate)) c.id,
    ];
    expect(listed(tank), ['open']);
    expect(listed(tank.copyWith(fillCardId: 'spent')), ['open', 'spent']);
    expect(listed(tank.copyWith(role: TankRole.surfaceSupply)), isEmpty);
  });

  test('a card the diver can no longer use is listed only for the cylinder '
      'stored with it', () {
    final gone = fillCard(id: 'gone');
    final choices = (
      cards: [gone],
      usages: {'gone': used(gone, 1)},
      keptBy: {
        'gone': {'had'},
      },
    );
    bool listed(DiveTank tank) =>
        fillCardsForTank(tank, choices, diveDate).isNotEmpty;
    expect(listed(tank.copyWith(id: 'had')), isTrue);
    expect(listed(tank.copyWith(id: 'other')), isFalse);
    // Named on it now, whatever is stored.
    expect(listed(tank.copyWith(id: 'other', fillCardId: 'gone')), isTrue);
  });

  group('diveFillShare', () {
    DiveTank on(String card, int fills) =>
        tank.copyWith(fillCardId: card, fillCardFills: fills);
    DiveFillShare share(List<DiveTank> tanks, List<EquipmentItem> cards) =>
        diveFillShare(tanks, unused(cards));

    test('keeps two currencies apart', () {
      final result = share(
        [on('tx', 2), on('nx', 1)],
        [
          fillCard(id: 'tx', capacity: 10, price: 320),
          fillCard(id: 'nx', capacity: 8, price: 60, currency: 'GBP'),
        ],
      );
      expect(result.fills, 3);
      expect(result.byCurrency, {'EUR': 64.0, 'GBP': 7.5});
    });

    test('adds two cards of one currency', () {
      final result = share(
        [on('a', 1), on('b', 1)],
        [
          fillCard(id: 'a', capacity: 10, price: 100),
          fillCard(id: 'b', capacity: 10, price: 50),
        ],
      );
      expect(result.byCurrency, {'EUR': 15.0});
    });

    test('a card with no price per fill adds fills and no money', () {
      final result = share([on('c1', 2)], [fillCard(capacity: null, price: 9)]);
      expect(result.fills, 2);
      expect(result.byCurrency, isEmpty);
    });

    test('a hose adds nothing, whatever card it still names', () {
      final result = share(
        [on('c1', 1).copyWith(role: TankRole.surfaceSupply)],
        [fillCard(price: 80)],
      );
      expect(result.fills, 0);
      expect(result.byCurrency, isEmpty);
    });

    test('a tank with no card, or one no longer known, adds nothing', () {
      final result = share([tank, on('gone', 1)], [fillCard(price: 80)]);
      expect(result.fills, 0);
      expect(result.byCurrency, isEmpty);
    });
  });
}
