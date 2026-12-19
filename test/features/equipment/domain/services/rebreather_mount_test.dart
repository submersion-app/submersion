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

    test('lists distinct mounts of top-level rebreathers in gear order', () {
      final gear = [
        GearLink(item: item('r1', EquipmentType.rebreather, mount: 'back')),
        GearLink(
          item: item('r2', EquipmentType.rebreather, mount: 'sidemount'),
        ),
        GearLink(item: item('r3', EquipmentType.rebreather, mount: 'back')),
        GearLink(
          item: item('r4', EquipmentType.rebreather, mount: 'chest'),
          viaEquipmentId: 'assembly',
        ),
        GearLink(
          item: item(
            'r5',
            EquipmentType.rebreather,
            mount: 'chest',
            parent: 'host',
          ),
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

      expect(rebreatherMountsOf(gear), ['back', 'sidemount']);
    });

    test('no rebreather gives no mounts', () {
      expect(rebreatherMountsOf(const []), isEmpty);
    });
  });
}
