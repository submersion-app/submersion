import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/services/gear_bought_from.dart';

/// Which gear a buddy or dive centre bought from the diver (issue #6254).
void main() {
  EquipmentItem item(
    String id, {
    String? buddy,
    String? centre,
    DateTime? sold,
    EquipmentStatus status = EquipmentStatus.sold,
  }) => EquipmentItem(
    id: id,
    name: id,
    type: EquipmentType.regulator,
    status: status,
    buyerBuddyId: buddy,
    buyerDiveCenterId: centre,
    attributes: [
      if (sold != null)
        EquipmentAttribute.curated(
          equipmentId: id,
          key: EquipmentAttrKeys.ownershipEndDate,
          valueNum: sold.millisecondsSinceEpoch.toDouble(),
        ),
    ],
  );

  List<String> names(List<EquipmentItem> items) => [
    for (final i in items) i.id,
  ];

  test('newest sale first, undated last by name', () {
    final items = [
      item('wing', buddy: 'b1'),
      item('old', buddy: 'b1', sold: DateTime(2020)),
      item('new', buddy: 'b1', sold: DateTime(2026)),
      item('fins', buddy: 'b1'),
      item('elsewhere', buddy: 'b2', sold: DateTime(2025)),
    ];
    expect(names(gearSoldTo(items, buddyId: 'b1')), [
      'new',
      'old',
      'fins',
      'wing',
    ]);
  });

  test('a centre has its own, and neither named gives none', () {
    final items = [item('reg', centre: 'c1'), item('fins', buddy: 'b1')];
    expect(names(gearSoldTo(items, centerId: 'c1')), ['reg']);
    expect(gearSoldTo(items), isEmpty);
  });

  test('gear that is not Sold is left out', () {
    for (final status in EquipmentStatus.values) {
      if (status == EquipmentStatus.sold) continue;
      expect(
        gearSoldTo([item('reg', buddy: 'b1', status: status)], buddyId: 'b1'),
        isEmpty,
        reason: status.name,
      );
    }
  });
}
