import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';

/// The sale a gear item records (issue #6254).
void main() {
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
        valueText: 'Anna',
      ),
    ],
  );

  test('copyWith keeps the sale', () {
    final copy = sold.copyWith(name: 'Reg 2');
    expect(copy.buyerBuddyId, 'b1');
    expect(copy.salePrice, 250);
    expect(copy.saleCurrency, 'EUR');
    expect(copy.buyer, 'Anna');
  });

  test('copyWith moves a buyer from a buddy to a centre', () {
    final moved = sold.copyWith(clearBuyerLinks: true, buyerDiveCenterId: 'c1');
    expect(moved.buyerBuddyId, isNull);
    expect(moved.buyerDiveCenterId, 'c1');
    expect(moved.salePrice, 250);
  });

  test('clearSale drops the links, the price and the currency', () {
    final cleared = sold.copyWith(clearSale: true);
    expect(cleared.buyerBuddyId, isNull);
    expect(cleared.buyerDiveCenterId, isNull);
    expect(cleared.salePrice, isNull);
    expect(cleared.saleCurrency, isNull);
  });

  test('items differing in one sale value are not equal', () {
    expect(sold.copyWith(salePrice: 251), isNot(sold));
    expect(sold.copyWith(saleCurrency: 'USD'), isNot(sold));
    expect(sold.copyWith(buyerBuddyId: 'b2'), isNot(sold));
    expect(sold.copyWith(buyerDiveCenterId: 'c1'), isNot(sold));
  });

  test('only a Sold status is sold', () {
    for (final status in EquipmentStatus.values) {
      final item = EquipmentItem(
        id: 'e1',
        name: 'Reg',
        type: EquipmentType.regulator,
        status: status,
      );
      expect(item.isSold, status == EquipmentStatus.sold, reason: status.name);
    }
  });

  test('every type can carry a buyer, outside the generic sections', () {
    for (final type in EquipmentType.values) {
      final def = EquipmentAttributeCatalog.attributesFor(
        type,
      ).singleWhere((d) => d.key == EquipmentAttrKeys.buyer);
      expect(def.kind, AttributeKind.text);
      expect(def.group, AttributeGroup.ownership);
    }
  });
}
