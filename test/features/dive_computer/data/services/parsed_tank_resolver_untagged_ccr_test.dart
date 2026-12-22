import 'package:flutter_test/flutter_test.dart';
import 'package:libdivecomputer_plugin/libdivecomputer_plugin.dart' as pigeon;
import 'package:submersion/features/dive_computer/data/services/parsed_tank_resolver.dart';
import 'package:submersion/features/dive_computer/domain/entities/downloaded_dive.dart';

/// Issue #1801: many parsers report a CCR dive but tag no gas as the diluent
/// (Atomics Cobalt, Deep Six Excursion, Dive Rite NiTek Q, DiveSystem iDive,
/// Halcyon Symbios, Oceanic DSX, Suunto D9 family). The #1752 bailout ranking
/// then took the diluent for the leanest bailout gas. The resolver now infers
/// the diluent from the gas the dive started on, and with nothing to go on
/// keeps the open-circuit threshold instead of the bailout rule (#5801).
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

  String? roleOf(List<DownloadedTank> tanks, double o2) =>
      tanks.firstWhere((t) => t.o2Percent == o2).role;

  test('untagged CCR: the first breathed gas is the diluent, the rest are '
      'bailouts', () {
    final tanks = resolveParsedTanks(
      makeParsedDive(
        gasMixes: threeGases(),
        samples: [sample(0, 0), sample(600, 0), sample(1200, 1)],
      ),
    );
    expect(roleOf(tanks, 10.0), 'diluent');
    expect(roleOf(tanks, 18.0), 'bailout');
    expect(roleOf(tanks, 50.0), 'bailout');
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
    expect(roleOf(tanks, 50.0), 'bailout');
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

  test('untagged CCR: an out-of-range gas index on the first sample is '
      'skipped, and the next gas is the diluent', () {
    final tanks = resolveParsedTanks(
      makeParsedDive(
        gasMixes: threeGases(),
        samples: [sample(0, 9), sample(5, 0), sample(1200, 1)],
      ),
    );
    expect(roleOf(tanks, 10.0), 'diluent');
    expect(roleOf(tanks, 18.0), 'bailout');
  });

  test('untagged CCR: a sample with no gas before the first named gas means '
      'no starting gas, even after an out-of-range index', () {
    final tanks = resolveParsedTanks(
      makeParsedDive(
        gasMixes: threeGases(),
        samples: [sample(0, 9), sample(5, null), sample(1800, 1)],
      ),
    );
    expect(tanks.where((t) => t.role == 'diluent'), isEmpty);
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

  test('a first breathed gas tagged oxygen is not made the diluent', () {
    final tanks = resolveParsedTanks(
      makeParsedDive(
        gasMixes: threeGases(firstUsage: 1),
        samples: [sample(0, 0), sample(1200, 1)],
      ),
    );
    expect(roleOf(tanks, 10.0), 'oxygenSupply');
    expect(tanks.where((t) => t.role == 'diluent'), isEmpty);
  });

  test('a tagged transmitter linked to the inferred diluent keeps its own '
      'role', () {
    final tanks = resolveParsedTanks(
      makeParsedDive(
        gasMixes: threeGases(),
        tanks: [
          pigeon.TankInfo(
            index: 0,
            gasMixIndex: 0,
            startPressureBar: 200.0,
            endPressureBar: 150.0,
            usage: 3, // DC_USAGE_SIDEMOUNT
            transmitterSerial: 77,
          ),
        ],
        samples: [sample(0, 0), sample(1200, 1)],
      ),
    );
    expect(tanks.firstWhere((t) => t.index == 0).role, 'backGas');
  });

  test('an untagged CCR dive with an inferred diluent marks never-breathed '
      'bailout gases unused', () {
    final tanks = resolveParsedTanks(
      makeParsedDive(
        gasMixes: threeGases(),
        samples: [sample(0, 0), sample(1200, 1)],
      ),
    );
    expect(tanks.firstWhere((t) => t.o2Percent == 50.0).unusedOcGas, isTrue);
    expect(tanks.firstWhere((t) => t.o2Percent == 18.0).unusedOcGas, isFalse);
    expect(tanks.firstWhere((t) => t.o2Percent == 10.0).unusedOcGas, isFalse);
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
    expect(roleOf(tanks, 18.0), 'bailout');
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

  test('an unused bailout transmitter that cools on the loop is not made the '
      'diluent, and the bailout gas is kept', () {
    // Halcyon reports its bailout transmitters untagged and unlinked. The
    // bottle cools while the diver is on the loop, a fall that is no
    // evidence it holds the diluent.
    pigeon.ProfileSample reading(int t, int gas, double bar) =>
        pigeon.ProfileSample(
          timeSeconds: t,
          depthMeters: 30.0,
          tankIndex: 0,
          pressureBar: bar,
          gasMixIndex: gas,
        );
    final tanks = resolveParsedTanks(
      makeParsedDive(
        gasMixes: [
          pigeon.GasMix(index: 0, o2Percent: 10.0, hePercent: 50.0),
          pigeon.GasMix(index: 1, o2Percent: 18.0, hePercent: 45.0),
        ],
        tanks: [
          pigeon.TankInfo(
            index: 0,
            gasMixIndex: unknownGasMixIndex,
            startPressureBar: 200.0,
            endPressureBar: 195.0,
            transmitterSerial: 77,
          ),
        ],
        samples: [
          reading(0, 0, 200.0),
          reading(600, 0, 198.0),
          reading(1800, 0, 195.0),
        ],
      ),
    );
    expect(tanks.where((t) => t.role == 'diluent'), hasLength(lessThan(2)));
    expect(tanks.firstWhere((t) => t.index == 0).role, isNot('diluent'));
    final bailoutGas = tanks.where((t) => t.o2Percent == 18.0);
    expect(bailoutGas, isNotEmpty);
    expect(bailoutGas.every((t) => t.role == 'bailout'), isTrue);
    expect(bailoutGas.every((t) => !t.unusedOcGas), isTrue);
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
