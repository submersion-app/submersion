import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_set.dart';
import 'package:submersion/features/pre_dive/presentation/widgets/start_session_sheet.dart';

void main() {
  final set = EquipmentSet(
    id: 's1',
    name: 'Rig',
    equipmentIds: const ['reg', 'wish'],
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );

  for (final status in [EquipmentStatus.wanted, EquipmentStatus.notOwned]) {
    test('a session leaves out a ${status.name} set member (#2025, #3326)', () {
      final all = [
        const EquipmentItem(
          id: 'reg',
          name: 'Reg',
          type: EquipmentType.regulator,
        ),
        EquipmentItem(
          id: 'wish',
          name: 'Dream wing',
          type: EquipmentType.bcd,
          status: status,
          isActive: false,
        ),
        const EquipmentItem(
          id: 'other',
          name: 'Fins',
          type: EquipmentType.fins,
        ),
      ];

      expect(sessionSetGear(all, set).map((g) => g.id), ['reg']);
    });
  }

  test('given the gear the set applies, it checks included sets\' gear '
      'too (#4525)', () {
    const all = [
      EquipmentItem(id: 'reg', name: 'Reg', type: EquipmentType.regulator),
      EquipmentItem(id: 'other', name: 'Fins', type: EquipmentType.fins),
      EquipmentItem(
        id: 'wish',
        name: 'Dream wing',
        type: EquipmentType.bcd,
        status: EquipmentStatus.wanted,
        isActive: false,
      ),
    ];

    expect(
      sessionSetGear(
        all,
        set,
        gearIds: const ['other', 'reg', 'wish'],
      ).map((g) => g.id),
      ['reg', 'other'],
    );
  });
}
