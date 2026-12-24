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

  // A retired rental keeps Rental underneath, so reactivating it brings
  // Rental back and not owned gear.
  group('a rental that is retired', () {
    const rental = EquipmentItem(
      id: 'e2',
      name: 'Rental BCD',
      type: EquipmentType.bcd,
      status: EquipmentStatus.rental,
    );

    test('reads Retired and stays a rental underneath', () {
      final next = nextItem(rental, {'status': 'retired'});

      expect(next.isActive, isFalse);
      expect(next.effectiveStatus, EquipmentStatus.retired);
      expect(next.status, EquipmentStatus.rental);
    });

    test('keeps that through a write that leaves the status out', () {
      final retired = nextItem(rental, {'status': 'retired'});
      final next = nextItem(retired, {'notes': 'Returned to the shop'});

      expect(next.status, EquipmentStatus.rental);
      expect(next.isActive, isFalse);
    });

    test('takes any other status the agent writes', () {
      final retired = nextItem(rental, {'status': 'retired'});

      expect(
        nextItem(retired, {'status': 'active'}).status,
        EquipmentStatus.active,
      );
      expect(nextItem(retired, {'status': 'rental'}).isActive, isTrue);
    });
  });

  test('a wishlist item that is bought is still dated today', () {
    final next = nextItem(wanted, {'status': 'active'});
    final now = DateTime.now();

    expect(next.purchaseDate, DateTime(now.year, now.month, now.day));
  });
}
