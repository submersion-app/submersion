import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/buddies/domain/entities/buddy.dart';
import 'package:submersion/features/dive_centers/domain/entities/dive_center.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_seller.dart';

/// Reading a sold gear item's buyer (issue #6254), next to its seller.
void main() {
  final t = DateTime(2025);
  final anna = Buddy(id: 'b1', name: 'Anna B.', createdAt: t, updatedAt: t);
  final anchor = DiveCenter(
    id: 'c1',
    name: 'Anchor Dive',
    createdAt: t,
    updatedAt: t,
  );

  EquipmentItem item({
    String? name,
    String? buddy,
    String? centre,
    EquipmentStatus status = EquipmentStatus.sold,
  }) => EquipmentItem(
    id: 'e1',
    name: 'Reg',
    type: EquipmentType.regulator,
    status: status,
    sellerDiveCenterId: 'c1',
    buyerBuddyId: buddy,
    buyerDiveCenterId: centre,
    attributes: [
      if (name != null)
        EquipmentAttribute.curated(
          equipmentId: 'e1',
          key: 'buyer',
          valueText: name,
        ),
    ],
  );

  EquipmentSeller? resolve(
    EquipmentItem i, {
    GearContactRole role = GearContactRole.buyer,
  }) => resolveEquipmentSeller(
    i,
    buddies: {anna.id: anna},
    centers: {anchor.id: anchor},
    role: role,
  );

  test('a linked buddy or centre reads with its current name', () {
    expect(
      resolve(item(name: 'Anna', buddy: 'b1')),
      const EquipmentSeller(
        kind: EquipmentSellerKind.buddy,
        id: 'b1',
        name: 'Anna B.',
      ),
    );
    expect(resolve(item(name: 'Anchor', centre: 'c1'))!.name, 'Anchor Dive');
  });

  test('a link this profile cannot open reads as the typed name', () {
    final buyer = resolve(item(name: 'Lars Holm', buddy: 'b9'))!;
    expect(buyer.kind, EquipmentSellerKind.typed);
    expect(buyer.name, 'Lars Holm');
  });

  test('no buyer reads as none, whoever sold it', () {
    expect(resolve(item()), isNull);
    expect(resolve(item(), role: GearContactRole.seller)!.name, 'Anchor Dive');
  });

  test('gear that is not Sold has no buyer, though a sync left one', () {
    for (final status in EquipmentStatus.values) {
      if (status == EquipmentStatus.sold) continue;
      expect(
        resolve(item(name: 'Anna', buddy: 'b1', status: status)),
        isNull,
        reason: status.name,
      );
    }
  });
}
