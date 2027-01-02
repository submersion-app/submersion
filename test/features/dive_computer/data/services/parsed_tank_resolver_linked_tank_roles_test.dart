import 'package:flutter_test/flutter_test.dart';
import 'package:libdivecomputer_plugin/libdivecomputer_plugin.dart' as pigeon;
import 'package:submersion/features/dive_computer/data/services/parsed_tank_resolver.dart';
import 'package:submersion/features/dive_computer/domain/entities/downloaded_dive.dart';

/// A tank record the computer linked to a gas, with no usage tag of its own,
/// takes the role that gas gets without a tank record: the gas mix's own tag,
/// and on a rebreather dive the bailout rule (issues #1801 and #5801). Divesoft
/// Freedom links tank i to gas i and tags only its gas mixes; Atomics Cobalt
/// lists every gas as a linked, untagged tank record.
void main() {
  const unknownGasMixIndex = 4294967295; // DC_GASMIX_UNKNOWN

  pigeon.ParsedDive makeParsedDive({
    required List<pigeon.GasMix> gasMixes,
    required List<pigeon.TankInfo> tanks,
    List<pigeon.ProfileSample> samples = const [],
    String diveMode = 'ccr',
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

  pigeon.TankInfo linkedTank(int index, {int? usage}) => pigeon.TankInfo(
    index: index,
    gasMixIndex: index,
    startPressureBar: 200.0,
    endPressureBar: 150.0,
    usage: usage,
  );

  pigeon.ProfileSample sample(int t, int gasMixIndex) => pigeon.ProfileSample(
    timeSeconds: t,
    depthMeters: 30.0,
    tankIndex: 0,
    gasMixIndex: gasMixIndex,
  );

  String? roleOf(List<DownloadedTank> tanks, int index) =>
      tanks.firstWhere((t) => t.index == index).role;

  test('Divesoft-style CCR: linked untagged tanks take their gas mix tags', () {
    final tanks = resolveParsedTanks(
      makeParsedDive(
        gasMixes: [
          pigeon.GasMix(index: 0, o2Percent: 100.0, hePercent: 0.0, usage: 1),
          pigeon.GasMix(index: 1, o2Percent: 21.0, hePercent: 0.0, usage: 2),
          pigeon.GasMix(index: 2, o2Percent: 18.0, hePercent: 45.0),
        ],
        tanks: [linkedTank(0, usage: 0), linkedTank(1, usage: 0)],
        samples: [sample(0, 1), sample(1200, 1)],
      ),
    );
    expect(roleOf(tanks, 0), 'oxygenSupply');
    expect(roleOf(tanks, 1), 'diluent');
    expect(resolveDiluentGas(tanks), (o2: 21.0, he: 0.0));
    expect(tanks.firstWhere((t) => t.o2Percent == 18.0).role, 'bailout');
  });

  test('Atomics-style CCR: every open-circuit gas on a linked tank record '
      'is a bailout', () {
    final tanks = resolveParsedTanks(
      makeParsedDive(
        gasMixes: [
          pigeon.GasMix(index: 0, o2Percent: 10.0, hePercent: 50.0),
          pigeon.GasMix(index: 1, o2Percent: 18.0, hePercent: 45.0),
          pigeon.GasMix(index: 2, o2Percent: 32.0, hePercent: 0.0),
          pigeon.GasMix(index: 3, o2Percent: 50.0, hePercent: 0.0),
        ],
        tanks: [for (var i = 0; i < 4; i++) linkedTank(i)],
        samples: [sample(0, 0), sample(1800, 1)],
      ),
    );
    expect(roleOf(tanks, 0), 'diluent');
    expect(roleOf(tanks, 1), 'bailout');
    expect(roleOf(tanks, 2), 'bailout');
    expect(roleOf(tanks, 3), 'bailout');
  });

  // Issue #6429: the Symbios tags its diluents once one is edited during the
  // dive. Untagged, the edited mix read as a bailout, so the switch to it put
  // the rest of the dive on open circuit.
  test('Symbios-style CCR: a diluent edited during the dive stays one', () {
    final parsed = makeParsedDive(
      gasMixes: [
        pigeon.GasMix(index: 0, o2Percent: 50.0, hePercent: 0.0),
        pigeon.GasMix(index: 1, o2Percent: 10.0, hePercent: 50.0, usage: 2),
        pigeon.GasMix(index: 2, o2Percent: 12.0, hePercent: 50.0, usage: 2),
      ],
      tanks: [linkedTank(1)],
      samples: [sample(0, 1), sample(2160, 2)],
    );
    final tanks = resolveParsedTanks(parsed);
    final edited = tanks.firstWhere((t) => t.o2Percent == 12.0);
    expect(tanks.firstWhere((t) => t.o2Percent == 10.0).role, 'diluent');
    expect(edited.role, 'diluent');
    expect(tanks.firstWhere((t) => t.o2Percent == 50.0).role, 'bailout');
    expect(resolveDiluentGas(tanks), (o2: 10.0, he: 50.0));
    expect(resolveGasSwitches(parsed).single.toTankIndex, edited.index);
  });

  test('a tank record with its own usage tag keeps it', () {
    final tanks = resolveParsedTanks(
      makeParsedDive(
        gasMixes: [
          pigeon.GasMix(index: 0, o2Percent: 21.0, hePercent: 0.0, usage: 2),
          pigeon.GasMix(index: 1, o2Percent: 18.0, hePercent: 45.0),
        ],
        tanks: [linkedTank(0), linkedTank(1, usage: 3)],
        samples: [sample(0, 0)],
      ),
    );
    expect(roleOf(tanks, 1), 'backGas');
  });

  test('an unlinked tank record credited by pressure keeps the threshold', () {
    pigeon.ProfileSample reading(int t, double bar) => pigeon.ProfileSample(
      timeSeconds: t,
      depthMeters: 30.0,
      tankIndex: 0,
      pressureBar: bar,
      gasMixIndex: 1,
    );
    final tanks = resolveParsedTanks(
      makeParsedDive(
        gasMixes: [
          pigeon.GasMix(index: 0, o2Percent: 21.0, hePercent: 0.0, usage: 2),
          pigeon.GasMix(index: 1, o2Percent: 18.0, hePercent: 45.0),
        ],
        tanks: [
          pigeon.TankInfo(
            index: 0,
            gasMixIndex: unknownGasMixIndex,
            startPressureBar: 200.0,
            endPressureBar: 150.0,
          ),
        ],
        samples: [reading(0, 200.0), reading(600, 175.0), reading(1200, 150.0)],
      ),
    );
    expect(roleOf(tanks, 0), 'backGas');
  });

  test('open-circuit linked tanks are unchanged', () {
    final tanks = resolveParsedTanks(
      makeParsedDive(
        diveMode: 'oc',
        gasMixes: [
          pigeon.GasMix(index: 0, o2Percent: 21.0, hePercent: 0.0),
          pigeon.GasMix(index: 1, o2Percent: 50.0, hePercent: 0.0),
        ],
        tanks: [linkedTank(0), linkedTank(1)],
        samples: [sample(0, 0), sample(1800, 1)],
      ),
    );
    expect(roleOf(tanks, 0), 'backGas');
    expect(roleOf(tanks, 1), 'deco');
  });
}
