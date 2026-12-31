import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/services/equipment_sale.dart';

/// Which items hold a sale, and in what shape (issue #6254).
void main() {
  final sku = EquipmentAttribute.curated(
    equipmentId: 'e1',
    key: EquipmentAttrKeys.sku,
    valueText: 'X1',
  );
  // The diver's own field that happens to share the key.
  const own = EquipmentAttribute(
    id: 'own',
    equipmentId: 'e1',
    key: EquipmentAttrKeys.buyer,
    isCustom: true,
    valueText: 'mine',
  );

  EquipmentItem item(
    EquipmentStatus status, {
    double? price = 250,
    String? currency = 'EUR',
    bool isActive = false,
  }) => EquipmentItem(
    id: 'e1',
    name: 'Reg',
    type: EquipmentType.regulator,
    status: status,
    isActive: isActive,
    purchaseCurrency: 'SEK',
    buyerBuddyId: 'b1',
    salePrice: price,
    saleCurrency: currency,
    attributes: [
      sku,
      own,
      EquipmentAttribute.curated(
        equipmentId: 'e1',
        key: EquipmentAttrKeys.buyer,
        valueText: 'Anna',
      ),
    ],
  );

  test('Sold gear keeps its sale untouched', () {
    final sold = item(EquipmentStatus.sold);
    expect(withSaleRules(sold), same(sold));
  });

  test('any other status has no sale, and keeps everything else', () {
    for (final status in EquipmentStatus.values) {
      if (status == EquipmentStatus.sold) continue;
      final next = withSaleRules(item(status));
      expect(next.buyerBuddyId, isNull, reason: status.name);
      expect(next.salePrice, isNull, reason: status.name);
      expect(next.saleCurrency, isNull, reason: status.name);
      expect(next.attributes, [sku, own], reason: status.name);
    }
  });

  test('an unsold item with no sale is returned as it is', () {
    const plain = EquipmentItem(
      id: 'e1',
      name: 'Reg',
      type: EquipmentType.regulator,
    );
    expect(withSaleRules(plain), same(plain));
  });

  test('gear given away keeps its price of zero', () {
    expect(withSaleRules(item(EquipmentStatus.sold, price: 0)).salePrice, 0);
  });

  test('no price has no currency', () {
    final next = withSaleRules(item(EquipmentStatus.sold, price: null));
    expect(next.saleCurrency, isNull);
    expect(next.buyer, 'Anna');
  });

  test('a price with no currency takes the purchase currency', () {
    for (final blank in [null, '  ']) {
      final next = withSaleRules(item(EquipmentStatus.sold, currency: blank));
      expect(next.saleCurrency, 'SEK');
    }
  });
}
