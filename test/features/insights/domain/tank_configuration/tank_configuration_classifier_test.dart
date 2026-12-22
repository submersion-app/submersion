import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/tank_source_index.dart';
import 'package:submersion/features/insights/domain/tank_configuration/tank_configuration.dart';
import 'package:submersion/features/insights/domain/tank_configuration/tank_configuration_classifier.dart';

/// Issue #3421: every dive sorts into one base configuration, read only from
/// its existing tanks, and counts under each extra that applies.
void main() {
  var nextId = 0;
  DiveTank tank(
    TankRole role, {
    double o2 = 21.0,
    double he = 0.0,
    double? volume,
    String? name,
    String? presetName,
    double? start,
    double? end,
    String? computerId,
    int? sourceTankIndex,
  }) => DiveTank(
    // Tank order follows creation, as a dive lists its rows.
    order: nextId,
    id: 't${nextId++}',
    role: role,
    gasMix: GasMix(o2: o2, he: he),
    volume: volume,
    name: name,
    presetName: presetName,
    startPressure: start,
    endPressure: end,
    computerId: computerId,
    sourceTankIndex: sourceTankIndex,
  );

  TankConfigurationResult classify(
    List<DiveTank> tanks, {
    DiveMode mode = DiveMode.oc,
    List<({String tankId, int timestamp})> switches = const [],
    bool hasProfile = true,
    bool sidemountRebreather = false,
  }) => classifyTankConfiguration(
    TankConfigurationDive(
      diveMode: mode,
      tanks: tanks,
      gasSwitches: switches,
      hasProfile: hasProfile,
      hasSidemountRebreather: sidemountRebreather,
    ),
  );

  // Issue #5753: a hose is the gas the dive starts on, wherever it is
  // listed, so a downloaded bailout listed first is carried, not breathed.
  test('a bailout listed before the hose adds no gas', () {
    final r = classify([
      tank(TankRole.bailout, o2: 32, computerId: 'c1', sourceTankIndex: 0),
      tank(TankRole.surfaceSupply),
    ]);
    expect(r.base, TankBaseConfiguration.surfaceSupply);
    expect(r.extras, isNot(contains(TankConfigurationExtra.multiGas)));
  });

  // Issue #5785: a rebreather dive whose rebreather item is worn in
  // sidemount has its own base, so every dive still has exactly one.
  group('sidemount rebreather (issue #5785)', () {
    test('ccr with a sidemount rebreather item', () {
      final r = classify(
        [tank(TankRole.diluent), tank(TankRole.oxygenSupply, o2: 100)],
        mode: DiveMode.ccr,
        sidemountRebreather: true,
      );
      expect(r.base, TankBaseConfiguration.sidemountRebreather);
    });

    test('scr with a sidemount rebreather item', () {
      final r = classify(
        [tank(TankRole.backGas, o2: 32)],
        mode: DiveMode.scr,
        sidemountRebreather: true,
      );
      expect(r.base, TankBaseConfiguration.sidemountRebreather);
    });

    test('oc with a diluent cylinder and the item', () {
      final r = classify([tank(TankRole.diluent)], sidemountRebreather: true);
      expect(r.base, TankBaseConfiguration.sidemountRebreather);
    });

    test('ccr without the item', () {
      final r = classify([tank(TankRole.diluent)], mode: DiveMode.ccr);
      expect(r.base, TankBaseConfiguration.rebreather);
    });

    test('oc single back gas with the item', () {
      final r = classify([tank(TankRole.backGas)], sidemountRebreather: true);
      expect(r.base, TankBaseConfiguration.singleBackmount);
    });

    test('oc sidemount pair with the item', () {
      final r = classify([
        tank(TankRole.sidemountLeft),
        tank(TankRole.sidemountRight),
      ], sidemountRebreather: true);
      expect(r.base, TankBaseConfiguration.sidemount);
    });

    test('extras are unchanged', () {
      final tanks = [
        tank(TankRole.diluent),
        tank(TankRole.oxygenSupply, o2: 100),
        tank(TankRole.stage, o2: 50),
      ];
      final without = classify(tanks, mode: DiveMode.ccr, hasProfile: false);
      final withItem = classify(
        tanks,
        mode: DiveMode.ccr,
        hasProfile: false,
        sidemountRebreather: true,
      );
      expect(without.extras, contains(TankConfigurationExtra.stages));
      expect(withItem.extras, without.extras);
    });
  });

  group('base configuration', () {
    test('no tanks', () {
      final r = classify(const []);
      expect(r.base, TankBaseConfiguration.noTanks);
      expect(r.extras, isEmpty);
    });

    test('ccr mode with untagged tanks is a rebreather', () {
      final r = classify([tank(TankRole.backGas)], mode: DiveMode.ccr);
      expect(r.base, TankBaseConfiguration.rebreather);
    });

    test('hose only is surface supply (#5753)', () {
      final r = classify([tank(TankRole.surfaceSupply)]);
      expect(r.base, TankBaseConfiguration.surfaceSupply);
      expect(r.extras, isEmpty);
    });

    test('hose plus bailout is surface supply with no extras', () {
      final r = classify([
        tank(TankRole.surfaceSupply),
        tank(TankRole.bailout, volume: 5.7),
      ]);
      expect(r.base, TankBaseConfiguration.surfaceSupply);
      expect(r.extras, isEmpty);
    });

    test('hose plus deco cylinder adds decoGas', () {
      final r = classify([
        tank(TankRole.surfaceSupply),
        tank(TankRole.deco, o2: 50, volume: 5.7),
      ]);
      expect(r.base, TankBaseConfiguration.surfaceSupply);
      expect(r.extras, contains(TankConfigurationExtra.decoGas));
    });

    test('a CCR dive with a hose row stays rebreather', () {
      final r = classify([tank(TankRole.surfaceSupply)], mode: DiveMode.ccr);
      expect(r.base, TankBaseConfiguration.rebreather);
    });

    test('oc mode with a diluent tank is a rebreather', () {
      final r = classify([tank(TankRole.diluent)]);
      expect(r.base, TankBaseConfiguration.rebreather);
    });

    test('diluent plus sidemountLeft is a rebreather (precedence)', () {
      final r = classify([
        tank(TankRole.diluent),
        tank(TankRole.sidemountLeft),
      ]);
      expect(r.base, TankBaseConfiguration.rebreather);
    });

    test('one sidemountLeft tank is sidemount', () {
      final r = classify([tank(TankRole.sidemountLeft)]);
      expect(r.base, TankBaseConfiguration.sidemount);
    });

    // Issue #5484: the pair a stand-in setting makes.
    test('a sidemount pair alone is sidemount with no extras', () {
      final r = classify([
        tank(TankRole.sidemountLeft),
        tank(TankRole.sidemountRight),
      ]);
      expect(r.base, TankBaseConfiguration.sidemount);
      expect(r.extras, isEmpty);
    });

    test('sidemount pair plus a stage is sidemount with stages', () {
      final r = classify([
        tank(TankRole.sidemountLeft),
        tank(TankRole.sidemountRight),
        tank(TankRole.stage, o2: 50),
      ]);
      expect(r.base, TankBaseConfiguration.sidemount);
      expect(r.extras, {TankConfigurationExtra.stages});
    });

    test('one twin set cylinder is twin backmount', () {
      final r = classify([tank(TankRole.twinSet)]);
      expect(r.base, TankBaseConfiguration.twinBackmount);
    });

    test('a twin set plus a deco bottle is twin backmount with deco gas', () {
      final r = classify([tank(TankRole.twinSet), tank(TankRole.deco, o2: 50)]);
      expect(r.base, TankBaseConfiguration.twinBackmount);
      expect(r.extras, contains(TankConfigurationExtra.decoGas));
    });

    test('two backGas on one gas are single backmount', () {
      final r = classify([
        tank(TankRole.backGas),
        tank(TankRole.backGas, o2: 21.3),
      ]);
      expect(r.base, TankBaseConfiguration.singleBackmount);
    });

    test('two backGas on air and EAN32 are single backmount', () {
      final r = classify([
        tank(TankRole.backGas),
        tank(TankRole.backGas, o2: 32),
      ]);
      expect(r.base, TankBaseConfiguration.singleBackmount);
    });

    test('one backGas of 24 L is single backmount', () {
      final r = classify([tank(TankRole.backGas, volume: 24)]);
      expect(r.base, TankBaseConfiguration.singleBackmount);
    });

    test('a backGas named D12 is single backmount', () {
      final r = classify([tank(TankRole.backGas, name: 'D12')]);
      expect(r.base, TankBaseConfiguration.singleBackmount);
    });

    test('a twin set in ccr mode is a rebreather', () {
      final r = classify([tank(TankRole.twinSet)], mode: DiveMode.ccr);
      expect(r.base, TankBaseConfiguration.rebreather);
    });

    test('one backGas of 18 L is single backmount', () {
      final r = classify([tank(TankRole.backGas, volume: 18)]);
      expect(r.base, TankBaseConfiguration.singleBackmount);
    });

    test('one backGas with no volume is single backmount', () {
      final r = classify([tank(TankRole.backGas)]);
      expect(r.base, TankBaseConfiguration.singleBackmount);
    });

    test('only a stage tank is other with stages', () {
      final r = classify([tank(TankRole.stage)]);
      expect(r.base, TankBaseConfiguration.other);
      expect(r.extras, {TankConfigurationExtra.stages});
    });

    test('only a pony is other with no extras', () {
      final r = classify([tank(TankRole.pony)]);
      expect(r.base, TankBaseConfiguration.other);
      expect(r.extras, isEmpty);
    });
  });

  group('extras', () {
    test('a deco tank adds deco gas', () {
      final r = classify([tank(TankRole.backGas), tank(TankRole.deco, o2: 50)]);
      expect(r.extras, contains(TankConfigurationExtra.decoGas));
    });

    test('a deco gas switched to is multi-gas', () {
      final back = tank(TankRole.backGas, start: 200, end: 60);
      final deco = tank(TankRole.deco, o2: 50);
      final r = classify(
        [back, deco],
        switches: [(tankId: deco.id, timestamp: 1800)],
      );
      expect(r.extras, contains(TankConfigurationExtra.multiGas));
    });

    test('an untouched air and EAN32 download is not multi-gas', () {
      final r = classify([
        tank(TankRole.backGas),
        tank(TankRole.backGas, o2: 32),
      ]);
      expect(r.extras, isNot(contains(TankConfigurationExtra.multiGas)));
    });

    test('an untouched air and EAN32 the computer recorded is not '
        'multi-gas', () {
      final r = classify([
        tank(TankRole.backGas, computerId: 'perdix', start: 200, end: 90),
        tank(TankRole.backGas, o2: 32, computerId: 'perdix'),
      ]);
      expect(r.extras, isNot(contains(TankConfigurationExtra.multiGas)));
    });

    // Issue #5730: the computer recorded the back gas, and the diver added
    // the stage by hand with no pressures. Nothing recorded its use, but a
    // cylinder the diver logged was carried to be breathed.
    test('a stage added by hand to a downloaded dive is multi-gas', () {
      final r = classify([
        tank(
          TankRole.backGas,
          o2: 25,
          computerId: 'perdix',
          start: 223,
          end: 86,
        ),
        tank(TankRole.stage, o2: 46),
      ]);
      expect(r.extras, contains(TankConfigurationExtra.multiGas));
    });

    test('a cylinder added by hand beside one with only a source index '
        'is multi-gas', () {
      final r = classify([
        tank(TankRole.backGas, sourceTankIndex: 0, start: 200, end: 90),
        tank(TankRole.stage, o2: 50, start: 200),
      ]);
      expect(r.extras, contains(TankConfigurationExtra.multiGas));
    });

    test('a hand-added cylinder whose pressure did not change is not '
        'multi-gas', () {
      final r = classify([
        tank(TankRole.backGas, computerId: 'perdix', start: 200, end: 90),
        tank(TankRole.stage, o2: 50, start: 200, end: 200),
      ]);
      expect(r.extras, isNot(contains(TankConfigurationExtra.multiGas)));
    });

    test('a hand-added cylinder on the back gas mix is not multi-gas', () {
      final r = classify([
        tank(TankRole.backGas, computerId: 'perdix', start: 200, end: 90),
        tank(TankRole.stage),
      ]);
      expect(r.extras, isNot(contains(TankConfigurationExtra.multiGas)));
    });

    test('a pony added by hand to a downloaded dive is not multi-gas', () {
      final r = classify([
        tank(
          TankRole.backGas,
          o2: 32,
          computerId: 'perdix',
          start: 200,
          end: 90,
        ),
        tank(TankRole.pony),
      ]);
      expect(r.extras, isNot(contains(TankConfigurationExtra.multiGas)));
    });

    test('bailouts added by hand to a downloaded ccr dive are not '
        'multi-gas', () {
      final r = classify([
        tank(TankRole.diluent, computerId: 'ccr', start: 200, end: 150),
        tank(TankRole.oxygenSupply, o2: 100, computerId: 'ccr'),
        tank(TankRole.bailout, o2: 21, he: 35),
        tank(TankRole.bailout, o2: 50),
      ], mode: DiveMode.ccr);
      expect(r.extras, isNot(contains(TankConfigurationExtra.multiGas)));
    });

    test('a computer row a series exchange left without an index is not '
        'added by hand', () {
      final r = classify([
        tank(TankRole.backGas, sourceTankIndex: 0, start: 200, end: 90),
        tank(TankRole.deco, o2: 50, sourceTankIndex: kNoSourceTankIndex),
      ]);
      expect(r.extras, isNot(contains(TankConfigurationExtra.multiGas)));
    });

    test('an unstamped row listed before the stamped ones is a legacy '
        'computer row, not one added by hand', () {
      final r = classify([
        tank(TankRole.backGas, start: 200, end: 90),
        tank(TankRole.deco, o2: 50),
        tank(TankRole.stage, sourceTankIndex: 2),
      ]);
      expect(r.extras, isNot(contains(TankConfigurationExtra.multiGas)));
    });

    test('a hand-logged dive with two gases is multi-gas', () {
      final r = classify([
        tank(TankRole.backGas),
        tank(TankRole.backGas, o2: 32),
      ], hasProfile: false);
      expect(r.extras, contains(TankConfigurationExtra.multiGas));
    });

    test('a sidemount pair on one gas is not multi-gas', () {
      final r = classify([
        tank(TankRole.sidemountLeft, o2: 32, start: 200, end: 100),
        tank(TankRole.sidemountRight, o2: 32, start: 200, end: 110),
      ]);
      expect(r.extras, isNot(contains(TankConfigurationExtra.multiGas)));
    });

    test('a ccr diluent and oxygen supply are not multi-gas', () {
      final r = classify([
        tank(TankRole.diluent, start: 200, end: 150),
        tank(TankRole.oxygenSupply, o2: 100, start: 200, end: 120),
      ], mode: DiveMode.ccr);
      expect(r.extras, isNot(contains(TankConfigurationExtra.multiGas)));
    });

    test('EAN32 and 32.4 both breathed are one gas', () {
      final r = classify([
        tank(TankRole.backGas, o2: 32, start: 200, end: 100),
        tank(TankRole.stage, o2: 32.4, start: 200, end: 120),
      ]);
      expect(r.extras, isNot(contains(TankConfigurationExtra.multiGas)));
    });

    test('EAN32 and EAN33 both breathed are multi-gas', () {
      final r = classify([
        tank(TankRole.backGas, o2: 32, start: 200, end: 100),
        tank(TankRole.stage, o2: 33, start: 200, end: 120),
      ]);
      expect(r.extras, contains(TankConfigurationExtra.multiGas));
    });
  });

  test('fromGroups adds each group under its base and every extra', () {
    final stats = TankConfigurationStats.fromGroups([
      (
        result: (
          base: TankBaseConfiguration.sidemount,
          extras: {TankConfigurationExtra.stages},
        ),
        dives: 3,
      ),
      (
        result: (
          base: TankBaseConfiguration.sidemount,
          extras: {
            TankConfigurationExtra.stages,
            TankConfigurationExtra.decoGas,
          },
        ),
        dives: 2,
      ),
      (
        result: (
          base: TankBaseConfiguration.noTanks,
          extras: const <TankConfigurationExtra>{},
        ),
        dives: 1,
      ),
    ]);
    expect(stats.totalDives, 6);
    expect(stats.baseCounts, {
      TankBaseConfiguration.sidemount: 5,
      TankBaseConfiguration.noTanks: 1,
    });
    expect(stats.extraCounts, {
      TankConfigurationExtra.stages: 5,
      TankConfigurationExtra.decoGas: 2,
    });
  });

  // A suit inflation bottle is not breathing gas (issue #4243).
  group('a suit inflation bottle', () {
    test('adds no gas to a hand-logged single', () {
      final result = classify([
        tank(TankRole.suitInflation, o2: 21),
        tank(TankRole.backGas, o2: 32),
      ], hasProfile: false);

      expect(result.base, TankBaseConfiguration.singleBackmount);
      expect(result.extras, isEmpty);
    });

    test('adds no gas when it dropped', () {
      final result = classify([
        tank(TankRole.backGas, o2: 32, start: 200, end: 60),
        tank(TankRole.suitInflation, o2: 21, start: 200, end: 150),
      ]);

      expect(result.extras, isNot(contains(TankConfigurationExtra.multiGas)));
    });

    test('a switch to it counts against the cylinder on its mix', () {
      // Every other reading moves the switch to the air stage, so the stage
      // was breathed and the dive used two gases.
      final left = tank(TankRole.sidemountLeft, o2: 32);
      final stage = tank(TankRole.stage, o2: 21);
      final suit = tank(TankRole.suitInflation, o2: 21);
      final result = classify(
        [left, stage, suit],
        switches: [(tankId: suit.id, timestamp: 1800)],
      );

      expect(result.extras, contains(TankConfigurationExtra.multiGas));
    });

    test('alone is no tanks', () {
      expect(
        classify([tank(TankRole.suitInflation)]).base,
        TankBaseConfiguration.noTanks,
      );
    });
  });
}
