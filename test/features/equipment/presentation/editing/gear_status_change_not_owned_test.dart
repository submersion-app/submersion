import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_item_edit_fields.dart';
import 'package:submersion/features/equipment/presentation/editing/gear_status_change.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// The purchase date a status change fills in when gear the diver did not
/// own becomes theirs (issue #3326).
void main() {
  final now = DateTime(2026, 12, 23, 9);
  final today = DateTime(2026, 12, 23);

  EditSession<EquipmentItem> sitting(
    EquipmentStatus status, {
    DateTime? purchased,
  }) {
    final session = EditSession(
      EquipmentItem(
        id: 'g1',
        name: 'Zeagle',
        type: EquipmentType.bcd,
        status: status,
        isActive: gearIsActive(status),
        purchaseDate: purchased,
      ),
    );
    addTearDown(session.dispose);
    return session;
  }

  DateTime? dateAfter(
    EditSession<EquipmentItem> session,
    List<EquipmentStatus> steps,
  ) {
    for (final to in steps) {
      setGearStatus(session, to, now: now);
    }
    return session.working.purchaseDate;
  }

  test('a status that means the diver has it dates the purchase today', () {
    for (final to in [
      EquipmentStatus.active,
      EquipmentStatus.spare,
      EquipmentStatus.needsService,
      EquipmentStatus.inService,
      EquipmentStatus.loaned,
    ]) {
      expect(
        dateAfter(sitting(EquipmentStatus.notOwned), [to]),
        today,
        reason: to.name,
      );
    }
  });

  test('a status that does not leaves the date empty', () {
    for (final to in [
      EquipmentStatus.wanted,
      EquipmentStatus.retired,
      EquipmentStatus.sold,
      EquipmentStatus.lost,
    ]) {
      expect(
        dateAfter(sitting(EquipmentStatus.notOwned), [to]),
        isNull,
        reason: to.name,
      );
    }
  });

  test('a stored purchase date is kept', () {
    final stored = DateTime(2024, 5, 6);
    expect(
      dateAfter(sitting(EquipmentStatus.notOwned, purchased: stored), [
        EquipmentStatus.active,
        EquipmentStatus.notOwned,
      ]),
      stored,
    );
  });

  test('the diver\'s own gear is never dated, changed and back included', () {
    expect(
      dateAfter(sitting(EquipmentStatus.active), [
        EquipmentStatus.spare,
        EquipmentStatus.notOwned,
        EquipmentStatus.active,
      ]),
      isNull,
    );
  });

  test('changing back takes the filled-in date back', () {
    final session = sitting(EquipmentStatus.notOwned);
    expect(
      dateAfter(session, [EquipmentStatus.active, EquipmentStatus.notOwned]),
      isNull,
    );
    expect(session.isDirty, isFalse);
    // And fills it again on a second try.
    expect(dateAfter(session, [EquipmentStatus.spare]), today);
    // Through a status that would not have filled it either.
    expect(dateAfter(session, [EquipmentStatus.sold]), isNull);
  });

  test('a date the diver picked, or cleared, stands', () {
    final picked = DateTime(2025, 1, 2);
    final session = sitting(EquipmentStatus.notOwned);
    dateAfter(session, [EquipmentStatus.active]);
    session.set(gearPurchaseDateField, picked);
    expect(dateAfter(session, [EquipmentStatus.notOwned]), picked);

    final cleared = sitting(EquipmentStatus.notOwned);
    dateAfter(cleared, [EquipmentStatus.active]);
    cleared.set(gearPurchaseDateField, null);
    expect(dateAfter(cleared, [EquipmentStatus.spare]), isNull);
  });
}
