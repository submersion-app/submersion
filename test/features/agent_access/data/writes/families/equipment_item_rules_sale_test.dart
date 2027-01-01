import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/agent_access/data/writes/families/equipment_item_rules.dart';
import 'package:submersion/features/agent_access/data/writes/writable_entity.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';

/// An agent's edit follows the sale rules the editor saves by (issue #6254):
/// only Sold gear has a sale, and the buyer's link is carried, not written.
void main() {
  const owned = EquipmentItem(
    id: 'e1',
    name: 'Reg',
    type: EquipmentType.regulator,
    purchaseCurrency: 'SEK',
  );
  final sold = EquipmentItem(
    id: 'e1',
    name: 'Reg',
    type: EquipmentType.regulator,
    status: EquipmentStatus.sold,
    isActive: false,
    buyerBuddyId: 'b1',
    salePrice: 250,
    saleCurrency: 'EUR',
    attributes: [
      EquipmentAttribute.curated(
        equipmentId: 'e1',
        key: EquipmentAttrKeys.buyer,
        valueText: 'Anna Berg',
      ),
    ],
  );

  group('nextItem', () {
    test('an unrelated edit keeps the whole sale', () {
      final next = nextItem(sold, {'notes': 'Boxed'});
      expect(next.buyerBuddyId, 'b1');
      expect(next.buyer, 'Anna Berg');
      expect((next.salePrice, next.saleCurrency), (250, 'EUR'));
      expect(derivedFields(sold, next, {'notes': 'Boxed'}), isEmpty);
    });

    test('a dive centre buyer is kept too', () {
      final shop = sold.copyWith(
        clearBuyerLinks: true,
        buyerDiveCenterId: 'c1',
      );
      expect(nextItem(shop, {'notes': 'Boxed'}).buyerDiveCenterId, 'c1');
    });

    test('sold and priced at once, in the purchase currency', () {
      final values = {'status': 'sold', 'sale_price': 300.0};
      final next = nextItem(owned, values);
      expect((next.salePrice, next.saleCurrency), (300, 'SEK'));
      // The plan lists what the save adds.
      expect(derivedFields(owned, next, values)['sale_currency'], 'SEK');
    });

    test('bringing gear back lists the sale it clears', () {
      final values = {'status': 'active'};
      final next = nextItem(sold, values);
      expect(next.salePrice, isNull);
      expect(next.buyer, isNull);
      final derived = derivedFields(sold, next, values);
      for (final key in ['sale_price', 'sale_currency', 'buyer_buddy_id']) {
        expect(derived, containsPair(key, null), reason: key);
      }
    });

    test('clearing the price clears its currency', () {
      final next = nextItem(sold, {'sale_price': null});
      expect(next.salePrice, isNull);
      expect(next.saleCurrency, isNull);
      expect(next.buyerBuddyId, 'b1');
    });
  });

  group('saleProblem', () {
    const buyer =
        '[{"key":"buyer","is_custom":false,"value_text":"Anna Berg"}]';

    for (final (what, values) in <(String, Map<String, Object?>)>[
      ('a price', {'sale_price': 250.0}),
      ('a currency', {'sale_currency': 'EUR'}),
      ('a buyer', {'attributes': buyer}),
    ]) {
      test('$what on gear still in use is refused', () {
        final block = saleProblem(
          stored: 'active',
          storedPrice: null,
          values: values,
        );
        expect(block!.reason, BlockReason.invalidValue);
        expect(block.detail, contains('sold'));
      });
    }

    test('a price on gear leaving Sold in the same change is refused', () {
      expect(
        saleProblem(
          stored: 'sold',
          storedPrice: 250,
          values: {'status': 'active', 'sale_price': 200.0},
        ),
        isNotNull,
      );
    });

    test('a currency with no price is refused, not dropped', () {
      for (final values in [
        {'sale_currency': 'EUR'},
        {'sale_currency': 'EUR', 'sale_price': null},
      ]) {
        final block = saleProblem(
          stored: 'sold',
          storedPrice: values.containsKey('sale_price') ? 250 : null,
          values: values,
        );
        expect(block!.detail, contains('sale_price'));
      }
    });

    test('what may be written passes', () {
      for (final (stored, price, values)
          in <(String?, double?, Map<String, Object?>)>[
            ('sold', null, {'sale_price': 0.0}),
            ('sold', 250, {'sale_currency': 'EUR'}),
            ('active', null, {'status': 'sold', 'sale_price': 250.0}),
            (null, null, {'status': 'sold', 'attributes': buyer}),
            ('active', null, {'sale_price': null}),
            ('active', null, {'notes': 'Boxed'}),
            // The diver's own field of that name is no sale.
            (
              'active',
              null,
              {
                'attributes':
                    '[{"key":"buyer","is_custom":true,"value_text":"x"}]',
              },
            ),
          ]) {
        expect(
          saleProblem(stored: stored, storedPrice: price, values: values),
          isNull,
          reason: '$values',
        );
      }
    });
  });
}
