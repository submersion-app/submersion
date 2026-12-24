import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/agent_access/data/writes/families/equipment_item_rules.dart';
import 'package:submersion/features/agent_access/data/writes/writable_entity.dart';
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

  const apart = EquipmentItem(
    id: 'e2',
    name: 'Demo BCD',
    type: EquipmentType.bcd,
    status: EquipmentStatus.rental,
    isActive: false,
  );

  test('an item kept out of the kit stays out through any other write', () {
    expect(nextItem(apart, {'name': 'Demo wing'}).isActive, isFalse);
    expect(nextItem(apart, {'status': 'rental'}).isActive, isFalse);
    expect(nextItem(apart, {'name': 'Demo wing'}).status, apart.status);
  });

  test('the diver\'s own gear marked as not owned stays in the kit', () {
    final own = apart.copyWith(status: EquipmentStatus.active, isActive: true);

    expect(nextItem(own, {'status': 'rental'}).isActive, isTrue);
  });

  test('gear not owned that the diver now has is dated today', () {
    final now = DateTime.now();
    final next = nextItem(apart, {'status': 'active'});

    expect(next.isActive, isTrue);
    expect(next.purchaseDate, DateTime(now.year, now.month, now.day));
    expect(nextItem(apart, {'status': 'sold'}).purchaseDate, isNull);
  });

  group('a part fitted to gear kept out of the kit', () {
    const unit = EquipmentItem(
      id: 'ccr',
      name: 'Club unit',
      type: EquipmentType.rebreather,
      status: EquipmentStatus.rental,
      isActive: false,
    );
    const cell = EquipmentItem(
      id: 'cell',
      name: 'My oxygen cell',
      type: EquipmentType.o2Cell,
      parentEquipmentId: 'ccr',
    );

    test('stays fitted through any other write', () {
      final next = nextItem(cell, {'notes': 'Serviced'}, parent: unit);
      expect(next.parentEquipmentId, 'ccr');
    });

    test('is not newly fitted to it', () {
      final loose = cell.copyWith(clearParentEquipmentId: true);
      final next = nextItem(loose, {
        'parent_equipment_id': 'ccr',
      }, parent: unit);
      expect(next.parentEquipmentId, isNull);
      // The same write onto one kept in the kit is allowed.
      final kept = nextItem(loose, {
        'parent_equipment_id': 'ccr',
      }, parent: unit.copyWith(isActive: true));
      expect(kept.parentEquipmentId, 'ccr');
    });
  });

  test('a change earlier in the set leaves the switch as it is stored', () {
    const soFar = SetSoFar(
      values: {
        ('equipment', 'e2'): {'status': 'rental'},
      },
    );
    bool inKit(EquipmentStatus stored) =>
        inKitSoFar(soFar, 'e2', stored: false, storedStatus: stored.name);

    expect(inKit(EquipmentStatus.rental), isFalse);
    expect(inKit(EquipmentStatus.wanted), isTrue);
  });

  test('a wishlist item that is bought is still dated today', () {
    final next = nextItem(wanted, {'status': 'active'});
    final now = DateTime.now();

    expect(next.purchaseDate, DateTime(now.year, now.month, now.day));
  });
}
