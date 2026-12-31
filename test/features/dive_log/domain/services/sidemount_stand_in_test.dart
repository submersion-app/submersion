import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/sidemount_stand_in.dart';

/// Sidemount on a computer with no sidemount mode (issue #5484): the rule
/// that turns a stand-in second gas back into a sidemount pair.
void main() {
  StandInCylinder cyl(
    int slot,
    double o2, {
    double he = 0,
    bool readings = true,
    bool breathing = true,
  }) =>
      (slot: slot, o2: o2, he: he, breathing: breathing, hasReadings: readings);
  const t1RealT1Left = (realSlot: 0, leftSlot: 0);

  List<StandInChange>? changes(
    List<StandInCylinder> cylinders, {
    StandInSetting setting = t1RealT1Left,
    DiveMode mode = DiveMode.oc,
  }) => sidemountStandInChanges(cylinders, setting, mode: mode);

  group('sidemountStandInChanges', () {
    test('Air with EAN22: T2 takes air, T1 is left, T2 is right', () {
      expect(changes([cyl(0, 21), cyl(1, 22)]), [
        (slot: 0, o2: 21.0, he: 0.0, role: TankRole.sidemountLeft),
        (slot: 1, o2: 21.0, he: 0.0, role: TankRole.sidemountRight),
      ]);
    });

    test('real gas on T2 and T1 on the right', () {
      final c = changes(
        [cyl(0, 20), cyl(1, 21)],
        setting: (realSlot: 1, leftSlot: 1),
      )!;
      expect(c.map((x) => (x.slot, x.o2, x.role)), [
        (0, 21.0, TankRole.sidemountRight),
        (1, 21.0, TankRole.sidemountLeft),
      ]);
    });

    test('the real helium goes with the real oxygen', () {
      final c = changes([cyl(0, 21, he: 35), cyl(1, 20, he: 33)])!;
      expect(c.last.he, 35.0);
      expect(c.last.o2, 21.0);
    });

    test('identical mixes qualify', () {
      expect(changes([cyl(0, 21), cyl(1, 21)]), isNotNull);
    });

    test('3 points apart qualifies, 3.5 does not', () {
      expect(changes([cyl(0, 32), cyl(1, 35)]), isNotNull);
      expect(changes([cyl(0, 32), cyl(1, 35.5)]), isNull);
    });

    test('Air with EAN50 never qualifies', () {
      expect(changes([cyl(0, 21), cyl(1, 50)]), isNull);
    });

    test('helium 4 points apart does not qualify', () {
      expect(changes([cyl(0, 21, he: 35), cyl(1, 21, he: 31)]), isNull);
    });

    test('T2 with no transmitter readings does not qualify', () {
      expect(changes([cyl(0, 21), cyl(1, 22, readings: false)]), isNull);
    });

    test('one cylinder, or three breathing ones, does not qualify', () {
      expect(changes([cyl(0, 21)]), isNull);
      expect(changes([cyl(0, 21), cyl(1, 22), cyl(2, 50)]), isNull);
    });

    // Review I1: a gas the computer lists but no transmitter read is not a
    // cylinder it reported, so it neither blocks the pair nor joins it.
    test('a configured gas with no readings does not block the pair', () {
      final c = changes([cyl(0, 21), cyl(1, 22), cyl(2, 50, readings: false)]);
      expect(c?.map((x) => x.slot), [0, 1]);
    });

    test('a third cylinder that is not breathed is left out', () {
      expect(
        changes([cyl(0, 21), cyl(1, 22), cyl(2, 0, breathing: false)]),
        isNotNull,
      );
    });

    test('slots other than 0 and 1 do not qualify', () {
      expect(changes([cyl(0, 21), cyl(2, 22)]), isNull);
    });

    test('CCR, SCR and gauge dives never qualify', () {
      for (final mode in [DiveMode.ccr, DiveMode.scr, DiveMode.gauge]) {
        expect(changes([cyl(0, 21), cyl(1, 22)], mode: mode), isNull);
      }
    });
  });

  group('sidemountPairOf', () {
    DiveTank tank(
      String id,
      double o2, {
      TankRole role = TankRole.backGas,
      int order = 0,
    }) => DiveTank(
      id: id,
      gasMix: GasMix(o2: o2),
      role: role,
      order: order,
    );

    test('finds the close pair beside a real deco gas', () {
      final pair = sidemountPairOf([
        tank('a', 21),
        tank('b', 22, order: 1),
        tank('c', 50, order: 2),
      ], DiveMode.oc);
      expect(pair?.first.id, 'a');
      expect(pair?.second.id, 'b');
    });

    test('two close pairs give no pair', () {
      expect(
        sidemountPairOf([
          tank('a', 21),
          tank('b', 22, order: 1),
          tank('c', 32, order: 2),
          tank('d', 30, order: 3),
        ], DiveMode.oc),
        isNull,
      );
    });

    test('a pair already Left and Right on one mix gives no pair', () {
      expect(
        sidemountPairOf([
          tank('a', 21, role: TankRole.sidemountLeft),
          tank('b', 21, role: TankRole.sidemountRight, order: 1),
        ], DiveMode.oc),
        isNull,
      );
    });

    test('a rebreather dive gives no pair', () {
      expect(
        sidemountPairOf([tank('a', 21), tank('b', 22)], DiveMode.ccr),
        isNull,
      );
    });

    test('a suit inflation bottle is not part of a pair', () {
      expect(
        sidemountPairOf([
          tank('a', 21),
          tank('b', 21, role: TankRole.suitInflation, order: 1),
        ], DiveMode.oc),
        isNull,
      );
    });
  });

  group('withSidemountPair', () {
    const a = DiveTank(
      id: 'a',
      volume: 11.1,
      startPressure: 200,
      gasMix: GasMix(o2: 21),
      roleSource: TankRoleSource.transmitterName,
    );
    const b = DiveTank(
      id: 'b',
      volume: 11.1,
      startPressure: 200,
      gasMix: GasMix(o2: 22),
      order: 1,
    );
    const c = DiveTank(
      id: 'c',
      gasMix: GasMix(o2: 50),
      role: TankRole.deco,
      order: 2,
    );

    test('the stand-in takes the real mix and the pair takes its sides', () {
      final out = withSidemountPair(
        [a, b, c],
        pair: (first: a, second: b),
        realTankId: 'a',
        leftTankId: 'b',
      );
      expect(out[0].gasMix, const GasMix(o2: 21));
      expect(out[1].gasMix, const GasMix(o2: 21));
      expect(out[0].role, TankRole.sidemountRight);
      expect(out[1].role, TankRole.sidemountLeft);
      expect(out[0].roleSource, isNull);
      expect(out[1].roleSource, isNull);
      expect(out[0].volume, 11.1);
      expect(out[0].startPressure, 200);
      expect(out[2], c);
    });

    test('the real cylinder can also be the left one', () {
      final out = withSidemountPair(
        [a, b],
        pair: (first: a, second: b),
        realTankId: 'b',
        leftTankId: 'b',
      );
      expect(out[0].gasMix, const GasMix(o2: 22));
      expect(out[0].role, TankRole.sidemountRight);
      expect(out[1].role, TankRole.sidemountLeft);
    });
  });
}
