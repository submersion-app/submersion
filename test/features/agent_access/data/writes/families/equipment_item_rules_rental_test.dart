import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/agent_access/data/writes/families/equipment_item_rules.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';

/// An agent's status change to Rental (issue #5838): gear the diver dives
/// but does not own, so it is in the kit and was never bought.
void main() {
  const wanted = EquipmentItem(
    id: 'e1',
    name: '7mm wetsuit',
    type: EquipmentType.wetsuit,
    status: EquipmentStatus.wanted,
    isActive: false,
  );

  test(
    'a wishlist item that is rented is in the kit with no purchase date',
    () {
      final next = nextItem(wanted, {'status': 'rental'});

      expect(next.status, EquipmentStatus.rental);
      expect(next.isActive, isTrue);
      expect(next.purchaseDate, isNull);
    },
  );

  test('a wishlist item that is bought is still dated today', () {
    final next = nextItem(wanted, {'status': 'active'});
    final now = DateTime.now();

    expect(next.purchaseDate, DateTime(now.year, now.month, now.day));
  });
}
