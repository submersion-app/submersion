import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_seller_rules.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';

import '../../../../helpers/test_database.dart';

/// The rules a buyer goes through on a save (issue #6254): the seller's,
/// each contact judged on its own.
void main() {
  late AppDatabase db;

  setUp(() async {
    db = await setUpTestDatabase();
    // Renamed since the item was linked: the snapshot still says "Anna".
    await db.customStatement(
      'INSERT INTO buddies (id, name, created_at, updated_at) '
      "VALUES ('b1', 'Anna B.', 0, 0)",
    );
  });
  tearDown(tearDownTestDatabase);

  EquipmentItem item({
    String buyer = 'Anna',
    String? buddy = 'b1',
    String? centre,
    String seller = 'Anna',
  }) => EquipmentItem(
    id: 'e1',
    name: 'Reg',
    type: EquipmentType.regulator,
    status: EquipmentStatus.sold,
    isActive: false,
    sellerBuddyId: 'b1',
    buyerBuddyId: buddy,
    buyerDiveCenterId: centre,
    attributes: [
      for (final (key, name) in [('retailer', seller), ('buyer', buyer)])
        EquipmentAttribute.curated(
          equipmentId: 'e1',
          key: key,
          valueText: name,
        ),
    ],
  );

  test('a buddy and a centre together are refused', () async {
    await expectLater(
      applySellerRules(db, stored: null, next: item(centre: 'c1')),
      throwsArgumentError,
    );
  });

  test('a buyer name edited elsewhere drops only the buyer link', () async {
    final next = await applySellerRules(
      db,
      stored: item(),
      next: item(buyer: 'Lars Holm'),
    );
    expect(next.buyerBuddyId, isNull);
    expect(next.buyer, 'Lars Holm');
    expect(next.sellerBuddyId, 'b1');
  });

  test('a seller name edited elsewhere drops only the seller link', () async {
    final next = await applySellerRules(
      db,
      stored: item(),
      next: item(seller: 'Lars Holm'),
    );
    expect(next.sellerBuddyId, isNull);
    expect(next.buyerBuddyId, 'b1');
  });

  test('an unrelated save refreshes both names of a renamed buddy', () async {
    final next = await applySellerRules(
      db,
      stored: item(),
      next: item().copyWith(name: 'Reg 2'),
    );
    expect(next.buyer, 'Anna B.');
    expect(next.retailer, 'Anna B.');
    expect(next.buyerBuddyId, 'b1');
  });
}
