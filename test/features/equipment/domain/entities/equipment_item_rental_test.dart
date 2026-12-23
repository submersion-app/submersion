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
    expect(EquipmentStatus.rental.displayName, 'Rental');
    expect(
      EquipmentStatus.values.indexOf(EquipmentStatus.rental),
      EquipmentStatus.values.indexOf(EquipmentStatus.spare) + 1,
    );
  });
}
