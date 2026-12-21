import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/cylinder_configs/domain/entities/cylinder_config_item.dart';
import 'package:submersion/features/cylinder_configs/domain/services/taken_transmitters.dart';

/// The transmitters a configuration's other cylinders hold, which one
/// cylinder's picker may not offer.
void main() {
  final t = DateTime(2026, 12, 19);
  CylinderConfigItem item(String id, TankRole role, String? tx) =>
      CylinderConfigItem(
        id: id,
        configId: 'c',
        tankRole: role,
        transmitterEquipmentId: tx,
        createdAt: t,
        updatedAt: t,
      );

  test('the other cylinders\' transmitters are taken, not its own', () {
    final items = [
      item('a', TankRole.backGas, 'tx1'),
      item('b', TankRole.pony, 'tx2'),
    ];
    expect(takenTransmitters(items, 0), {'tx2'});
    expect(takenTransmitters(items, 1), {'tx1'});
  });

  test('a hose holds no transmitter (#5753)', () {
    // Made a hose in this edit: its transmitter is free before the save.
    final items = [
      item('a', TankRole.surfaceSupply, 'tx1'),
      item('b', TankRole.pony, null),
    ];
    expect(takenTransmitters(items, 1), isEmpty);
  });
}
