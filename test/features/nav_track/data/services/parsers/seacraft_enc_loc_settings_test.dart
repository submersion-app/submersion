import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/nav_track/data/services/parsers/seacraft_enc_loc_parser.dart';
import 'package:submersion/features/nav_track/data/services/parsers/seacraft_enc_settings_parser.dart';

import 'seacraft_enc_fixtures.dart';

void main() {
  group('readSeacraftEncLoc', () {
    test('reads time and position of each fix', () {
      final fixes = readSeacraftEncLoc(
        encLoc([
          (utcSeconds: 1700000000, lat: 12.5, lon: -45.25),
          (utcSeconds: 1700000015, lat: 12.5, lon: -45.0),
        ]),
      );
      expect(fixes, hasLength(2));
      expect(fixes.first.utcSeconds, 1700000000);
      expect(fixes.first.position.latitude, 12.5);
      expect(fixes.first.position.longitude, -45.25);
    });

    test('skips fixes outside the globe or at 0/0', () {
      final fixes = readSeacraftEncLoc(
        encLoc([
          (utcSeconds: 1, lat: 91, lon: 0),
          (utcSeconds: 2, lat: 0, lon: 181),
          (utcSeconds: 3, lat: 0, lon: 0),
          (utcSeconds: 4, lat: double.nan, lon: 3),
          (utcSeconds: 5, lat: 10, lon: 20),
        ]),
      );
      expect(fixes.map((f) => f.utcSeconds), [5]);
    });

    test('ignores a trailing partial record', () {
      final bytes = encLoc([(utcSeconds: 1, lat: 10, lon: 20)]);
      final padded = Uint8List.fromList([...bytes, 1, 2, 3]);
      expect(readSeacraftEncLoc(padded), hasLength(1));
    });
  });

  group('readSeacraftEncSettings', () {
    test('reads the settings under their own names', () {
      final settings = readSeacraftEncSettings(
        latin1.encode(encSettings(planLat: 10.25, planLon: -20.5)),
      );
      expect(settings.values, {
        'MODE': 'M-P',
        'CALIB': '15d, 94.7%, 45.9uT',
        'DECL': '+1.5',
        'DEV': '+0.0',
        'LOG': 'EXT, 1550 pp100m',
        'INST.ANGLE': '-29.7',
        'SEL': '1',
      });
    });

    test('reads the plan origin', () {
      final settings = readSeacraftEncSettings(
        latin1.encode(encSettings(planLat: 10.25, planLon: -20.5)),
      );
      expect(settings.planOrigin!.latitude, closeTo(10.25, 1e-9));
      expect(settings.planOrigin!.longitude, closeTo(-20.5, 1e-9));
    });

    test('reads the mode without the plan header line', () {
      final settings = readSeacraftEncSettings(
        latin1.encode(encSettings(mode: 'D-P', header: false)),
      );
      expect(settings.values['MODE'], 'D-P');
      expect(settings.planOrigin, isNull);
    });

    test('ignores an implausible plan origin', () {
      final settings = readSeacraftEncSettings(
        latin1.encode('PLAN:\r\n@x\n#1\n\$95.0 8.0 0\n##END\r\n'),
      );
      expect(settings.planOrigin, isNull);
    });

    test('reads anything without throwing', () {
      final settings = readSeacraftEncSettings(
        Uint8List.fromList([0xFF, 0x00, 0x3A, 0x0A]),
      );
      expect(settings.planOrigin, isNull);
    });
  });
}
