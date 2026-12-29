import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/reports/inventory_report.dart';
import 'package:submersion/features/equipment/domain/reports/report_gear_sets.dart';

import '../../../../helpers/fill_cards.dart';

/// A fill card is gas, not gear (issue #6093): its price counts in dive
/// spending, so no gear report adds it up.
void main() {
  final card = fillCard(diverId: 'me', price: 75);
  const regulator = EquipmentItem(
    id: 'reg',
    diverId: 'me',
    name: 'Reg',
    type: EquipmentType.regulator,
    purchasePrice: 500,
    purchaseCurrency: 'EUR',
  );

  test('a card is held today, and in no report of gear worn or its cost', () {
    expect(isOwnedNow(card, 'me'), isTrue);
    expect(isServiceable(card), isFalse);
    expect(isEverOwned(card, 'me'), isFalse);
    expect(isIdleCandidate(card, 'me'), isFalse);
  });

  test('the inventory lists a card and leaves its price out', () {
    final report = buildInventoryReport(
      items: [
        card,
        fillCard(id: 'c2', diverId: 'me'),
        regulator,
      ],
      locations: const {},
      options: const InventoryReportOptions(),
      diverId: 'me',
      fallbackCurrency: 'EUR',
    );
    expect([
      for (final g in report.groups) ...g.rows.map((r) => r.item.id),
    ], unorderedEquals(['c1', 'c2', 'reg']));
    expect(report.totals.map((e) => (e.key, e.value)), [('EUR', 500.0)]);
    // Nor is a card with no price gear the diver forgot to price.
    expect(report.unpricedCount, 0);
  });
}
