import 'package:flutter_test/flutter_test.dart';
import 'package:libdivecomputer_plugin/libdivecomputer_plugin.dart' as pigeon;
import 'package:submersion/features/dive_computer/data/services/parsed_tank_resolver.dart';

/// Issue #1801: many parsers report a CCR dive but tag no gas as the diluent
/// (Atomics Cobalt, Deep Six Excursion, Dive Rite NiTek Q, DiveSystem iDive,
/// Halcyon Symbios, Oceanic DSX, Suunto D9 family). The #1752 bailout ranking
/// then took the diluent for the leanest bailout gas. The resolver now infers
/// the diluent from the gas the dive started on, and with nothing to go on
/// keeps the open-circuit threshold instead of the ranking.
void main() {
  const unknownGasMixIndex = 4294967295; // DC_GASMIX_UNKNOWN

  pigeon.ParsedDive makeParsedDive({
    List<pigeon.ProfileSample> samples = const [],
    List<pigeon.TankInfo> tanks = const [],
    List<pigeon.GasMix> gasMixes = const [],
    String? diveMode = 'ccr',
  }) {
    return pigeon.ParsedDive(
      fingerprint: 'test',
      dateTimeYear: 2026,
      dateTimeMonth: 12,
      dateTimeDay: 5,
      dateTimeHour: 9,
      dateTimeMinute: 0,
      dateTimeSecond: 0,
      maxDepthMeters: 60.0,
      avgDepthMeters: 35.0,
      durationSeconds: 3600,
      samples: samples,
      tanks: tanks,
      gasMixes: gasMixes,
      diveMode: diveMode,
      events: const [],
    );
  }

  pigeon.ProfileSample sample(int t, int? gasMixIndex, {int tankIndex = 0}) =>
      pigeon.ProfileSample(
        timeSeconds: t,
        depthMeters: 30.0,
        tankIndex: tankIndex,
        gasMixIndex: gasMixIndex,
      );

  // A trimix diluent, a bottom bailout and a deco gas, none tagged.
  List<pigeon.GasMix> threeGases({int? firstUsage}) => [
    pigeon.GasMix(
      index: 0,
      o2Percent: 10.0,
      hePercent: 50.0,
      usage: firstUsage,
    ),
    pigeon.GasMix(index: 1, o2Percent: 18.0, hePercent: 45.0),
    pigeon.GasMix(index: 2, o2Percent: 50.0, hePercent: 0.0),
  ];

  String roleOf(List<dynamic> tanks, double o2) =>
      tanks.firstWhere((t) => t.o2Percent == o2).role as String;

  test('untagged CCR: the first breathed gas is the diluent, the rest are '
      'ranked', () {
    final tanks = resolveParsedTanks(
      makeParsedDive(
        gasMixes: threeGases(),
        samples: [sample(0, 0), sample(600, 0), sample(1200, 1)],
      ),
    );
    expect(roleOf(tanks, 10.0), 'diluent');
    expect(roleOf(tanks, 18.0), 'bailout');
    expect(roleOf(tanks, 50.0), 'deco');
    expect(resolveDiluentGas(tanks), (o2: 10.0, he: 50.0));
  });

  test('untagged CCR: the diluent is the first gas breathed, not the first '
      'listed', () {
    final tanks = resolveParsedTanks(
      makeParsedDive(
        gasMixes: threeGases(),
        samples: [sample(0, 1), sample(1200, 2)],
      ),
    );
    expect(roleOf(tanks, 18.0), 'diluent');
    expect(roleOf(tanks, 10.0), 'bailout');
    expect(roleOf(tanks, 50.0), 'deco');
  });

  test('untagged CCR: an out-of-range sample gas index is skipped', () {
    final tanks = resolveParsedTanks(
      makeParsedDive(
        gasMixes: threeGases(),
        samples: [
          sample(0, 0),
          sample(5, unknownGasMixIndex),
          sample(10, 0),
          sample(1200, 1),
        ],
      ),
    );
    expect(roleOf(tanks, 10.0), 'diluent');
    expect(roleOf(tanks, 18.0), 'bailout');
  });

  test('a gas first logged after the dive started is a switch, not the '
      'diluent', () {
    // A parser that logs a gas only at the switch to bailout: the first gas
    // it names is the bailout, and the diluent was breathed before it.
    final tanks = resolveParsedTanks(
      makeParsedDive(
        gasMixes: threeGases(),
        samples: [sample(0, null), sample(1800, null), sample(2400, 2)],
      ),
    );
    expect(tanks.where((t) => t.role == 'diluent'), isEmpty);
    expect(roleOf(tanks, 50.0), 'deco');
    expect(roleOf(tanks, 10.0), 'backGas');
  });

  test('untagged CCR with one gas and no sample gas: that gas is the '
      'diluent', () {
    final tanks = resolveParsedTanks(
      makeParsedDive(
        gasMixes: [pigeon.GasMix(index: 0, o2Percent: 21.0, hePercent: 0.0)],
      ),
    );
    expect(tanks.single.role, 'diluent');
  });

  test('untagged CCR with several gases and no sample gas: open-circuit '
      'threshold, no Bailout', () {
    final tanks = resolveParsedTanks(makeParsedDive(gasMixes: threeGases()));
    expect(roleOf(tanks, 10.0), 'backGas');
    expect(roleOf(tanks, 18.0), 'backGas');
    expect(roleOf(tanks, 50.0), 'deco');
  });

  test('a first breathed gas tagged sidemount is not made the diluent', () {
    final tanks = resolveParsedTanks(
      makeParsedDive(
        gasMixes: threeGases(firstUsage: 3),
        samples: [sample(0, 0), sample(1200, 1)],
      ),
    );
    expect(roleOf(tanks, 10.0), 'backGas');
    expect(tanks.where((t) => t.role == 'diluent'), isEmpty);
  });

  test('a tagged diluent elsewhere wins: no inference', () {
    final tanks = resolveParsedTanks(
      makeParsedDive(
        gasMixes: [
          pigeon.GasMix(index: 0, o2Percent: 10.0, hePercent: 50.0),
          pigeon.GasMix(index: 1, o2Percent: 18.0, hePercent: 45.0),
          pigeon.GasMix(index: 2, o2Percent: 21.0, hePercent: 0.0, usage: 2),
        ],
        samples: [sample(0, 0), sample(1200, 1)],
      ),
    );
    expect(roleOf(tanks, 21.0), 'diluent');
    expect(roleOf(tanks, 10.0), 'bailout');
    expect(roleOf(tanks, 18.0), 'stage');
  });

  test('an untagged transmitter holding the inferred diluent is Diluent', () {
    final tanks = resolveParsedTanks(
      makeParsedDive(
        gasMixes: threeGases(),
        tanks: [
          pigeon.TankInfo(
            index: 0,
            gasMixIndex: 0,
            startPressureBar: 200.0,
            endPressureBar: 150.0,
            transmitterSerial: 77,
          ),
        ],
        samples: [sample(0, 0), sample(600, 0), sample(1200, 1)],
      ),
    );
    expect(tanks.firstWhere((t) => t.index == 0).role, 'diluent');
    expect(roleOf(tanks, 18.0), 'bailout');
  });

  test('sensorlessTankRole agrees with resolveParsedTanks', () {
    final parsed = makeParsedDive(
      gasMixes: threeGases(),
      samples: [sample(0, 0), sample(1200, 1)],
    );
    final tanks = resolveParsedTanks(parsed);
    for (final gas in parsed.gasMixes) {
      expect(
        sensorlessTankRole(parsed, gas.index).name,
        roleOf(tanks, gas.o2Percent),
        reason: 'gas ${gas.index}',
      );
    }
  });

  for (final mode in ['oc', 'scr']) {
    test('$mode untagged dives are unchanged', () {
      final tanks = resolveParsedTanks(
        makeParsedDive(
          diveMode: mode,
          gasMixes: threeGases(),
          samples: [sample(0, 0), sample(1200, 1)],
        ),
      );
      expect(roleOf(tanks, 10.0), 'backGas');
      expect(roleOf(tanks, 18.0), 'backGas');
      expect(roleOf(tanks, 50.0), 'deco');
    });
  }
}
