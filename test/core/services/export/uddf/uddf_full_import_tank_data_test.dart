import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:submersion/core/services/export/uddf/uddf_full_import_service.dart';
import 'package:submersion/core/services/export/uddf/uddf_tank_ref_router.dart';
import 'package:submersion/features/dive_log/data/services/removed_cylinders.dart';
import 'package:submersion/features/universal_import/data/services/imported_tank_pressure_clean_up.dart';

/// Tank-data cases the wider suite in uddf_full_import_service_test.dart does
/// not reach: Shearwater's positional T1/T2 pressure refs across several
/// waypoints, and the working pressure unit.
void main() {
  Future<Map<String, dynamic>> importOne(String content) async {
    final result = await UddfFullImportService().importAllDataFromUddf(content);
    expect(result.dives, hasLength(1));
    return result.dives.single;
  }

  test(
    'maps T1/T2 refs to tanks by order when tankdata entries omit ids',
    () async {
      final dive = await importOne('''
<uddf version="3.2.3">
  <profiledata>
    <repetitiongroup>
      <dive id="dive-1">
        <informationbeforedive>
          <datetime>2025-09-01T14:18:24Z</datetime>
          <divenumber>235</divenumber>
        </informationbeforedive>
        <tankdata>
          <tankpressurebegin>20049962</tankpressurebegin>
          <tankpressureend>12879411</tankpressureend>
        </tankdata>
        <tankdata>
          <tankpressurebegin>21952916</tankpressurebegin>
          <tankpressureend>14244574</tankpressureend>
        </tankdata>
        <samples>
          <waypoint>
            <depth>1</depth>
            <divetime>0</divetime>
            <tankpressure ref="T1">20049962</tankpressure>
            <tankpressure ref="T2">21952916</tankpressure>
          </waypoint>
          <waypoint>
            <depth>3</depth>
            <divetime>10</divetime>
            <tankpressure ref="T1">19939646</tankpressure>
            <tankpressure ref="T2">21939126</tankpressure>
          </waypoint>
        </samples>
      </dive>
    </repetitiongroup>
  </profiledata>
</uddf>
''');

      final tanks = dive['tanks'] as List<Map<String, dynamic>>;
      final profile = dive['profile'] as List<Map<String, dynamic>>;

      expect(tanks, hasLength(2));
      expect(tanks[0]['uddfTankId'], isNull);
      expect(tanks[1]['uddfTankId'], isNull);

      final firstPointPressures =
          profile.first['allTankPressures'] as List<Map<String, dynamic>>;
      final secondPointPressures =
          profile.last['allTankPressures'] as List<Map<String, dynamic>>;

      expect(firstPointPressures, hasLength(2));
      expect(firstPointPressures[0]['tankIndex'], 0);
      expect(firstPointPressures[1]['tankIndex'], 1);
      expect(firstPointPressures[0]['pressure'], closeTo(200.5, 0.1));
      expect(firstPointPressures[1]['pressure'], closeTo(219.5, 0.1));

      expect(secondPointPressures, hasLength(2));
      expect(secondPointPressures[0]['tankIndex'], 0);
      expect(secondPointPressures[1]['tankIndex'], 1);
    },
  );

  test('parses tankworkingpressure from Pascal to bar', () async {
    // 20684300 Pa = 206.843 bar (3000 psi)
    final dive = await importOne('''
<uddf version="3.2.3">
  <profiledata>
    <repetitiongroup>
      <dive id="dive-1">
        <informationbeforedive>
          <datetime>2026-01-15T09:00:00Z</datetime>
          <divenumber>100</divenumber>
        </informationbeforedive>
        <tankdata id="tank-1">
          <tankvolume>11.1</tankvolume>
          <tankworkingpressure>20684300</tankworkingpressure>
          <tankpressurebegin>20684300</tankpressurebegin>
          <tankpressureend>5000000</tankpressureend>
        </tankdata>
        <samples>
          <waypoint>
            <depth>1</depth>
            <divetime>0</divetime>
          </waypoint>
        </samples>
      </dive>
    </repetitiongroup>
  </profiledata>
</uddf>
''');

    final tanks = dive['tanks'] as List<Map<String, dynamic>>;
    expect(tanks, hasLength(1));
    expect(tanks[0]['workingPressure'] as double, closeTo(206.843, 0.001));
    expect(tanks[0]['volume'] as double, closeTo(11.1, 0.01));
  });

  group('Shearwater Cloud slot refs (issue #4347)', () {
    // Six bare tankdata as Shearwater Cloud writes them: T2 and T3 carry
    // pressures, the rest are 0/0 placeholders the importer drops. T3's first
    // sample arrives before T2's, which first-seen routing would swap.
    const sidemount = '''
<uddf version="3.2.3">
  <profiledata>
    <repetitiongroup>
      <dive id="dive-1">
        <informationbeforedive>
          <datetime>2025-09-01T14:18:24Z</datetime>
        </informationbeforedive>
        <tankdata>
          <tankpressurebegin>0</tankpressurebegin>
          <tankpressureend>0</tankpressureend>
        </tankdata>
        <tankdata>
          <tankpressurebegin>20049962</tankpressurebegin>
          <tankpressureend>12879411</tankpressureend>
        </tankdata>
        <tankdata>
          <tankpressurebegin>21952916</tankpressurebegin>
          <tankpressureend>14244574</tankpressureend>
        </tankdata>
        <tankdata>
          <tankpressurebegin>0</tankpressurebegin>
          <tankpressureend>0</tankpressureend>
        </tankdata>
        <tankdata>
          <tankpressurebegin>0</tankpressurebegin>
          <tankpressureend>0</tankpressureend>
        </tankdata>
        <tankdata>
          <tankpressurebegin>0</tankpressurebegin>
          <tankpressureend>0</tankpressureend>
        </tankdata>
        <samples>
          <waypoint>
            <depth>1</depth>
            <divetime>0</divetime>
            <tankpressure ref="T3">21952916</tankpressure>
          </waypoint>
          <waypoint>
            <depth>3</depth>
            <divetime>10</divetime>
            <tankpressure ref="T2">20049962</tankpressure>
            <tankpressure ref="T3">21939126</tankpressure>
          </waypoint>
        </samples>
      </dive>
    </repetitiongroup>
  </profiledata>
</uddf>
''';

    test('a later transmitter reporting first keeps each pressure series on '
        'its own cylinder', () async {
      final dive = await importOne(sidemount);
      final profile = dive['profile'] as List<Map<String, dynamic>>;

      final first =
          profile.first['allTankPressures'] as List<Map<String, dynamic>>;
      final second =
          profile.last['allTankPressures'] as List<Map<String, dynamic>>;

      // Cylinder 0 begins at 200.5 bar (T2), cylinder 1 at 219.5 (T3).
      expect(first.single['tankIndex'], 1);
      expect(second.map((p) => p['tankIndex']), [0, 1]);
    });

    test('Shearwater refs record the slot on each parsed cylinder', () async {
      final dive = await importOne(sidemount);
      final tanks = dive['tanks'] as List<Map<String, dynamic>>;

      expect(tanks.map((t) => t[kUddfSourceSlotKey]), [2, 3]);
    });

    test('a transmitter whose first sample is the no-reading value keeps '
        'its series on its own cylinder (#5500)', () async {
      // Shearwater Cloud writes a transmitter's "no reading" (4095 units of
      // 2 psi, 564.5 bar) as T3's first sample, before T2 reports at all.
      // Routed by order at that sample, T3 took cylinder 0 and T2 cylinder
      // 1, and every switch found from the pressures came out reversed.
      final dive = await importOne(
        sidemount
            .replaceFirst(
              '<tankpressure ref="T3">21952916</tankpressure>\n'
                  '          </waypoint>',
              '<tankpressure ref="T3">56454292</tankpressure>\n'
                  '          </waypoint>',
            )
            .replaceFirst(
              '<tankpressure ref="T3">21939126</tankpressure>',
              '<tankpressure ref="T3">21952916</tankpressure>',
            ),
      );
      final profile = dive['profile'] as List<Map<String, dynamic>>;
      final tanks = dive['tanks'] as List<Map<String, dynamic>>;

      final first =
          profile.first['allTankPressures'] as List<Map<String, dynamic>>;
      final second =
          profile.last['allTankPressures'] as List<Map<String, dynamic>>;
      expect(first.single['tankIndex'], 1);
      expect(second.map((p) => p['tankIndex']), [0, 1]);
      expect(tanks.map((t) => t[kUddfSourceSlotKey]), [2, 3]);
    });

    test('the Petrel 3 Cloud export records slots 1 and 2', () async {
      final content = File(
        p.join('test', 'dives', '006_ccr_petrel3_shearwater-cloud-export.uddf'),
      ).readAsStringSync();
      final result = await UddfFullImportService().importAllDataFromUddf(
        content,
      );
      final tanks = result.dives.first['tanks'] as List<Map<String, dynamic>>;

      expect(tanks.map((t) => t[kUddfSourceSlotKey]), [1, 2]);
    });
  });

  group('cylinders whose header pressures are unusable (issue #6188)', () {
    /// Six bare tankdata as Shearwater Cloud writes them, [headers] first
    /// and 0/0 placeholders after, with one waypoint per entry of [samples].
    String cloudDive({
      required List<(int, int)> headers,
      required List<Map<String, int>> samples,
    }) {
      final slots = [
        ...headers,
        for (var i = headers.length; i < 6; i++) (0, 0),
      ];
      return '''
<uddf version="3.2.3">
  <profiledata>
    <repetitiongroup>
      <dive id="dive-1">
        <informationbeforedive>
          <datetime>2026-09-01T14:18:24Z</datetime>
        </informationbeforedive>
        ${[for (final (begin, end) in slots) '<tankdata><tankpressurebegin>$begin</tankpressurebegin><tankpressureend>$end</tankpressureend></tankdata>'].join('\n')}
        <samples>
          ${[
        for (final (i, refs) in samples.indexed) '<waypoint><depth>10</depth><divetime>${i * 60}</divetime>${[for (final r in refs.entries) '<tankpressure ref="${r.key}">${r.value}</tankpressure>'].join()}</waypoint>',
      ].join('\n')}
        </samples>
      </dive>
    </repetitiongroup>
  </profiledata>
</uddf>
''';
    }

    /// The dive as the file import writes it, clean-up included.
    Future<Map<String, dynamic>> importCleaned(String content) async =>
        importedDiveTankPressures(
          await importOne(content),
          trimAtSurfacing: true,
        );

    List<Map<String, dynamic>> tanksOf(Map<String, dynamic> dive) =>
        (dive['tanks'] as List? ?? const []).cast<Map<String, dynamic>>();

    const drain = [
      {'T1': 20000000},
      {'T1': 15000000},
      {'T1': 7000000},
    ];

    for (final (name, header) in [
      ('both zero', (0, 0)),
      ('a zero begin', (0, 7000000)),
      ('a zero end', (20000000, 0)),
    ]) {
      test('$name: start and end come from the samples', () async {
        final dive = await importCleaned(
          cloudDive(headers: [header], samples: drain),
        );

        final tank = tanksOf(dive).single;
        expect(tank['startPressure'], closeTo(200, 1e-6));
        expect(tank['endPressure'], closeTo(70, 1e-6));
        expect(tank[kUddfSourceSlotKey], 1);
        final profile = dive['profile'] as List<Map<String, dynamic>>;
        expect(
          profile.map((p) => (p['allTankPressures'] as List).single),
          everyElement(containsPair('tankIndex', 0)),
        );
      });
    }

    test('a begin below the end keeps the cylinder', () async {
      final dive = await importCleaned(
        cloudDive(headers: [(6900000, 7000000)], samples: drain),
      );

      expect(tanksOf(dive), hasLength(1));
      expect(tanksOf(dive).single['endPressure'], closeTo(70, 1e-6));
    });

    for (final (name, header) in [
      ('a begin below the end', (5000000, 7000000)),
      ('an end above the begin', (5000000, 20000000)),
      ('a begin no cylinder starts at', (800000, 7000000)),
    ]) {
      test('$name gives way to the readings', () async {
        final tank = tanksOf(
          await importCleaned(cloudDive(headers: [header], samples: drain)),
        ).single;

        expect(tank['startPressure'], closeTo(200, 1e-6));
        expect(tank['endPressure'], closeTo(70, 1e-6));
        expect(tank[kUddfSourceSlotKey], 1);
      });
    }

    test('a start read from the samples is not one the file reports', () async {
      final parsed = await importOne(
        cloudDive(headers: [(0, 0)], samples: drain),
      );

      expect(tanksOf(parsed).single['startPressure'], isNull);
      expect(tanksOf(parsed).single['endPressure'], isNull);
    });

    test('the cylinder kept is the one the slot names', () async {
      final dive = await importCleaned(
        cloudDive(
          headers: [(0, 0), (18000000, 8000000)],
          samples: [
            {'T1': 20000000, 'T2': 18000000},
            {'T1': 7000000, 'T2': 8000000},
          ],
        ),
      );

      final tanks = tanksOf(dive);
      expect(tanks.map((t) => t[kUddfSourceSlotKey]), [1, 2]);
      expect(tanks[0]['startPressure'], closeTo(200, 1e-6));
      expect(tanks[0]['endPressure'], closeTo(70, 1e-6));
      expect(tanks[1]['startPressure'], closeTo(180, 1e-6));
      expect(tanks[1]['endPressure'], closeTo(80, 1e-6));
    });

    for (final (name, t2Header) in [
      ('beside a usable header', (20000000, 8000000)),
      ('with both headers zero', (0, 0)),
    ]) {
      test('two equal fills keep their own curves when the second slot '
          'reports first, $name', () async {
        final dive = await importCleaned(
          cloudDive(
            headers: [(0, 0), t2Header],
            samples: [
              {'T2': 20000000},
              {'T1': 20000000, 'T2': 19000000},
              {'T1': 7000000, 'T2': 8000000},
            ],
          ),
        );

        expect(tanksOf(dive).map((t) => t[kUddfSourceSlotKey]), [1, 2]);
        expect(tanksOf(dive)[0]['endPressure'], closeTo(70, 1e-6));
        expect(tanksOf(dive)[1]['endPressure'], closeTo(80, 1e-6));
        final last = (dive['profile'] as List<Map<String, dynamic>>).last;
        expect(
          {
            for (final r in last['allTankPressures'] as List)
              (r as Map)['tankIndex']: r['pressure'],
          },
          {0: 70.0, 1: 80.0},
        );
      });
    }

    test('two equal fills keep their own curves when the kept slot reports '
        'first', () async {
      final dive = await importCleaned(
        cloudDive(
          headers: [(20000000, 7000000), (0, 0)],
          samples: [
            {'T2': 20000000},
            {'T1': 20000000, 'T2': 19000000},
            {'T1': 7000000, 'T2': 8000000},
          ],
        ),
      );

      expect(tanksOf(dive).map((t) => t[kUddfSourceSlotKey]), [1, 2]);
      expect(tanksOf(dive)[0]['endPressure'], closeTo(70, 1e-6));
      expect(tanksOf(dive)[1]['endPressure'], closeTo(80, 1e-6));
    });

    test('a kept cylinder is marked as one older imports dropped', () async {
      final parsed = await importOne(
        cloudDive(
          headers: [(0, 0), (18000000, 8000000)],
          samples: [
            {'T1': 20000000, 'T2': 18000000},
            {'T1': 7000000, 'T2': 8000000},
          ],
        ),
      );

      expect(tanksOf(parsed).map((t) => t[droppedByOlderImportsKey]), [
        true,
        null,
      ]);
    });

    test('a slot that never read a cylinder adds none', () async {
      final dive = await importCleaned(
        cloudDive(
          headers: [(20000000, 7000000)],
          samples: [
            {'T1': 20000000, 'T2': 0, 'T3': 56454292, 'T4': 200000},
            {'T1': 7000000, 'T2': 0, 'T3': 56454292, 'T4': 200000},
          ],
        ),
      );

      expect(tanksOf(dive), hasLength(1));
    });
  });
}
