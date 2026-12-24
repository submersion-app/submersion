import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/data/repositories/dive_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/models/dive_filter_state.dart';
import 'package:submersion/features/dive_log/domain/services/exposure_protection_from_gear.dart';
import 'package:submersion/features/equipment/data/repositories/equipment_repository_impl.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/gear_link.dart';
import 'package:submersion/features/equipment/domain/models/equipment_attr_condition.dart';
import 'package:submersion/features/insights/data/repositories/insights_repository.dart';
import 'package:submersion/features/insights/domain/suit_type.dart';

import '../../../../helpers/test_database.dart';

/// Whoever owns the suit, the diver wore it (issue #3326): a rental counts
/// wherever the question is what happened on a dive.
void main() {
  setUp(() async {
    await setUpTestDatabase();
    final suit = await EquipmentRepository().createEquipment(
      EquipmentItem(
        id: 'suit',
        name: 'Rented suit',
        type: EquipmentType.wetsuit,
        status: EquipmentStatus.notOwned,
        isActive: false,
        attributes: [
          EquipmentAttribute.curated(
            equipmentId: 'suit',
            key: 'thickness_mm',
            valueText: '3',
            valueNum: 3,
          ),
          EquipmentAttribute.curated(
            equipmentId: 'suit',
            key: 'suit_style',
            valueText: 'shorty',
          ),
        ],
      ),
    );
    await DiveRepository().createDive(
      Dive(
        id: 'rented',
        dateTime: DateTime(2026, 12, 3),
        gear: [GearLink(item: suit)],
      ),
    );
    await DiveRepository().createDive(
      Dive(id: 'bare', dateTime: DateTime(2026, 12, 4)),
    );
  });
  tearDown(tearDownTestDatabase);

  test('a rented suit counts in the suit statistics', () async {
    expect(await InsightsRepository().getDivesBySuitType(), [
      (type: const SuitType.wetsuit(mm: 3, style: 'shorty'), count: 1),
    ]);
  });

  test('it is the exposure protection of its dive', () async {
    final dive = (await DiveRepository().getDiveById('rented'))!;
    expect(dive.exposureSuit?.id, 'suit');
  });

  test('its dive is found by the item and by the kind of gear', () async {
    final dives = DiveRepository();
    expect(await dives.getDiveIdsMatching(DiveFilterState.itemUse('suit')), {
      'rented',
    });
    expect(
      await dives.getDiveIdsMatching(
        const DiveFilterState(
          equipmentAttrConditions: [
            EquipmentAttrCondition(
              key: 'thickness_mm',
              types: {EquipmentType.wetsuit},
            ),
          ],
        ),
      ),
      {'rented'},
    );
  });
}
