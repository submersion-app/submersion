import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/nav_track/data/services/parsers/seacraft_enc_settings_parser.dart';

Uint8List _t(String text) => Uint8List.fromList(latin1.encode(text));

const _full =
    '@@@1790000000 - MODE:M-P\r\n'
    '\r\n'
    'CALIB:  12d, 95.0%, 48.0uT\r\n'
    'DECL=+2.5\r\n'
    'DEV=+0.0\r\n'
    'LOG:  EXT, 1550 pp100m\r\n'
    'INST.ANGLE=-30.0\r\n'
    '\r\n'
    'Target:\r\n'
    'SEL 1\r\n'
    '\r\n'
    'PLAN:\r\n'
    '@Reef_Tour\r\n'
    '#3\r\n'
    '\$47.0000000 8.0000000 0\r\n'
    '50 20 0 Buoy\r\n'
    '120 -40 0 Old Wreck\r\n'
    '200 10 0\r\n'
    '##END\r\n';

void main() {
  group('the plan in a .T file (#5921)', () {
    test('reads the upload time', () {
      final settings = readSeacraftEncSettings(_t(_full));
      expect(
        settings.planLoadedAt,
        DateTime.fromMillisecondsSinceEpoch(1790000000 * 1000, isUtc: true),
      );
    });

    test('reads the name, start point and waypoints north first', () {
      final plan = readSeacraftEncSettings(_t(_full)).plan!;
      expect(plan.name, 'Reef_Tour');
      expect(plan.origin!.latitude, 47);
      expect(plan.origin!.longitude, 8);
      expect(plan.waypoints, hasLength(3));
      expect(plan.waypoints.map((w) => w.number), [1, 2, 3]);
      expect(plan.waypoints[0].north, 50);
      expect(plan.waypoints[0].east, 20);
      expect(plan.waypoints[0].z, 0);
      expect(plan.waypoints[0].name, 'Buoy');
      expect(plan.waypoints[1].east, -40);
      expect(plan.waypoints[1].name, 'Old Wreck');
      expect(plan.waypoints[2].name, isNull);
    });

    test(
      'reads plan and waypoint names the console wrote as UTF-8 (#6035)',
      () {
        final bytes = Uint8List.fromList(
          utf8.encode(
            'PLAN:\r\n'
            '@Mühle_Plan_1\r\n'
            '#1\r\n'
            '\$47.0000000 8.0000000 0\r\n'
            '50 20 0 Brücke\r\n'
            '##END\r\n',
          ),
        );
        final plan = readSeacraftEncSettings(bytes).plan!;
        expect(plan.name, 'Mühle_Plan_1');
        expect(plan.waypoints.single.name, 'Brücke');
      },
    );

    test('still reads a .T file written as Latin-1 (#6035)', () {
      final plan = readSeacraftEncSettings(
        _t('PLAN:\r\n@Mühle\r\n#0\r\n##END\r\n'),
      ).plan!;
      expect(plan.name, 'Mühle');
    });

    test('names the selected target, 1-based', () {
      final settings = readSeacraftEncSettings(_t(_full));
      expect(settings.selectedWaypoint, 1);
    });

    test('selects no waypoint for SEL 0 or one past the last', () {
      expect(
        readSeacraftEncSettings(
          _t(_full.replaceFirst('SEL 1', 'SEL 0')),
        ).selectedWaypoint,
        isNull,
      );
      expect(
        readSeacraftEncSettings(
          _t(_full.replaceFirst('SEL 1', 'SEL 9')),
        ).selectedWaypoint,
        isNull,
      );
    });

    test('drops a waypoint too far from the start to be projected', () {
      // 160 digits square past what a double holds, so the distance and
      // the map's projection would turn into NaN; 150 km is no scooter dive.
      final plan = readSeacraftEncSettings(
        _t(
          _full.replaceFirst(
            '##END',
            '${'9' * 160} 0 0 Damaged\r\n0 150000 0 Far\r\n##END',
          ),
        ),
      ).plan!;
      expect(plan.waypoints.map((w) => w.name), ['Buoy', 'Old Wreck', null]);
    });

    test('keeps the console\'s numbers when a waypoint is dropped', () {
      // SEL counts every waypoint line of the plan, so a dropped waypoint
      // must not move the ones after it up a number.
      String withFarSecond(String sel) => _full
          .replaceFirst('120 -40 0 Old Wreck', '0 150000 0 Far')
          .replaceFirst('SEL 1', sel);
      final settings = readSeacraftEncSettings(_t(withFarSecond('SEL 3')));
      expect(settings.plan!.waypoints.map((w) => w.number), [1, 3]);
      expect(settings.selectedWaypoint, 3);
      expect(
        readSeacraftEncSettings(_t(withFarSecond('SEL 2'))).selectedWaypoint,
        isNull,
      );
    });

    test('counts a plan line it cannot read as a waypoint', () {
      final plan = readSeacraftEncSettings(
        _t(_full.replaceFirst('120 -40 0 Old Wreck', 'garbled')),
      ).plan!;
      expect(plan.waypoints.map((w) => w.number), [1, 3]);
      expect(plan.waypoints.map((w) => w.name), ['Buoy', null]);
    });

    test('trusts the waypoint lines over the count', () {
      final plan = readSeacraftEncSettings(
        _t(_full.replaceFirst('#3', '#5')),
      ).plan!;
      expect(plan.waypoints, hasLength(3));
    });

    test(
      'keeps the plan but no origin when the start point is implausible',
      () {
        final plan = readSeacraftEncSettings(
          _t(_full.replaceFirst('\$47.0000000 8.0000000 0', '\$0 0 0')),
        ).plan!;
        expect(plan.origin, isNull);
        expect(plan.waypoints, hasLength(3));
      },
    );

    test('has no plan and no upload time on an old recording', () {
      final settings = readSeacraftEncSettings(
        _t('MODE:D-P\n\nCALIB:   3\', 95.0%, 49.6uT\nSEL 0\n\nPLAN:\n'),
      );
      expect(settings.plan, isNull);
      expect(settings.planLoadedAt, isNull);
      expect(settings.values['MODE'], 'D-P');
    });

    test('still reads the settings and the plan origin as before', () {
      final settings = readSeacraftEncSettings(_t(_full));
      expect(settings.values['CALIB'], '12d, 95.0%, 48.0uT');
      expect(settings.values['LOG'], 'EXT, 1550 pp100m');
      expect(settings.planOrigin!.latitude, 47);
    });

    test('ignores an upload time past what a date can hold', () {
      final settings = readSeacraftEncSettings(
        _t(_full.replaceFirst('@@@1790000000', '@@@99999999999999')),
      );
      expect(settings.planLoadedAt, isNull);
      expect(settings.values['MODE'], 'M-P');
    });

    test('takes the first plausible start point, as the anchor always did', () {
      final settings = readSeacraftEncSettings(
        _t(
          _full.replaceFirst(
            '\$47.0000000 8.0000000 0\r\n',
            '\$0 0 0\r\n\$47.0000000 8.0000000 0\r\n',
          ),
        ),
      );
      expect(settings.planOrigin!.latitude, 47);
    });

    test('still finds a start point after the end of the plan', () {
      final settings = readSeacraftEncSettings(
        _t('PLAN:\r\n##END\r\n\$47.5 8.5 0\r\n'),
      );
      expect(settings.planOrigin!.latitude, 47.5);
    });
  });
}
