import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/gear_link.dart';
import 'package:submersion/features/equipment/domain/services/rebreather_mount.dart';

/// Issue #5785: one rule says a rebreather is worn in sidemount, for the gear
/// figure and the tank configuration count alike.
void main() {
  group('isSidemountRebreather', () {
    test('a rebreather with sidemount mount is a sidemount rebreather', () {
      expect(
        isSidemountRebreather(EquipmentType.rebreather, {
          'mount_configuration': 'sidemount',
        }),
        isTrue,
      );
    });

    test('back, chest and unset are not', () {
      for (final value in ['back', 'chest', null]) {
        expect(
          isSidemountRebreather(EquipmentType.rebreather, {
            'mount_configuration': value,
          }),
          isFalse,
          reason: '$value',
        );
      }
      expect(
        isSidemountRebreather(EquipmentType.rebreather, const {}),
        isFalse,
      );
    });

    test('another type with the same value is not', () {
      expect(
        isSidemountRebreather(EquipmentType.bcd, {
          'mount_configuration': 'sidemount',
        }),
        isFalse,
      );
    });
  });

  group('rebreatherMountsOf', () {
    EquipmentItem item(
      String id,
      EquipmentType type, {
      String? mount,
      bool custom = false,
      String? parent,
    }) => EquipmentItem(
      id: id,
      name: id,
      type: type,
      parentEquipmentId: parent,
      attributes: [
        if (mount != null)
          EquipmentAttribute(
            id: 'a-$id',
            equipmentId: id,
            key: 'mount_configuration',
            valueText: mount,
            isCustom: custom,
          ),
      ],
    );

    // The dive figure draws the roots of GearTree.build(gear): an assembly
    // part nests only under an assembly that is on the dive, an orphaned
    // part is promoted, and "installed in" is not read (final review).
    test('lists distinct mounts of the rebreathers the dive figure draws', () {
      final gear = [
        GearLink(item: item('r1', EquipmentType.rebreather, mount: 'back')),
        GearLink(
          item: item('r2', EquipmentType.rebreather, mount: 'sidemount'),
        ),
        GearLink(item: item('r3', EquipmentType.rebreather, mount: 'back')),
        GearLink(item: item('rig', EquipmentType.other)),
        GearLink(
          item: item('r4', EquipmentType.rebreather, mount: 'chest'),
          viaEquipmentId: 'rig',
        ),
        GearLink(
          item: item('r5', EquipmentType.rebreather, mount: 'chest'),
          viaEquipmentId: 'not-on-this-dive',
        ),
        GearLink(
          item: item(
            'r6',
            EquipmentType.rebreather,
            mount: 'chest',
            custom: true,
          ),
        ),
        GearLink(item: item('r7', EquipmentType.rebreather)),
        GearLink(item: item('b1', EquipmentType.bcd, mount: 'chest')),
      ];

      expect(rebreatherMountsOf(gear), ['back', 'sidemount', 'chest']);
    });

    test('an installed rebreather linked to the dive is drawn and counts', () {
      final gear = [
        GearLink(item: item('host', EquipmentType.harness)),
        GearLink(
          item: item(
            'r1',
            EquipmentType.rebreather,
            mount: 'sidemount',
            parent: 'host',
          ),
        ),
      ];
      expect(rebreatherMountsOf(gear), ['sidemount']);
    });

    test('a part of an assembly on the dive is drawn only as the assembly', () {
      final gear = [
        GearLink(item: item('rig', EquipmentType.other)),
        GearLink(
          item: item('r1', EquipmentType.rebreather, mount: 'sidemount'),
          viaEquipmentId: 'rig',
        ),
      ];
      expect(rebreatherMountsOf(gear), isEmpty);
    });

    test('no rebreather gives no mounts', () {
      expect(rebreatherMountsOf(const []), isEmpty);
    });
  });
}
