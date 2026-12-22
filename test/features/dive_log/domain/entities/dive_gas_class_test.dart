import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_gas_class.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_tank.dart';

/// A dive's gas class comes from its bottom gas (issue #5510).
void main() {
  var n = 0;
  DiveTank tank(TankRole role, double o2, [double he = 0]) => DiveTank(
    id: 't${n++}',
    role: role,
    gasMix: GasMix(o2: o2, he: he),
  );

  DiveGasClass? oc(List<DiveTank> tanks) =>
      DiveGasClass.of(tanks, diveMode: DiveMode.oc);
  DiveGasClass? ccr(List<DiveTank> tanks) =>
      DiveGasClass.of(tanks, diveMode: DiveMode.ccr);

  group('open circuit', () {
    test('air back gas with an EAN50 deco bottle is air', () {
      expect(
        oc([tank(TankRole.backGas, 21), tank(TankRole.deco, 50)]),
        DiveGasClass.air,
      );
    });

    test('21/35 with EAN50 and oxygen deco is trimix', () {
      expect(
        oc([
          tank(TankRole.backGas, 21, 35),
          tank(TankRole.deco, 50),
          tank(TankRole.deco, 100),
        ]),
        DiveGasClass.trimix,
      );
    });

    test('EAN32 back gas is nitrox', () {
      expect(oc([tank(TankRole.backGas, 32)]), DiveGasClass.nitrox);
    });

    test('22 percent is air and 22.1 is nitrox, as cylinders are named', () {
      expect(oc([tank(TankRole.backGas, 22)]), DiveGasClass.air);
      expect(oc([tank(TankRole.backGas, 22.1)]), DiveGasClass.nitrox);
    });

    test('a sidemount pair of air and EAN32 is nitrox', () {
      expect(
        oc([
          tank(TankRole.sidemountLeft, 21),
          tank(TankRole.sidemountRight, 32),
        ]),
        DiveGasClass.nitrox,
      );
    });

    test('a dive with only a stage falls back to the stage', () {
      expect(oc([tank(TankRole.stage, 32)]), DiveGasClass.nitrox);
    });

    test('an oxygen supply alone names no dive', () {
      expect(oc([tank(TankRole.oxygenSupply, 100)]), isNull);
    });

    test('a suit inflation bottle alone, or no cylinder, has no class', () {
      expect(oc([tank(TankRole.suitInflation, 0)]), isNull);
      expect(oc(const []), isNull);
    });
  });

  group('CCR', () {
    test('untagged air diluent and untagged oxygen is air', () {
      expect(
        ccr([tank(TankRole.backGas, 21), tank(TankRole.backGas, 100)]),
        DiveGasClass.air,
      );
    });

    test('trimix diluent with oxygen and an EAN50 bailout is trimix', () {
      expect(
        ccr([
          tank(TankRole.diluent, 10, 50),
          tank(TankRole.oxygenSupply, 100),
          tank(TankRole.bailout, 50),
        ]),
        DiveGasClass.trimix,
      );
    });

    test('no diluent falls back to the twin set, never the oxygen', () {
      expect(
        ccr([tank(TankRole.twinSet, 32), tank(TankRole.backGas, 100)]),
        DiveGasClass.nitrox,
      );
    });
  });

  test('bottom-gas roles', () {
    const bottom = {
      TankRole.backGas,
      TankRole.twinSet,
      TankRole.sidemountLeft,
      TankRole.sidemountRight,
      TankRole.hydrotank,
      TankRole.diluent,
      // A dive breathed from a hose is named after its gas (#5753).
      TankRole.surfaceSupply,
    };
    for (final role in TankRole.values) {
      expect(role.isBottomGas, bottom.contains(role), reason: role.name);
    }
  });
}
