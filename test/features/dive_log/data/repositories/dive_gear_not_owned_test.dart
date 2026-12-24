import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/gear_link.dart';

import '../../../../helpers/test_database.dart';

/// A dive keeps the gear it used, whoever that belongs to (issue #3326).
void main() {
  setUp(setUpTestDatabase);
  tearDown(tearDownTestDatabase);

  test('an item marked Not owned later stays on its dives', () async {
    final equipment = EquipmentRepository();
    final dives = DiveRepository();
    final item = await equipment.createEquipment(
      const EquipmentItem(id: '', name: 'Avanti', type: EquipmentType.fins),
    );
    await dives.createDive(
      Dive(
        id: 'd1',
        dateTime: DateTime.utc(2026, 12, 3),
        gear: [GearLink(item: item)],
      ),
    );

    await equipment.updateEquipment(
      item.copyWith(
        status: EquipmentStatus.notOwned,
        isActive: false,
        attributes: [
          EquipmentAttribute.curated(
            equipmentId: item.id,
            key: EquipmentAttrKeys.borrowedFrom,
            valueText: 'Reef Divers',
          ),
        ],
      ),
    );

    final onDive = (await dives.getDiveById('d1'))!.gear.single.item;
    expect(onDive.id, item.id);
    expect(onDive.isNotOwned, isTrue);
    expect(onDive.borrowedFrom, 'Reef Divers');
  });
}
