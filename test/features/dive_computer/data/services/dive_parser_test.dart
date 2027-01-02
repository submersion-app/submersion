import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/features/dive_computer/data/services/dive_parser.dart';
import 'package:submersion/features/dive_computer/domain/entities/downloaded_dive.dart';

void main() {
  const parser = DiveParser();

  ProfileSample sample({
    required int time,
    required double depth,
    double? temperature,
    double? pressure,
    int? tankIndex,
    int? heartRate,
  }) => ProfileSample(
    timeSeconds: time,
    depth: depth,
    temperature: temperature,
    pressure: pressure,
    tankIndex: tankIndex,
    heartRate: heartRate,
  );

  DownloadedDive diveWith({
    List<ProfileSample> profile = const [],
    List<DownloadedTank> tanks = const [],
  }) => DownloadedDive(
    startTime: DateTime(2024, 6, 15, 8, 30),
    durationSeconds: 3600,
    maxDepth: 30.0,
    profile: profile,
    tanks: tanks,
  );

  group('parseProfile', () {
    test('maps all sample fields including the six O2 sensors', () {
      final dive = diveWith(
        profile: [
          const ProfileSample(
            timeSeconds: 60,
            depth: 12.5,
            temperature: 18.0,
            pressure: 180.0,
            tankIndex: 1,
            heartRate: 85,
            setpoint: 1.3,
            ppo2: 1.28,
            cns: 5.0,
            ndl: 600,
            ceiling: 0.0,
            ascentRate: 8.0,
            rbt: 1200,
            decoType: 0,
            decoTime: 0,
            decoDepth: 0.0,
            tts: 300,
            o2Sensor1: 1.21,
            o2Sensor2: 1.25,
            o2Sensor3: 1.29,
            o2Sensor4: 1.30,
            o2Sensor5: 1.31,
            o2Sensor6: 1.32,
            n2Load: 42,
          ),
        ],
      );

      final points = parser.parseProfile(dive);

      expect(points, hasLength(1));
      final p = points.single;
      expect(p.timestamp, 60);
      expect(p.depth, 12.5);
      expect(p.temperature, 18.0);
      expect(p.pressure, 180.0);
      expect(p.tankIndex, 1);
      expect(p.heartRate, 85);
      expect(p.setpoint, 1.3);
      expect(p.ppO2, 1.28);
      expect(p.cns, 5.0);
      expect(p.ndl, 600);
      expect(p.ceiling, 0.0);
      expect(p.ascentRate, 8.0);
      expect(p.rbt, 1200);
      expect(p.decoType, 0);
      expect(p.decoTime, 0);
      expect(p.decoDepth, 0.0);
      expect(p.tts, 300);
      expect(p.o2Sensor1, 1.21);
      expect(p.o2Sensor2, 1.25);
      expect(p.o2Sensor3, 1.29);
      expect(p.o2Sensor4, 1.30);
      expect(p.o2Sensor5, 1.31);
      expect(p.o2Sensor6, 1.32);
      expect(p.n2Load, 42);
    });

    test('passes through null O2 sensors when not present', () {
      final dive = diveWith(profile: [sample(time: 0, depth: 5.0)]);

      final point = parser.parseProfile(dive).single;

      expect(point.o2Sensor1, isNull);
      expect(point.o2Sensor2, isNull);
      expect(point.o2Sensor3, isNull);
      expect(point.o2Sensor4, isNull);
      expect(point.o2Sensor5, isNull);
      expect(point.o2Sensor6, isNull);
    });

    test('preserves order and count of samples', () {
      final dive = diveWith(
        profile: [
          sample(time: 0, depth: 0.0),
          sample(time: 30, depth: 10.0),
          sample(time: 60, depth: 20.0),
        ],
      );

      final points = parser.parseProfile(dive);

      expect(points.map((p) => p.timestamp), [0, 30, 60]);
      expect(points.map((p) => p.depth), [0.0, 10.0, 20.0]);
    });

    test('returns an empty list for a dive without samples', () {
      expect(parser.parseProfile(diveWith()), isEmpty);
    });
  });

  group('parseTanks', () {
    test('maps every tank field', () {
      final dive = diveWith(
        tanks: const [
          DownloadedTank(
            index: 0,
            o2Percent: 32.0,
            hePercent: 0.0,
            startPressure: 200.0,
            endPressure: 50.0,
            volumeLiters: 12.0,
          ),
          DownloadedTank(
            index: 1,
            o2Percent: 21.0,
            hePercent: 35.0,
            startPressure: 230.0,
            endPressure: 80.0,
            volumeLiters: 11.1,
          ),
        ],
      );

      final tanks = parser.parseTanks(dive);

      expect(tanks, hasLength(2));
      expect(tanks[0].index, 0);
      expect(tanks[0].o2Percent, 32.0);
      expect(tanks[0].hePercent, 0.0);
      expect(tanks[0].startPressure, 200.0);
      expect(tanks[0].endPressure, 50.0);
      expect(tanks[0].volumeLiters, 12.0);
      expect(tanks[1].index, 1);
      expect(tanks[1].hePercent, 35.0);
    });

    test('carries the transmitter serial into TankData', () {
      final dive = diveWith(
        tanks: const [
          DownloadedTank(
            index: 0,
            o2Percent: 32.0,
            transmitterSerial: '180777',
          ),
          DownloadedTank(index: 1, o2Percent: 21.0),
        ],
      );

      final tanks = parser.parseTanks(dive);

      expect(tanks[0].transmitterSerial, '180777');
      expect(tanks[1].transmitterSerial, isNull);
    });

    test('returns an empty list for a dive without tanks', () {
      expect(parser.parseTanks(diveWith()), isEmpty);
    });
  });

  group('parseGasSwitches', () {
    test('maps every gas switch field', () {
      final dive = DownloadedDive(
        startTime: DateTime(2024, 6, 15, 8, 30),
        durationSeconds: 3600,
        maxDepth: 30.0,
        profile: const [],
        gasSwitches: const [
          GasSwitchEvent(timeSeconds: 1800, depth: 6.0, toTankIndex: 1),
        ],
      );

      final switches = parser.parseGasSwitches(dive);

      expect(switches, hasLength(1));
      expect(switches.single.timestamp, 1800);
      expect(switches.single.depth, 6.0);
      expect(switches.single.toTankIndex, 1);
    });

    test('returns an empty list for a dive without gas switches', () {
      expect(parser.parseGasSwitches(diveWith()), isEmpty);
    });
  });

  group('extractTemperatureRange', () {
    test('returns min and max of available temperatures', () {
      final profile = [
        sample(time: 0, depth: 5.0, temperature: 20.0),
        sample(time: 30, depth: 15.0, temperature: 14.0),
        sample(time: 60, depth: 10.0, temperature: 17.0),
      ];

      final range = parser.extractTemperatureRange(profile);

      expect(range.min, 14.0);
      expect(range.max, 20.0);
    });

    test('ignores samples without temperature', () {
      final profile = [
        sample(time: 0, depth: 5.0),
        sample(time: 30, depth: 15.0, temperature: 12.0),
      ];

      final range = parser.extractTemperatureRange(profile);

      expect(range.min, 12.0);
      expect(range.max, 12.0);
    });

    test('returns nulls when no temperatures are present', () {
      final range = parser.extractTemperatureRange([
        sample(time: 0, depth: 5.0),
      ]);

      expect(range.min, isNull);
      expect(range.max, isNull);
    });
  });
}
