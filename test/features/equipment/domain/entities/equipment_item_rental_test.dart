import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_edit_fields.dart';

/// Rental gear (issue #5838): dived but not owned.
void main() {
  EquipmentItem item({required EquipmentStatus status, bool isActive = true}) =>
      EquipmentItem(
        id: 'g1',
        name: '7mm wetsuit',
        type: EquipmentType.wetsuit,
        status: status,
        isActive: isActive,
      );

  test('a rental is in the kit but not maintained', () {
    final rental = item(status: EquipmentStatus.rental);
    expect(rental.isRental, isTrue);
    expect(rental.isFitted, isTrue);
    expect(rental.isMaintained, isFalse);
    expect(rental.hasLeftKit, isFalse);
    expect(rental.hasEndedOwnership, isFalse);
    expect(rental.effectiveStatus, EquipmentStatus.rental);
    expect(gearIsActive(EquipmentStatus.rental), isTrue);
  });

  test('a rental with the switch off is outside the kit, never retired', () {
    final kept = item(status: EquipmentStatus.rental);
    final apart = item(status: EquipmentStatus.rental, isActive: false);

    expect([kept.isFitted, apart.isFitted], [true, false]);
    expect([kept.isOutsideKit, apart.isOutsideKit], [false, true]);
    expect([kept.hasLeftKit, apart.hasLeftKit], [false, false]);
    expect([kept.isMaintained, apart.isMaintained], [false, false]);
    expect(apart.effectiveStatus, EquipmentStatus.rental);
    expect(apart.hasEndedOwnership, isFalse);
    expect(gearIsActive(EquipmentStatus.rental, kept: false), isFalse);
    expect(gearIsActive(EquipmentStatus.active, kept: false), isTrue);
  });

  test('a rental was never owned, so it has no ownership time', () {
    final bought = DateTime(2020, 1, 1);
    final rental = item(
      status: EquipmentStatus.rental,
    ).copyWith(purchaseDate: bought);
    final owned = item(
      status: EquipmentStatus.active,
    ).copyWith(purchaseDate: bought);

    expect(rental.ownershipDuration, isNull);
    expect(owned.ownershipDuration, isNotNull);
  });

  test('active and spare gear is maintained', () {
    expect(item(status: EquipmentStatus.active).isMaintained, isTrue);
    expect(item(status: EquipmentStatus.spare).isMaintained, isTrue);
    expect(item(status: EquipmentStatus.active).isRental, isFalse);
  });

  test('wanted and retired gear is not maintained', () {
    expect(
      item(status: EquipmentStatus.wanted, isActive: false).isMaintained,
      isFalse,
    );
    expect(
      item(status: EquipmentStatus.retired, isActive: false).isMaintained,
      isFalse,
    );
  });

  test('the status is stored as rental and sits after Spare', () {
    expect(EquipmentStatus.rental.name, 'rental');
    expect(EquipmentStatus.rental.displayName, 'Not Owned');
    expect(
      EquipmentStatus.values.indexOf(EquipmentStatus.rental),
      EquipmentStatus.values.indexOf(EquipmentStatus.spare) + 1,
    );
  });
}
