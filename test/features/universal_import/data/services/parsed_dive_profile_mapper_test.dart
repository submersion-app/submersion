import 'package:flutter_test/flutter_test.dart';
import 'package:libdivecomputer_plugin/libdivecomputer_plugin.dart' as pigeon;

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/universal_import/data/services/parsed_dive_profile_mapper.dart';

void main() {
  group('ParsedDiveProfileMapper.samples Avelo fields (#4664)', () {
    test('carries them under their own keys', () {
      final maps = ParsedDiveProfileMapper.samples(
        _dive(const [], [
          pigeon.ProfileSample(
            timeSeconds: 0,
            depthMeters: 3.0,
            aveloBuoyancy: -0.393,
            aveloGasRemaining: 100,
            computerRmv: 10.68,
          ),
          pigeon.ProfileSample(timeSeconds: 10, depthMeters: 4.0),
        ]),
      );

      expect(maps[0]['aveloBuoyancy'], -0.393);
      expect(maps[0]['aveloGasRemaining'], 100);
      expect(maps[0]['computerRmv'], 10.68);
      expect(maps[1].containsKey('aveloBuoyancy'), isFalse);
      expect(maps[1].containsKey('aveloGasRemaining'), isFalse);
      expect(maps[1].containsKey('computerRmv'), isFalse);
    });

    test('carries trim under its own key (#5098)', () {
      final maps = ParsedDiveProfileMapper.samples(
        _dive(const [], [
          pigeon.ProfileSample(timeSeconds: 0, depthMeters: 3.0, trim: -13.0),
          pigeon.ProfileSample(timeSeconds: 10, depthMeters: 4.0),
        ]),
      );

      expect(maps[0]['trim'], -13.0);
      expect(maps[1].containsKey('trim'), isFalse);
    });
  });

  group('ParsedDiveProfileMapper.samples tank pressures (#5931)', () {
    test('carries every transmitter a sample reports, not only the last', () {
      final maps = ParsedDiveProfileMapper.samples(
        _dive(const [], [
          // Both transmitters; the pair holds only the last one (tank 1).
          pigeon.ProfileSample(
            timeSeconds: 0,
            depthMeters: 3.0,
            pressureBar: 195.0,
            tankIndex: 1,
            tankPressuresBar: [180.0, 195.0],
          ),
          // Only the second transmitter reported in this sample.
          pigeon.ProfileSample(
            timeSeconds: 10,
            depthMeters: 4.0,
            pressureBar: 194.0,
            tankIndex: 1,
            tankPressuresBar: [null, 194.0],
          ),
          // A source without the per-tank list falls back to the pair.
          pigeon.ProfileSample(
            timeSeconds: 20,
            depthMeters: 5.0,
            pressureBar: 170.0,
            tankIndex: 0,
          ),
          // No tank index on the pair: the reading belongs to tank 0.
          pigeon.ProfileSample(
            timeSeconds: 30,
            depthMeters: 5.0,
            pressureBar: 169.0,
          ),
          pigeon.ProfileSample(timeSeconds: 40, depthMeters: 5.0),
        ]),
      );

      expect(maps[0]['allTankPressures'], [
        {'pressure': 180.0, 'tankIndex': 0},
        {'pressure': 195.0, 'tankIndex': 1},
      ]);
      expect(maps[1]['allTankPressures'], [
        {'pressure': 194.0, 'tankIndex': 1},
      ]);
      expect(maps[2]['allTankPressures'], [
        {'pressure': 170.0, 'tankIndex': 0},
      ]);
      expect(maps[3]['allTankPressures'], [
        {'pressure': 169.0, 'tankIndex': 0},
      ]);
      expect(maps[4].containsKey('allTankPressures'), isFalse);
    });

    test('leaves the key out when the per-tank list holds no reading', () {
      final maps = ParsedDiveProfileMapper.samples(
        _dive(const [], [
          pigeon.ProfileSample(
            timeSeconds: 0,
            depthMeters: 3.0,
            tankPressuresBar: [null, null],
          ),
        ]),
      );

      expect(maps[0].containsKey('allTankPressures'), isFalse);
    });
  });

  group('ParsedDiveProfileMapper.gasSwitches', () {
    // A trimix bottom gas, then EAN50 and oxygen for deco.
    final mixes = [
      pigeon.GasMix(index: 0, o2Percent: 21.0, hePercent: 35.0),
      pigeon.GasMix(index: 1, o2Percent: 50.0, hePercent: 0.0),
      pigeon.GasMix(index: 2, o2Percent: 100.0, hePercent: 0.0),
    ];

    Map<String, dynamic> tank(double o2, [double he = 0.0]) => {
      'gasMix': GasMix(o2: o2, he: he),
    };

    test('a change of gas mix becomes a switch to the matching tank', () {
      final result = _gasSwitches(
        _dive(mixes, [
          _sample(0, 0.0, 0),
          _sample(600, 60.0, 0),
          _sample(1800, 21.0, 1),
          _sample(2400, 6.0, 2),
          _sample(2700, 0.0, 2),
        ]),
        [tank(21.0, 35.0), tank(50.0), tank(100.0)],
      );

      expect(result.gasSwitches, [
        {'timestamp': 1800, 'depth': 21.0, 'tankIndex': 1},
        {'timestamp': 2400, 'depth': 6.0, 'tankIndex': 2},
      ]);
      expect(result.tanks, hasLength(3));
    });

    test('matches tanks by gas, not by position', () {
      final result = _gasSwitches(
        _dive(mixes, [_sample(0, 0.0, 0), _sample(1800, 21.0, 1)]),
        // The source lists the deco gas first.
        [tank(50.0), tank(21.0, 35.0)],
      );

      expect(result.gasSwitches, [
        {'timestamp': 1800, 'depth': 21.0, 'tankIndex': 0},
      ]);
    });

    test('tolerates the fraction-to-percent rounding of the native bridge', () {
      final result = _gasSwitches(
        _dive(
          [
            pigeon.GasMix(index: 0, o2Percent: 32.000000001, hePercent: 0.0),
            pigeon.GasMix(index: 1, o2Percent: 49.999999, hePercent: 0.0),
          ],
          [_sample(0, 0.0, 0), _sample(1500, 21.0, 1)],
        ),
        [tank(32.0), tank(50.0)],
      );

      expect(result.gasSwitches.single['tankIndex'], 1);
    });

    test('appends a pressureless cylinder for a gas the source never '
        'listed', () {
      final listed = [tank(21.0, 35.0)];
      final result = _gasSwitches(
        _dive(mixes, [
          _sample(0, 0.0, 0),
          _sample(1800, 21.0, 1),
          _sample(2400, 6.0, 2),
        ]),
        listed,
      );

      expect(result.tanks, hasLength(3));
      expect(result.tanks[1]['gasMix'], const GasMix(o2: 50.0));
      expect(result.tanks[1]['role'], TankRole.deco);
      expect(result.tanks[1]['order'], 1);
      expect(result.tanks[1].containsKey('startPressure'), isFalse);
      expect(result.tanks[2]['gasMix'], const GasMix(o2: 100.0));
      expect(result.gasSwitches, [
        {'timestamp': 1800, 'depth': 21.0, 'tankIndex': 1},
        {'timestamp': 2400, 'depth': 6.0, 'tankIndex': 2},
      ]);
      // The caller's list is left as it was.
      expect(listed, hasLength(1));
    });

    test('with no listed tanks the starting gas comes first', () {
      final result = _gasSwitches(
        _dive(mixes, [
          _sample(0, 0.0, 0),
          _sample(1800, 21.0, 1),
          _sample(2400, 6.0, 2),
        ]),
        const [],
      );

      expect(result.tanks.map((t) => t['gasMix']), const [
        GasMix(o2: 21.0, he: 35.0),
        GasMix(o2: 50.0),
        GasMix(o2: 100.0),
      ]);
      expect(result.tanks[0]['role'], TankRole.backGas);
      expect(result.tanks.map((t) => t['order']), [0, 1, 2]);
      expect(result.gasSwitches.map((s) => s['tankIndex']), [1, 2]);
    });

    test('a gas switched to twice gets one appended cylinder', () {
      final result = _gasSwitches(
        _dive(mixes, [
          _sample(0, 0.0, 0),
          _sample(1800, 21.0, 1),
          _sample(1900, 24.0, 0),
          _sample(2000, 21.0, 1),
        ]),
        [tank(21.0, 35.0)],
      );

      expect(result.tanks, hasLength(2));
      expect(result.gasSwitches.map((s) => s['tankIndex']), [1, 0, 1]);
    });

    test('a rebreather diluent and bailout keep their roles and their own '
        'cylinders when they share a mix', () {
      final result = _gasSwitches(
        _dive(
          [
            pigeon.GasMix(index: 0, o2Percent: 10.0, hePercent: 50.0),
            pigeon.GasMix(index: 1, o2Percent: 10.0, hePercent: 50.0, usage: 2),
          ],
          [_sample(0, 0.0, 1), _sample(2000, 90.0, 0)],
          diveMode: 'ccr',
        ),
        const [],
      );

      expect(result.tanks.map((t) => t['role']), [
        TankRole.diluent,
        TankRole.bailout,
      ]);
      expect(result.gasSwitches, [
        {'timestamp': 2000, 'depth': 90.0, 'tankIndex': 1},
      ]);
    });

    test('a change between two gases on the same listed tank is not a '
        'switch', () {
      final result = _gasSwitches(
        _dive(
          [
            pigeon.GasMix(index: 0, o2Percent: 21.0, hePercent: 35.0),
            pigeon.GasMix(index: 1, o2Percent: 21.0, hePercent: 35.0),
            pigeon.GasMix(index: 2, o2Percent: 50.0, hePercent: 0.0),
          ],
          [_sample(0, 0.0, 0), _sample(900, 40.0, 1), _sample(1800, 21.0, 2)],
        ),
        [tank(21.0, 35.0), tank(50.0)],
      );

      expect(result.gasSwitches, [
        {'timestamp': 1800, 'depth': 21.0, 'tankIndex': 1},
      ]);
    });

    test('an appended cylinder does not inherit the pressures of a tank the '
        'source never listed', () {
      final profile = <Map<String, dynamic>>[
        {
          'timestamp': 0,
          'depth': 0.0,
          'allTankPressures': <Map<String, dynamic>>[
            {'pressure': 210.0, 'tankIndex': 0},
            {'pressure': 200.0, 'tankIndex': 1},
          ],
        },
        {
          'timestamp': 1800,
          'depth': 21.0,
          'allTankPressures': <Map<String, dynamic>>[
            {'pressure': 150.0, 'tankIndex': 1},
          ],
        },
        {'timestamp': 2400, 'depth': 6.0},
      ];
      final result = ParsedDiveProfileMapper.gasSwitches(
        _dive(mixes, [_sample(0, 0.0, 0), _sample(1800, 21.0, 1)]),
        [tank(21.0, 35.0)],
        profile: profile,
      );

      // The EAN50 is appended at position 1, where tank index 1's readings
      // would land; they were dropped before and stay dropped.
      expect(result.tanks, hasLength(2));
      expect(result.profile, [
        {
          'timestamp': 0,
          'depth': 0.0,
          'allTankPressures': [
            {'pressure': 210.0, 'tankIndex': 0},
          ],
        },
        {'timestamp': 1800, 'depth': 21.0},
        {'timestamp': 2400, 'depth': 6.0},
      ]);
      expect(result.profile[2], same(profile[2]));
      // The caller's profile is left as it was.
      expect(profile[0]['allTankPressures'], hasLength(2));
    });

    test('a gauge dive gets no switches and no cylinders, as on download', () {
      final listed = [tank(21.0, 35.0)];
      final profile = <Map<String, dynamic>>[
        {'timestamp': 0, 'depth': 0.0},
      ];
      final result = ParsedDiveProfileMapper.gasSwitches(
        _dive(mixes, [
          _sample(0, 0.0, 0),
          _sample(1800, 21.0, 1),
        ], diveMode: 'gauge'),
        listed,
        profile: profile,
      );

      expect(result.gasSwitches, isEmpty);
      expect(result.tanks, same(listed));
      expect(result.profile, same(profile));
    });

    test('a single-gas dive has no switches and keeps its tanks', () {
      final listed = [tank(32.0)];
      final result = _gasSwitches(
        _dive(
          [pigeon.GasMix(index: 0, o2Percent: 32.0, hePercent: 0.0)],
          [_sample(0, 0.0, 0), _sample(1200, 18.0, 0)],
        ),
        listed,
      );

      expect(result.gasSwitches, isEmpty);
      expect(result.tanks, same(listed));
    });

    test('a switch to oxygen does not land on the loop oxygen supply '
        '(#5933)', () {
      final result = _gasSwitches(
        _dive(mixes, [
          _sample(0, 0.0, 0),
          _sample(2400, 6.0, 2),
        ], diveMode: 'ccr'),
        [
          tank(21.0, 35.0),
          {...tank(100.0), 'role': TankRole.oxygenSupply.name},
        ],
      );

      // The open-circuit oxygen gets a cylinder of its own.
      expect(result.gasSwitches, [
        {'timestamp': 2400, 'depth': 6.0, 'tankIndex': 2},
      ]);
      expect(result.tanks, hasLength(3));
      expect((result.tanks[2]['gasMix'] as GasMix).o2, 100.0);
    });

    group('a loop diluent and an open-circuit gas of the same mix '
        '(#5933)', () {
      // Open-circuit air, the diluent, and a bailout with the diluent's mix.
      final ccrMixes = [
        pigeon.GasMix(index: 0, o2Percent: 21.0, hePercent: 0.0),
        pigeon.GasMix(index: 1, o2Percent: 18.0, hePercent: 45.0, usage: 2),
        pigeon.GasMix(index: 2, o2Percent: 18.0, hePercent: 45.0),
      ];
      // On the loop, then bailed out to the open-circuit 18/45.
      final ccrDive = _dive(ccrMixes, [
        _sample(0, 0.0, 1),
        _sample(1800, 40.0, 2),
      ], diveMode: 'ccr');

      test('the bailout keeps its switch, to a cylinder of its own', () {
        final result = _gasSwitches(ccrDive, [
          {...tank(18.0, 45.0), 'role': TankRole.diluent.name},
          {...tank(100.0), 'role': TankRole.oxygenSupply.name},
        ]);

        expect(result.gasSwitches, [
          {'timestamp': 1800, 'depth': 40.0, 'tankIndex': 2},
        ]);
        expect(result.tanks, hasLength(3));
        expect(result.tanks[2]['gasMix'], const GasMix(o2: 18.0, he: 45.0));
      });

      test('the diluent lands on the diluent cylinder, not on an earlier '
          'bailout transmitter', () {
        final result = _gasSwitches(ccrDive, [
          {...tank(18.0, 45.0), 'role': TankRole.bailout.name},
          {...tank(18.0, 45.0), 'role': TankRole.diluent.name},
        ]);

        // The loop starts on the diluent cylinder (1) and bails out to the
        // listed bailout transmitter (0).
        expect(result.gasSwitches, [
          {'timestamp': 1800, 'depth': 40.0, 'tankIndex': 0},
        ]);
        expect(result.tanks, hasLength(2));
      });

      test('without a diluent tag the mix alone decides', () {
        final result = _gasSwitches(
          _dive(
            [
              pigeon.GasMix(index: 0, o2Percent: 18.0, hePercent: 45.0),
              pigeon.GasMix(index: 1, o2Percent: 21.0, hePercent: 0.0),
            ],
            [_sample(0, 0.0, 0), _sample(1800, 40.0, 1)],
            diveMode: 'ccr',
          ),
          [
            {...tank(18.0, 45.0), 'role': TankRole.diluent.name},
          ],
        );

        expect(result.gasSwitches, [
          {'timestamp': 1800, 'depth': 40.0, 'tankIndex': 1},
        ]);
        expect(result.tanks, hasLength(2));
      });
    });

    test('samples without a usable gas index neither switch nor reset '
        'the baseline', () {
      final result = _gasSwitches(
        _dive(mixes, [
          _sample(0, 0.0, 0),
          _sample(600, 30.0, null),
          _sample(700, 30.0, 9),
          _sample(800, 30.0, 0),
          _sample(1800, 21.0, 1),
        ]),
        [tank(21.0, 35.0), tank(50.0)],
      );

      expect(result.gasSwitches, [
        {'timestamp': 1800, 'depth': 21.0, 'tankIndex': 1},
      ]);
    });
  });
}

ParsedGasSwitches _gasSwitches(
  pigeon.ParsedDive parsed,
  List<Map<String, dynamic>> tanks,
) => ParsedDiveProfileMapper.gasSwitches(parsed, tanks, profile: const []);

pigeon.ProfileSample _sample(int time, double depth, int? gas) =>
    pigeon.ProfileSample(
      timeSeconds: time,
      depthMeters: depth,
      gasMixIndex: gas,
    );

pigeon.ParsedDive _dive(
  List<pigeon.GasMix> gasMixes,
  List<pigeon.ProfileSample> samples, {
  String? diveMode,
}) => pigeon.ParsedDive(
  fingerprint: 'fp',
  dateTimeYear: 2026,
  dateTimeMonth: 3,
  dateTimeDay: 11,
  dateTimeHour: 9,
  dateTimeMinute: 0,
  dateTimeSecond: 0,
  maxDepthMeters: 60.0,
  avgDepthMeters: 30.0,
  durationSeconds: 2700,
  samples: samples,
  tanks: [],
  gasMixes: gasMixes,
  events: [],
  diveMode: diveMode,
);
