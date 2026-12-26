import 'package:flutter_test/flutter_test.dart';
import 'package:libdivecomputer_plugin/libdivecomputer_plugin.dart' as pigeon;
import 'package:submersion/features/dive_log/data/services/removed_cylinders.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/universal_import/data/services/imported_tank_pressure_clean_up.dart';
import 'package:submersion/features/universal_import/data/services/shearwater_db_reader.dart';
import 'package:submersion/features/universal_import/data/services/shearwater_dive_mapper.dart';

/// Issue #6188: a Shearwater Cloud dive whose cylinder the export's metadata
/// does not list as switched on, or lists without pressures, lost its start
/// and end pressure although the computer logged them.
void main() {
  Map<String, dynamic> row(
    int index, {
    required bool? isOn,
    String start = '',
    String end = '',
    int o2 = 32,
  }) => {
    'StartPressurePSI': start,
    'EndPressurePSI': end,
    'GasProfile': {'O2Percent': o2, 'HePercent': 0},
    'DiveTransmitter': isOn == null
        ? null
        : {'TankIndex': index, 'IsOn': isOn, 'Name': 'T${index + 1}'},
  };

  ShearwaterRawDive rawDive(List<Map<String, dynamic>>? rows) =>
      ShearwaterRawDive(
        diveId: 'd',
        tankProfileData: rows == null ? null : {'TankData': rows},
      );

  /// A 20 m dive surfacing at 1200 s, each transmitter in [tanks] falling
  /// from its start to its end pressure.
  pigeon.ParsedDive parsed(
    List<({double start, double end, int? serial})> tanks,
  ) => pigeon.ParsedDive(
    fingerprint: 'fp',
    dateTimeYear: 2026,
    dateTimeMonth: 6,
    dateTimeDay: 15,
    dateTimeHour: 10,
    dateTimeMinute: 0,
    dateTimeSecond: 0,
    maxDepthMeters: 20,
    avgDepthMeters: 15,
    durationSeconds: 1200,
    diveMode: 'open_circuit',
    samples: [
      for (var t = 0; t <= 1200; t += 60)
        pigeon.ProfileSample(
          timeSeconds: t,
          depthMeters: 20,
          gasMixIndex: 0,
          tankPressuresBar: [
            for (final tank in tanks)
              tank.start - (tank.start - tank.end) * t / 1200,
          ],
        ),
    ],
    tanks: [
      for (final (i, tank) in tanks.indexed)
        pigeon.TankInfo(
          index: i,
          gasMixIndex: -1,
          startPressureBar: tank.start,
          endPressureBar: tank.end,
          transmitterSerial: tank.serial,
        ),
    ],
    gasMixes: [pigeon.GasMix(index: 0, o2Percent: 32, hePercent: 0)],
    events: [],
  );

  List<Map<String, dynamic>> tanksOf(Map<String, dynamic> dive) =>
      dive['tanks'] as List<Map<String, dynamic>>;

  /// The dive as the .db import writes it: export merged with the raw log,
  /// then the clean-up every file import applies.
  Map<String, dynamic> imported(
    List<Map<String, dynamic>>? rows,
    pigeon.ParsedDive log,
  ) => importedDiveTankPressures(
    ShearwaterDiveMapper.mergeWithParsedDive(
      ShearwaterDiveMapper.mapDiveMetadata(rawDive(rows)),
      log,
    ),
    trimAtSurfacing: true,
  );

  Set<Object?> readingPositions(Map<String, dynamic> dive) => {
    for (final p in dive['profile'] as List<Map<String, dynamic>>)
      for (final r in (p['allTankPressures'] as List? ?? const []))
        (r as Map)['tankIndex'],
  };

  group('mapTanks', () {
    test('keeps a cylinder with pressures whose transmitter is off', () {
      final tanks = ShearwaterDiveMapper.mapTanks(
        rawDive([row(0, isOn: false, start: '2900', end: '1000')]),
      );

      expect(tanks.single['startPressure'], closeTo(199.9, 0.1));
      expect(tanks.single['endPressure'], closeTo(68.9, 0.1));
    });

    test('keeps a cylinder with pressures and no transmitter', () {
      final tanks = ShearwaterDiveMapper.mapTanks(
        rawDive([row(0, isOn: null, start: '2900', end: '1000')]),
      );

      expect(tanks.single['startPressure'], closeTo(199.9, 0.1));
      expect(tanks.single['name'], '');
    });

    test('leaves out an unused slot, blank or zero', () {
      final tanks = ShearwaterDiveMapper.mapTanks(
        rawDive([
          row(0, isOn: false),
          row(1, isOn: false, start: '0', end: '0'),
          row(2, isOn: null),
        ]),
      );

      expect(tanks, isEmpty);
    });
  });

  /// Each cylinder's last reading, by its name in the export.
  Map<Object?, double> lastReadings(Map<String, dynamic> dive) => {
    for (final r
        in (dive['profile'] as List<Map<String, dynamic>>)
                .last['allTankPressures']
            as List<Map<String, dynamic>>)
      tanksOf(dive)[r['tankIndex'] as int]['name']: r['pressure'] as double,
  };

  group('a slot marked as off that the computer logged', () {
    for (final (name, serials) in [
      ('with serials', [111, 222]),
      ('without serials', [null, null]),
    ]) {
      test('keeps its own serial and curve beside an equal fill, $name', () {
        final dive = imported(
          [
            row(0, isOn: false, start: '2900', end: '1015'),
            row(1, isOn: true, start: '2900', end: '1160'),
          ],
          parsed([
            (start: 200, end: 70, serial: serials[0]),
            (start: 200, end: 80, serial: serials[1]),
          ]),
        );

        expect(
          {for (final t in tanksOf(dive)) t['name']: t['transmitterSerial']},
          {'T1': serials[0]?.toString(), 'T2': serials[1]?.toString()},
        );
        expect(lastReadings(dive), {'T1': 70.0, 'T2': 80.0});
      });
    }
  });

  test('cylinders older imports left out are marked, listed ones are not', () {
    final dive = imported(
      [
        row(0, isOn: false, start: '2900', end: '2000'),
        row(1, isOn: true, start: '2611', end: '1160'),
        row(2, isOn: true, start: '2176', end: '1160'),
      ],
      parsed([
        (start: 180, end: 80, serial: 222),
        (start: 150, end: 80, serial: 333),
      ]),
    );
    final rawOnly = imported(null, parsed([(start: 200, end: 70, serial: 1)]));

    expect(
      {for (final t in tanksOf(dive)) t['name']: t[droppedByOlderImportsKey]},
      {'T1': true, 'T2': null, 'T3': null},
    );
    expect(tanksOf(rawOnly).single[droppedByOlderImportsKey], isTrue);
  });

  group('cylinders only the raw log knows', () {
    for (final (name, rows) in [
      ('has no tank data', null),
      ('lists every transmitter as off', [row(0, isOn: false)]),
    ]) {
      test('are added when the export $name', () {
        final dive = imported(
          rows,
          parsed([(start: 200, end: 70, serial: 111)]),
        );

        final tank = tanksOf(dive).single;
        expect(tank['startPressure'], closeTo(200, 0.1));
        expect(tank['endPressure'], closeTo(70, 0.1));
        expect(tank['gasMix'], const GasMix(o2: 32, he: 0));
        expect(tank['transmitterSerial'], '111');
        expect(readingPositions(dive), {0});
      });
    }

    test('are added without a transmitter serial', () {
      final dive = imported(
        null,
        parsed([(start: 200, end: 70, serial: null)]),
      );

      expect(tanksOf(dive).single['startPressure'], closeTo(200, 0.1));
      expect(readingPositions(dive), {0});
    });

    test('are added beside the listed one, each with its readings', () {
      final dive = imported(
        [row(0, isOn: false), row(1, isOn: true, start: '2611', end: '1160')],
        parsed([
          (start: 210, end: 90, serial: 111),
          (start: 180, end: 80, serial: 222),
        ]),
      );

      expect(tanksOf(dive).map((t) => t['transmitterSerial']), ['111', '222']);
      expect(tanksOf(dive)[0]['startPressure'], closeTo(210, 0.1));
      final first =
          (dive['profile'] as List<Map<String, dynamic>>)
                  .first['allTankPressures']
              as List<Map<String, dynamic>>;
      expect(
        {for (final r in first) r['tankIndex']: r['pressure']},
        {0: 210.0, 1: 180.0},
      );
    });

    test('are not added while a listed cylinder may be the same one', () {
      final dive = imported([
        row(0, isOn: true),
      ], parsed([(start: 200, end: 70, serial: 111)]));

      expect(tanksOf(dive), hasLength(1));
    });
  });

  group('a slot with typed pressures and its transmitter off', () {
    for (final (name, serials) in [
      ('with serials', [111, 222]),
      ('without serials', [null, null]),
    ]) {
      test('takes no readings from the cylinders that logged, $name', () {
        final dive = imported(
          [
            row(0, isOn: false, start: '2900', end: '2000'),
            row(1, isOn: true, start: '2900', end: '1015'),
            row(2, isOn: true, start: '2900', end: '1160'),
          ],
          parsed([
            (start: 200, end: 70, serial: serials[0]),
            (start: 200, end: 80, serial: serials[1]),
          ]),
        );

        final tanks = tanksOf(dive);
        expect(tanks.map((t) => t['name']), ['T2', 'T3', 'T1']);
        expect(tanks.map((t) => t['transmitterSerial']), [
          for (final s in serials) s?.toString(),
          null,
        ]);
        final last =
            (dive['profile'] as List<Map<String, dynamic>>)
                    .last['allTankPressures']
                as List<Map<String, dynamic>>;
        expect(
          {for (final r in last) r['tankIndex']: r['pressure']},
          {0: 70.0, 1: 80.0},
        );
      });
    }

    test('takes no serial or curve from a cylinder that is on but listed '
        'without pressures', () {
      final dive = imported([
        row(0, isOn: false, start: '2900', end: '2000'),
        row(1, isOn: true),
      ], parsed([(start: 200, end: 70, serial: 222)]));

      final typed = tanksOf(dive).singleWhere((t) => t['name'] == 'T1');
      final logged = tanksOf(dive).singleWhere((t) => t['name'] == 'T2');
      expect(typed['transmitterSerial'], isNull);
      expect(typed['endPressure'], closeTo(137.9, 0.1));
      expect(logged['startPressure'], closeTo(200, 0.1));
      expect(logged['endPressure'], closeTo(70, 0.1));
      expect(lastReadings(dive), {'T2': 70.0});
    });

    test('takes no curve that nothing places on a listed cylinder', () {
      // T1 never read, so T4's readings move; T3's then have no place.
      final dive = imported(
        [
          row(0, isOn: true),
          row(1, isOn: false, start: '2900', end: '2000'),
          row(2, isOn: true),
          row(3, isOn: true, start: '2176', end: '1160'),
        ],
        parsed([
          (start: 200, end: 70, serial: 333),
          (start: 150, end: 80, serial: 444),
        ]),
      );

      expect(lastReadings(dive), {'T4': 80.0});
    });
  });

  test('a listed cylinder without pressures takes them from its readings', () {
    final dive = imported([
      row(0, isOn: true),
    ], parsed([(start: 200, end: 70, serial: 111)]));

    expect(tanksOf(dive).single['startPressure'], closeTo(200, 0.1));
    expect(tanksOf(dive).single['endPressure'], closeTo(70, 0.1));
    expect(tanksOf(dive).single['name'], 'T1');
  });
}
