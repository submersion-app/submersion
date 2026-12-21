import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/cylinder_configs/domain/services/main_supply.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_tank.dart';
import 'package:submersion/features/insights/domain/role_consumption.dart';
import 'package:submersion/features/planner/domain/services/tank_mod.dart';

/// The Surface Supply role (issue #5753): gas fed down a hose from the
/// surface. Breathed like back gas, never a cylinder, never measured by
/// pressure, never planned on.
void main() {
  test('surface supply is breathed bottom gas, not a cylinder', () {
    const r = TankRole.surfaceSupply;
    expect(r.isBreathingGas, isTrue);
    expect(r.isBottomGas, isTrue);
    expect(r.pressureMeasuresGasUse, isFalse);
    expect(r.isUnmeasuredBreathingGas, isTrue);
    expect(r.isCylinder, isFalse);
    expect(r.isPlannable, isFalse);
    expect(TankRole.fromName('surfaceSupply'), r);
    expect(mainSupplyRoles, contains(r));
  });

  test('every other role is a cylinder', () {
    for (final r in TankRole.values.where((r) => r != TankRole.surfaceSupply)) {
      expect(r.isCylinder, isTrue, reason: r.name);
      expect(r.isPlannable, r.isBreathingGas, reason: r.name);
    }
  });

  test('no consumption group, held to the bottom ppO2 limit', () {
    expect(consumptionRoleGroupOf(TankRole.surfaceSupply), isNull);
    expect(
      usesDecoLimit(TankRole.surfaceSupply, const GasMix(o2: 32)),
      isFalse,
    );
  });
}
