import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_type_groups.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_type_order.dart';

/// The picker's groups (#5248) are the canonical order's comment-only
/// families made into data; these tests keep the two from drifting apart.
void main() {
  test('the canonical order walks each group as one run, in enum order', () {
    final runs = <EquipmentTypeGroup>[];
    for (final type in kCanonicalTypeOrder) {
      if (runs.isEmpty || runs.last != type.group) runs.add(type.group);
    }
    expect(runs, EquipmentTypeGroup.values);
  });

  test('every group has a type', () {
    for (final group in EquipmentTypeGroup.values) {
      expect(
        EquipmentType.values.where((t) => t.group == group),
        isNotEmpty,
        reason: group.name,
      );
    }
  });

  test('typesIn lists a group in canonical order', () {
    expect(typesInGroup(EquipmentTypeGroup.instruments), [
      EquipmentType.computer,
      EquipmentType.instrument,
      EquipmentType.compass,
    ]);
  });

  test('borderline types sit in one group only', () {
    expect(EquipmentType.videoLight.group, EquipmentTypeGroup.accessories);
    expect(EquipmentType.transmitter.group, EquipmentTypeGroup.lifeSupport);
    expect(EquipmentType.bag.group, EquipmentTypeGroup.transport);
    expect(EquipmentType.other.group, EquipmentTypeGroup.consumables);
  });
}
