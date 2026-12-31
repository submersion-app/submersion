import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/nav_track/data/services/parsers/parsed_nav_track.dart';
import 'package:submersion/features/nav_track/data/services/parsers/seacraft_enc_dat_parser.dart';

import 'seacraft_enc_fixtures.dart';

const _t0 = 1700000000;

void main() {
  group('readSeacraftEncDat', () {
    test('reads every field with the console scaling', () {
      final records = readSeacraftEncDat(
        encDat(const [
          EncRecordSpec(
            utcSeconds: _t0,
            north: -253.5,
            east: 159.75,
            depth: 1.5,
            course10: 2839,
            pitch10: -589,
            roll10: -313,
            distance: 0.25,
            speed10: 178,
            temp100: 2200,
            aux: 363,
          ),
        ]),
      );
      final r = records.single;
      expect(r.utcSeconds, _t0);
      expect(r.north, -253.5);
      expect(r.east, 159.75);
      expect(r.depth, 1.5);
      expect(r.course, closeTo(283.9, 1e-9));
      expect(r.pitch, closeTo(-58.9, 1e-9));
      expect(r.roll, closeTo(-31.3, 1e-9));
      expect(r.distance, 0.25);
      expect(r.speedMetresPerMinute, closeTo(17.8, 1e-9));
      expect(r.temperature, closeTo(22.0, 1e-9));
      expect(r.aux, 363);
    });

    test('rejects a file that is not whole records', () {
      final bytes = encDat(const [EncRecordSpec(utcSeconds: _t0)]);
      expect(
        () => readSeacraftEncDat(Uint8List.sublistView(bytes, 0, 35)),
        throwsA(
          isA<NavTrackParseException>().having(
            (e) => e.reason,
            'reason',
            NavTrackParseReason.unreadable,
          ),
        ),
      );
    });

    test('reads an empty file as no records', () {
      expect(readSeacraftEncDat(Uint8List(0)), isEmpty);
    });
  });

  group('navTrackPointsFromEnc', () {
    List<EncRecordSpec> twoSamples({int aux0 = 400, int aux1 = 410}) => [
      EncRecordSpec(utcSeconds: _t0, aux: aux0, speed10: 120),
      EncRecordSpec(
        utcSeconds: _t0 + 2,
        north: 3,
        east: 4,
        depth: 2,
        aux: aux1,
      ),
    ];

    test('shifts real UTC onto the wall clock by the offset', () {
      final result = navTrackPointsFromEnc(
        readSeacraftEncDat(encDat(twoSamples())),
        utcOffsetMinutes: 120,
      );
      expect(result.points.first.timestamp, _t0 + 7200);
      expect(result.points.last.timestamp, _t0 + 7202);
    });

    test('converts speed to m/s and battery to volts', () {
      final result = navTrackPointsFromEnc(
        readSeacraftEncDat(encDat(twoSamples())),
        utcOffsetMinutes: 0,
      );
      expect(result.points.first.speed, closeTo(12 / 60, 1e-9));
      expect(result.points.first.batteryVolts, closeTo(4.0, 1e-9));
      expect(result.points.first.temperature, closeTo(20.0, 1e-9));
    });

    test('keeps a negative battery after the first record as a marker', () {
      final result = navTrackPointsFromEnc(
        readSeacraftEncDat(encDat(twoSamples(aux1: -2))),
        utcOffsetMinutes: 0,
      );
      expect(result.markers.single.index, 1);
      expect(result.markers.single.rawValue, -2);
      expect(result.points.last.batteryVolts, isNull);
    });

    test('never reads the first record as a marker', () {
      final result = navTrackPointsFromEnc(
        readSeacraftEncDat(encDat(twoSamples(aux0: -3))),
        utcOffsetMinutes: 0,
      );
      expect(result.markers, isEmpty);
      expect(result.points.first.batteryVolts, isNull);
    });

    test('keeps every record, including equal timestamps', () {
      final result = navTrackPointsFromEnc(
        readSeacraftEncDat(
          encDat(const [
            EncRecordSpec(utcSeconds: _t0),
            EncRecordSpec(utcSeconds: _t0),
            EncRecordSpec(utcSeconds: _t0 + 1),
          ]),
        ),
        utcOffsetMinutes: 0,
      );
      expect(result.points, hasLength(3));
    });

    test('rejects a timestamp going backwards', () {
      expect(
        () => navTrackPointsFromEnc(
          readSeacraftEncDat(
            encDat(const [
              EncRecordSpec(utcSeconds: _t0 + 5),
              EncRecordSpec(utcSeconds: _t0),
            ]),
          ),
          utcOffsetMinutes: 0,
        ),
        throwsA(
          isA<NavTrackParseException>().having(
            (e) => e.reason,
            'reason',
            NavTrackParseReason.badData,
          ),
        ),
      );
    });

    test('rejects a depth far above the surface and clamps a small one', () {
      expect(
        () => navTrackPointsFromEnc(
          readSeacraftEncDat(
            encDat(const [
              EncRecordSpec(utcSeconds: _t0, depth: -2),
              EncRecordSpec(utcSeconds: _t0 + 1),
            ]),
          ),
          utcOffsetMinutes: 0,
        ),
        throwsA(isA<NavTrackParseException>()),
      );
      final clamped = navTrackPointsFromEnc(
        readSeacraftEncDat(
          encDat(const [
            EncRecordSpec(utcSeconds: _t0, depth: -0.5),
            EncRecordSpec(utcSeconds: _t0 + 1),
          ]),
        ),
        utcOffsetMinutes: 0,
      );
      expect(clamped.points.first.depth, 0);
    });

    test('rejects a non-finite position', () {
      expect(
        () => navTrackPointsFromEnc(
          readSeacraftEncDat(
            encDat(const [
              EncRecordSpec(utcSeconds: _t0, north: double.nan),
              EncRecordSpec(utcSeconds: _t0 + 1),
            ]),
          ),
          utcOffsetMinutes: 0,
        ),
        throwsA(isA<NavTrackParseException>()),
      );
    });

    test('drops a course outside 0 to 360 and a non-finite distance', () {
      final result = navTrackPointsFromEnc(
        readSeacraftEncDat(
          encDat(const [
            EncRecordSpec(
              utcSeconds: _t0,
              course10: 3700,
              distance: double.infinity,
            ),
            EncRecordSpec(utcSeconds: _t0 + 1, course10: 900),
          ]),
        ),
        utcOffsetMinutes: 0,
      );
      expect(result.points.first.course, isNull);
      expect(result.points.first.distance, isNull);
      expect(result.points.last.course, closeTo(90, 1e-9));
    });

    test('rejects fewer than two records', () {
      expect(
        () => navTrackPointsFromEnc(
          readSeacraftEncDat(encDat(const [EncRecordSpec(utcSeconds: _t0)])),
          utcOffsetMinutes: 0,
        ),
        throwsA(
          isA<NavTrackParseException>().having(
            (e) => e.reason,
            'reason',
            NavTrackParseReason.tooShort,
          ),
        ),
      );
    });

    test('keeps positions as recorded, without rebasing', () {
      final result = navTrackPointsFromEnc(
        readSeacraftEncDat(
          encDat(const [
            EncRecordSpec(utcSeconds: _t0, north: 100, east: -50),
            EncRecordSpec(utcSeconds: _t0 + 1, north: 101, east: -50),
          ]),
        ),
        utcOffsetMinutes: 0,
      );
      expect(result.points.first.north, 100);
      expect(result.points.first.east, -50);
    });
  });
}
