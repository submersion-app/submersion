import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/services/ownership_end.dart';

/// Where a status change leaves the end of ownership (issue #5588).
void main() {
  final today = DateTime(2026, 12, 11);
  final gone = DateTime(2010, 2, 1);
  const key = EquipmentAttrKeys.ownershipEndDate;

  EquipmentAttribute endOn(DateTime date) => EquipmentAttribute.curated(
    equipmentId: 'g1',
    key: key,
    valueNum: date.millisecondsSinceEpoch.toDouble(),
  );

  group('ownershipEndAfterStatus', () {
    test('an ending status with no date gets today', () {
      for (final status in [
        EquipmentStatus.retired,
        EquipmentStatus.sold,
        EquipmentStatus.lost,
      ]) {
        final end = ownershipEndAfterStatus(
          null,
          status,
          now: DateTime(2026, 12, 11, 15, 42),
        );
        expect(end?.key, key, reason: status.name);
        expect(
          end?.valueNum,
          today.millisecondsSinceEpoch.toDouble(),
          reason: 'the calendar day, not the moment',
        );
      }
    });

    test('a date already there stays, from Retired to Sold', () {
      final kept = endOn(gone);
      expect(
        ownershipEndAfterStatus(kept, EquipmentStatus.sold, now: today),
        same(kept),
      );
    });

    test('any other status clears it', () {
      for (final status in [
        EquipmentStatus.active,
        EquipmentStatus.spare,
        EquipmentStatus.needsService,
        EquipmentStatus.inService,
        EquipmentStatus.loaned,
        EquipmentStatus.wanted,
      ]) {
        expect(
          ownershipEndAfterStatus(endOn(gone), status, now: today),
          isNull,
          reason: status.name,
        );
      }
    });

    test('a stored date comes back after an undone change', () {
      final stored = endOn(gone);
      expect(
        ownershipEndAfterStatus(
          null,
          EquipmentStatus.retired,
          now: today,
          restore: stored,
        ),
        same(stored),
      );
    });

    test('the list helper swaps only the end date', () {
      final other = EquipmentAttribute.curated(
        equipmentId: 'g1',
        key: EquipmentAttrKeys.sku,
        valueText: 'X1',
      );
      final kept = [other, endOn(gone)];
      expect(
        withOwnershipEndAfterStatus(kept, EquipmentStatus.sold, now: today),
        same(kept),
      );
      expect(
        withOwnershipEndAfterStatus(kept, EquipmentStatus.active, now: today),
        [other],
      );
      final stamped = withOwnershipEndAfterStatus(
        [other],
        EquipmentStatus.lost,
        now: today,
      );
      expect(stamped.first, other);
      expect(stamped.last.valueNum, today.millisecondsSinceEpoch.toDouble());
    });
  });
}
