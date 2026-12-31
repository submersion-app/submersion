import 'package:flutter_test/flutter_test.dart';
import 'package:libdivecomputer_plugin/libdivecomputer_plugin.dart' as pigeon;
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_computer/data/services/parsed_tank_resolver.dart';
import 'package:submersion/features/dive_computer/domain/entities/downloaded_dive.dart';

/// Issue #5801: on a CCR dive with a known diluent every open-circuit gas is
/// a bailout. The resolver used to rank them with the open-circuit heuristic
/// (leanest gas Bailout, 41% O2 or more Deco, the rest Stage), so deco and
/// intermediate bailouts came in as Deco and Stage.
void main() {
  pigeon.ParsedDive makeParsedDive({
    List<pigeon.ProfileSample> samples = const [],
    List<pigeon.TankInfo> tanks = const [],
    required List<pigeon.GasMix> gasMixes,
    String? diveMode = 'ccr',
  }) {
    return pigeon.ParsedDive(
      fingerprint: 'test',
      dateTimeYear: 2026,
      dateTimeMonth: 12,
      dateTimeDay: 16,
      dateTimeHour: 9,
      dateTimeMinute: 0,
      dateTimeSecond: 0,
      maxDepthMeters: 70.0,
      avgDepthMeters: 40.0,
      durationSeconds: 5400,
      samples: samples,
      tanks: tanks,
      gasMixes: gasMixes,
      diveMode: diveMode,
      events: const [],
    );
  }

  // The issue's Perdix dive: a tagged Tx 17/48 diluent and four bailouts.
  List<pigeon.GasMix> perdixGases({int? diluentUsage = 2}) => [
    pigeon.GasMix(
      index: 0,
      o2Percent: 17.0,
      hePercent: 48.0,
      usage: diluentUsage,
    ),
    pigeon.GasMix(index: 1, o2Percent: 18.0, hePercent: 48.0),
    pigeon.GasMix(index: 2, o2Percent: 32.0, hePercent: 0.0),
    pigeon.GasMix(index: 3, o2Percent: 50.0, hePercent: 0.0),
    pigeon.GasMix(index: 4, o2Percent: 99.0, hePercent: 0.0),
  ];

  String? roleOf(List<DownloadedTank> tanks, double o2) =>
      tanks.firstWhere((t) => t.o2Percent == o2).role;

  group('resolveParsedTanks on a CCR dive with a known diluent', () {
    test('every open-circuit gas is a bailout', () {
      final tanks = resolveParsedTanks(makeParsedDive(gasMixes: perdixGases()));

      expect(roleOf(tanks, 17.0), TankRole.diluent.name);
      expect(roleOf(tanks, 18.0), TankRole.bailout.name);
      expect(roleOf(tanks, 32.0), TankRole.bailout.name);
      expect(roleOf(tanks, 50.0), TankRole.bailout.name);
      expect(roleOf(tanks, 99.0), TankRole.bailout.name);
    });

    test('a gas the computer tags as oxygen stays the oxygen supply', () {
      final gases = [
        ...perdixGases().take(4),
        pigeon.GasMix(index: 4, o2Percent: 99.0, hePercent: 0.0, usage: 1),
      ];
      final tanks = resolveParsedTanks(makeParsedDive(gasMixes: gases));

      expect(roleOf(tanks, 99.0), TankRole.oxygenSupply.name);
      expect(roleOf(tanks, 50.0), TankRole.bailout.name);
    });

    test('an inferred diluent counts as known', () {
      final tanks = resolveParsedTanks(
        makeParsedDive(
          gasMixes: perdixGases(diluentUsage: null),
          samples: [
            pigeon.ProfileSample(
              timeSeconds: 0,
              depthMeters: 30.0,
              gasMixIndex: 0,
            ),
          ],
        ),
      );

      expect(roleOf(tanks, 17.0), TankRole.diluent.name);
      expect(roleOf(tanks, 32.0), TankRole.bailout.name);
      expect(roleOf(tanks, 50.0), TankRole.bailout.name);
    });

    test('an untagged tank record the computer linked to a gas is a '
        'bailout, and so is every gas left with no transmitter', () {
      final tanks = resolveParsedTanks(
        makeParsedDive(
          gasMixes: perdixGases(),
          tanks: [
            pigeon.TankInfo(
              index: 0,
              gasMixIndex: 3,
              startPressureBar: 200.0,
              endPressureBar: 190.0,
            ),
          ],
        ),
      );

      expect(roleOf(tanks, 50.0), TankRole.bailout.name);
      expect(roleOf(tanks, 32.0), TankRole.bailout.name);
      expect(roleOf(tanks, 99.0), TankRole.bailout.name);
    });

    test('sensorlessTankRole gives the same bailout role', () {
      final parsed = makeParsedDive(gasMixes: perdixGases());

      expect(sensorlessTankRole(parsed, 3), TankRole.bailout);
      expect(sensorlessTankRole(parsed, 2), TankRole.bailout);
      expect(sensorlessTankRole(parsed, 0), TankRole.diluent);
    });
  });

  group('roles that stay as they were', () {
    test('a CCR dive with no diluent keeps the open-circuit threshold', () {
      final tanks = resolveParsedTanks(
        makeParsedDive(gasMixes: perdixGases(diluentUsage: null)),
      );

      expect(roleOf(tanks, 50.0), TankRole.deco.name);
      expect(roleOf(tanks, 32.0), TankRole.backGas.name);
    });

    test('an open-circuit dive keeps the open-circuit threshold', () {
      final tanks = resolveParsedTanks(
        makeParsedDive(
          gasMixes: perdixGases(diluentUsage: null),
          diveMode: 'oc',
        ),
      );

      expect(roleOf(tanks, 50.0), TankRole.deco.name);
      expect(roleOf(tanks, 18.0), TankRole.backGas.name);
    });
  });

  group('ccrGasRolesRankedBefore5801', () {
    Set<String> ranked(
      pigeon.ParsedDive parsed, {
      required double o2,
      double he = 0.0,
    }) => ccrGasRolesRankedBefore5801(parsed, o2Percent: o2, hePercent: he);

    test('gives the Deco and Stage the old ranking gave', () {
      final parsed = makeParsedDive(gasMixes: perdixGases());

      expect(ranked(parsed, o2: 50.0), {TankRole.deco.name});
      expect(ranked(parsed, o2: 99.0), {TankRole.deco.name});
      expect(ranked(parsed, o2: 32.0), {TankRole.stage.name});
    });

    test('is empty for the gas the old ranking already made the bailout', () {
      final parsed = makeParsedDive(gasMixes: perdixGases());

      expect(ranked(parsed, o2: 18.0, he: 48.0), isEmpty);
    });

    test('gives Stage to a gas that only lost the helium tie-break', () {
      final parsed = makeParsedDive(
        gasMixes: [
          ...perdixGases(),
          pigeon.GasMix(index: 5, o2Percent: 18.0, hePercent: 35.0),
        ],
      );

      expect(ranked(parsed, o2: 18.0, he: 35.0), {TankRole.stage.name});
      expect(ranked(parsed, o2: 18.0, he: 48.0), isEmpty);
    });

    test('is empty for the diluent, a gas not on the dive and an '
        'open-circuit dive', () {
      final parsed = makeParsedDive(gasMixes: perdixGases());

      expect(ranked(parsed, o2: 17.0, he: 48.0), isEmpty);
      expect(ranked(parsed, o2: 40.0), isEmpty);
      expect(
        ranked(
          makeParsedDive(gasMixes: perdixGases(), diveMode: 'oc'),
          o2: 50.0,
        ),
        isEmpty,
      );
    });

    test('on a computer that tags no diluent, also gives the role the '
        'ranking before #5413 gave, with the diluent among the gases', () {
      // 10/50 is the diluent, untagged and breathed first. Before #5413 it
      // was the leanest gas and took Bailout, so 18/45 came in as Stage.
      final parsed = makeParsedDive(
        gasMixes: [
          pigeon.GasMix(index: 0, o2Percent: 10.0, hePercent: 50.0),
          pigeon.GasMix(index: 1, o2Percent: 18.0, hePercent: 45.0),
          pigeon.GasMix(index: 2, o2Percent: 50.0, hePercent: 0.0),
        ],
        samples: [
          pigeon.ProfileSample(
            timeSeconds: 0,
            depthMeters: 30.0,
            gasMixIndex: 0,
          ),
        ],
      );

      expect(ranked(parsed, o2: 18.0, he: 45.0), {TankRole.stage.name});
      expect(ranked(parsed, o2: 50.0), {TankRole.deco.name});
    });

    test('on a CCR dive with no diluent to infer, only the ranking before '
        '#5413 applies', () {
      final parsed = makeParsedDive(gasMixes: perdixGases(diluentUsage: null));

      // 17/48 was the leanest gas and took Bailout then.
      expect(ranked(parsed, o2: 18.0, he: 48.0), {TankRole.stage.name});
      expect(ranked(parsed, o2: 17.0, he: 48.0), isEmpty);
    });

    test('a tie within floating-point noise from the native fraction * 100.0 '
        'conversion is still a tie', () {
      // Each platform converter computes the percentages on its own, so two
      // mixes set to the same nominal values can differ by a few ULPs.
      final parsed = makeParsedDive(
        gasMixes: [
          ...perdixGases(),
          pigeon.GasMix(
            index: 5,
            o2Percent: 18.0 + 4e-14,
            hePercent: 48.0 - 4e-14,
          ),
        ],
      );

      expect(ranked(parsed, o2: 18.0 + 4e-14, he: 48.0 - 4e-14), isEmpty);
    });

    test('reads a stored gas against the closest gas, not a near '
        'neighbour', () {
      final parsed = makeParsedDive(
        gasMixes: [
          ...perdixGases(),
          pigeon.GasMix(index: 5, o2Percent: 18.3, hePercent: 48.0),
        ],
      );

      // 18/48 was the bottom Bailout; 18.3/48 was a Stage.
      expect(ranked(parsed, o2: 18.0, he: 48.0), isEmpty);
      expect(ranked(parsed, o2: 18.3, he: 48.0), {TankRole.stage.name});
    });

    test('matches a stored gas within half a percent', () {
      final parsed = makeParsedDive(gasMixes: perdixGases());

      expect(ranked(parsed, o2: 50.3), {TankRole.deco.name});
    });
  });
}
