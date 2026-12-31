import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/nav_track/domain/seacraft_enc_console_values.dart';

void main() {
  group('parseEncCalibration', () {
    test('reads age, quality and field strength', () {
      final c = parseEncCalibration('91d, 94.7%, 45.9uT')!;
      expect(c.age, '91d');
      expect(c.qualityPercent, 94.7);
      expect(c.fieldMicroTesla, 45.9);
    });

    test('keeps an age in another unit as written', () {
      expect(parseEncCalibration(" 3', 95.0%, 49.6uT")!.age, "3'");
    });

    test('returns null for anything else', () {
      expect(parseEncCalibration('calibrated'), isNull);
      expect(parseEncCalibration(''), isNull);
    });
  });

  group('parseEncDegrees', () {
    test('reads signed decimals', () {
      expect(parseEncDegrees('+2.5'), 2.5);
      expect(parseEncDegrees('-29.7'), -29.7);
      expect(parseEncDegrees('+0.0'), 0);
    });

    test('returns null for text', () {
      expect(parseEncDegrees('north'), isNull);
    });

    test('returns null for a plus that is not a leading sign', () {
      expect(parseEncDegrees('1+2'), isNull);
      expect(parseEncDegrees('++2'), isNull);
    });
  });

  group('parseEncDistanceLog', () {
    test('reads an external sensor', () {
      final log = parseEncDistanceLog('EXT, 1550 pp100m');
      expect(log, isA<EncExternalSensorLog>());
      expect((log! as EncExternalSensorLog).pulsesPer100m, 1550);
    });

    test('reads a constant speed in metres per minute', () {
      final log = parseEncDistanceLog('ConstSpeed, 60 mpm');
      expect(log, isA<EncConstantSpeedLog>());
      expect((log! as EncConstantSpeedLog).metresPerMinute, 60);
    });

    test('returns null for an unknown kind', () {
      expect(parseEncDistanceLog('GPS, 1 Hz'), isNull);
    });

    test('returns null for a pulse count too large to read', () {
      expect(parseEncDistanceLog('EXT, 99999999999999999999 pp100m'), isNull);
    });
  });

  group('waypoint offsets', () {
    test('measure distance and bearing from north and east', () {
      expect(encOffsetDistance(north: 30, east: 40), 50);
      expect(encOffsetBearing(north: 10, east: 0), 0);
      expect(encOffsetBearing(north: 0, east: 10), 90);
      expect(encOffsetBearing(north: -10, east: 0), 180);
      expect(encOffsetBearing(north: 0, east: -10), 270);
    });
  });
}
