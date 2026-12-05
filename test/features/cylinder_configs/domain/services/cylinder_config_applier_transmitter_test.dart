import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/cylinder_configs/domain/entities/cylinder_config_item.dart';
import 'package:submersion/features/cylinder_configs/domain/services/cylinder_config_applier.dart';

/// A configuration cylinder that names a transmitter claims the tank that
/// transmitter reported, before any role or size matching (issue #5323).
void main() {
  final now = DateTime.utc(2026, 12, 4);
  const applier = CylinderConfigApplier();

  CylinderConfigItem cyl(
    String id,
    TankRole role, {
    String? transmitter,
    String? label,
    int order = 0,
  }) => CylinderConfigItem(
    id: id,
    configId: 'sidemount',
    sortOrder: order,
    label: label,
    tankRole: role,
    transmitterEquipmentId: transmitter,
    createdAt: now,
    updatedAt: now,
  );

  ExistingTank tank(
    String id, {
    String? serial,
    TankRole role = TankRole.backGas,
    TankRoleSource? roleSource,
    int order = 0,
  }) => ExistingTank(
    id: id,
    tankRole: role,
    roleSource: roleSource,
    transmitterSerial: serial,
    tankOrder: order,
  );

  final sidemount = [
    cyl('left', TankRole.sidemountLeft, transmitter: 'gps', label: 'Left'),
    cyl(
      'right',
      TankRole.sidemountRight,
      transmitter: 'swift',
      label: 'Right',
      order: 1,
    ),
  ];
  const serials = {
    'gps': {'111111'},
    'swift': {'222222'},
  };

  test('each cylinder claims its transmitter\'s tank, whatever the order, '
      'and its role is offered', () {
    final plan = applier.plan(
      existing: [
        tank('a', serial: '222222'),
        tank('b', serial: '111111', order: 1),
      ],
      items: sidemount,
      transmitterSerials: serials,
    );

    expect(plan.insertedCount, 0);
    expect(plan.keptCount, 2);
    final roles = {for (final o in plan.overwrites) o.tankId: o.role?.to};
    expect(roles, {'a': TankRole.sidemountRight, 'b': TankRole.sidemountLeft});
    final names = {
      for (final op in plan.ops.whereType<FillTank>()) op.tankId: op.tankName,
    };
    expect(names, {'a': 'Right', 'b': 'Left'});
  });

  test('serials compare trimmed, as the importer stores them', () {
    final plan = applier.plan(
      existing: [tank('a', serial: ' 111111 ')],
      items: [sidemount.first],
      transmitterSerials: serials,
    );

    expect(plan.keptCount, 1);
    expect(plan.insertedCount, 0);
  });

  test('without the serials the cylinders fall back to role matching', () {
    final plan = applier.plan(
      existing: [
        tank('a', serial: '222222'),
        tank('b', serial: '111111'),
      ],
      items: sidemount,
    );

    // Neither tank has a sidemount role, so both cylinders are new.
    expect(plan.insertedCount, 2);
  });

  test('a transmitter confirms a role the computer read off its name', () {
    final plan = applier.plan(
      existing: [
        tank(
          'a',
          serial: '111111',
          role: TankRole.diluent,
          roleSource: TankRoleSource.transmitterName,
        ),
      ],
      items: [cyl('dil', TankRole.diluent, transmitter: 'gps')],
      transmitterSerials: serials,
    );

    final fill = plan.ops.whereType<FillTank>().single;
    expect(fill.clearRoleSource, isTrue);
  });
}
