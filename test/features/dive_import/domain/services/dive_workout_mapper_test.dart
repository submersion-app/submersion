import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/dive_import/domain/entities/workout_payload.dart';
import 'package:submersion/features/dive_import/domain/services/dive_workout_mapper.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_sites/domain/entities/dive_site.dart';

/// Bonaire: UTC-4 all year.
const _bonaire = GeoPoint(12.15, -68.27);

/// New York: daylight time ends on 3 November 2024 at 02:00.
const _newYork = GeoPoint(40.7, -74.0);

/// A mapper whose device zone is UTC+2, so the fallback is visible.
const _mapper = DiveWorkoutMapper(deviceInstant: _utcPlusTwo);

DateTime _utcPlusTwo(DateTime wallClock) =>
    wallClock.subtract(const Duration(hours: 2));

Dive _dive({
  String id = 'dive-1',
  DateTime? entry,
  DateTime? exit,
  Duration? runtime = const Duration(minutes: 40),
  GeoPoint? entryLocation,
  GeoPoint? siteLocation,
  List<DiveProfilePoint> profile = const [],
  bool isPlanned = false,
  bool isDraft = false,
  String? importSource,
}) {
  final start = entry ?? DateTime.utc(2024, 6, 1, 10, 0);
  return Dive(
    id: id,
    dateTime: start,
    entryTime: start,
    exitTime: exit,
    runtime: runtime,
    entryLocation: entryLocation,
    site: siteLocation == null
        ? null
        : DiveSite(id: 'site-1', name: 'Site', location: siteLocation),
    profile: profile,
    isPlanned: isPlanned,
    isDraft: isDraft,
    importSource: importSource,
  );
}

WorkoutPayload _map(Dive dive, {bool recordedByAppleWatch = false}) =>
    _mapper.map(
      dive,
      syncVersion: 1717236000000,
      recordedByAppleWatch: recordedByAppleWatch,
    )!;

void main() {
  group('DiveWorkoutMapper times', () {
    test('reads the wall clock in the site zone', () {
      final payload = _map(_dive(siteLocation: _bonaire));

      expect(payload.start, DateTime.utc(2024, 6, 1, 14, 0));
      expect(payload.end, DateTime.utc(2024, 6, 1, 14, 40));
    });

    test('prefers the entry position over the site', () {
      final payload = _map(
        _dive(entryLocation: _bonaire, siteLocation: _newYork),
      );

      expect(payload.start, DateTime.utc(2024, 6, 1, 14, 0));
    });

    test('falls back to the device zone without a position', () {
      final payload = _map(_dive());

      expect(payload.start, DateTime.utc(2024, 6, 1, 8, 0));
      expect(payload.end, DateTime.utc(2024, 6, 1, 8, 40));
    });

    test('ends at an exit time that agrees with the runtime', () {
      final payload = _map(
        _dive(
          siteLocation: _bonaire,
          exit: DateTime.utc(2024, 6, 1, 10, 41),
          runtime: const Duration(minutes: 40),
        ),
      );

      expect(payload.end, DateTime.utc(2024, 6, 1, 14, 41));
    });

    test('prefers the runtime over an exit time that disagrees', () {
      final payload = _map(
        _dive(
          siteLocation: _bonaire,
          exit: DateTime.utc(2024, 6, 1, 10, 52),
          runtime: const Duration(minutes: 40),
        ),
      );

      expect(payload.end, DateTime.utc(2024, 6, 1, 14, 40));
    });

    test('ends at the exit time when there is no runtime', () {
      final payload = _map(
        _dive(
          siteLocation: _bonaire,
          exit: DateTime.utc(2024, 6, 1, 10, 52),
          runtime: null,
        ),
      );

      expect(payload.end, DateTime.utc(2024, 6, 1, 14, 52));
    });

    test('keeps the runtime when the exit falls in the repeated hour', () {
      // Entry 01:10 daylight time, exit 01:50 standard time after the
      // clocks fell back: 100 minutes. Read alone, the exit's 01:50 resolves
      // to the daylight one, only 40 minutes after the entry.
      final payload = _map(
        _dive(
          entry: DateTime.utc(2024, 11, 3, 1, 10),
          exit: DateTime.utc(2024, 11, 3, 1, 50),
          runtime: const Duration(minutes: 100),
          siteLocation: _newYork,
        ),
      );

      expect(payload.start, DateTime.utc(2024, 11, 3, 5, 10));
      expect(payload.end, DateTime.utc(2024, 11, 3, 6, 50));
    });

    test('runs the runtime across a daylight change', () {
      // 01:50 daylight time, then the clocks fall back at 02:00: forty
      // minutes later the wall clock reads 01:30 again.
      final payload = _map(
        _dive(entry: DateTime.utc(2024, 11, 3, 1, 50), siteLocation: _newYork),
      );

      expect(payload.start, DateTime.utc(2024, 11, 3, 5, 50));
      expect(payload.end, DateTime.utc(2024, 11, 3, 6, 30));
    });

    test('ignores an exit wall clock that reads before the entry', () {
      // The exit's 01:30 is the second one, after the clocks fell back,
      // but read alone it resolves to the first and precedes the entry.
      final payload = _map(
        _dive(
          entry: DateTime.utc(2024, 11, 3, 1, 50),
          exit: DateTime.utc(2024, 11, 3, 1, 30),
          siteLocation: _newYork,
        ),
      );

      expect(payload.end, DateTime.utc(2024, 11, 3, 6, 30));
    });

    test('takes the end from the profile without a runtime or exit', () {
      final payload = _map(
        _dive(
          siteLocation: _bonaire,
          runtime: null,
          profile: const [
            DiveProfilePoint(timestamp: 0, depth: 0),
            DiveProfilePoint(timestamp: 1500, depth: 0),
          ],
        ),
      );

      expect(payload.end, DateTime.utc(2024, 6, 1, 14, 25));
    });

    test('carries the dive id and sync version', () {
      final payload = _map(_dive(id: 'abc'));

      expect(payload.diveId, 'abc');
      expect(payload.syncVersion, 1717236000000);
    });
  });

  group('DiveWorkoutMapper samples', () {
    test('places profile points on the start instant, in SI units', () {
      final payload = _map(
        _dive(
          siteLocation: _bonaire,
          profile: const [
            DiveProfilePoint(timestamp: 0, depth: 0, temperature: 28),
            DiveProfilePoint(timestamp: 60, depth: 12.5, heartRate: 92),
            DiveProfilePoint(
              timestamp: 120,
              depth: 18,
              temperature: 27.5,
              heartRate: 88,
            ),
          ],
        ),
      );

      expect(payload.depth.map((s) => s.offsetSeconds), [0, 60, 120]);
      expect(payload.depth.map((s) => s.value), [0, 12.5, 18]);
      expect(payload.temperature.map((s) => s.offsetSeconds), [0, 120]);
      expect(payload.temperature.map((s) => s.value), [28, 27.5]);
      expect(payload.heartRate.map((s) => s.offsetSeconds), [60, 120]);
      expect(payload.heartRate.map((s) => s.value), [92, 88]);
    });

    test('keeps one point per second', () {
      final payload = _map(
        _dive(
          profile: const [
            DiveProfilePoint(timestamp: 10, depth: 5),
            DiveProfilePoint(timestamp: 10, depth: 6),
            DiveProfilePoint(timestamp: 20, depth: 7),
          ],
        ),
      );

      expect(payload.depth.map((s) => s.offsetSeconds), [10, 20]);
      expect(payload.depth.map((s) => s.value), [5, 7]);
    });

    test('keeps a later point\'s other readings at the same second', () {
      final payload = _map(
        _dive(
          profile: const [
            DiveProfilePoint(timestamp: 10, depth: 5),
            DiveProfilePoint(
              timestamp: 10,
              depth: 6,
              temperature: 24,
              heartRate: 90,
            ),
            DiveProfilePoint(timestamp: 20, depth: 7, temperature: 23),
          ],
        ),
      );

      expect(payload.depth.map((s) => s.value), [5, 7]);
      expect(payload.temperature.map((s) => s.offsetSeconds), [10, 20]);
      expect(payload.temperature.map((s) => s.value), [24, 23]);
      expect(payload.heartRate.map((s) => s.offsetSeconds), [10]);
    });

    test('drops points outside the workout', () {
      final payload = _map(
        _dive(
          runtime: const Duration(seconds: 100),
          profile: const [
            DiveProfilePoint(timestamp: -5, depth: 1),
            DiveProfilePoint(timestamp: 50, depth: 9),
            DiveProfilePoint(timestamp: 101, depth: 1),
          ],
        ),
      );

      expect(payload.depth.map((s) => s.offsetSeconds), [50]);
    });

    test('drops negative depths', () {
      final payload = _map(
        _dive(profile: const [DiveProfilePoint(timestamp: 5, depth: -0.2)]),
      );

      expect(payload.depth, isEmpty);
    });
  });

  group('DiveWorkoutMapper exclusions', () {
    WorkoutPayload? mapOrNull(Dive dive, {bool recordedByAppleWatch = false}) =>
        _mapper.map(
          dive,
          syncVersion: 1,
          recordedByAppleWatch: recordedByAppleWatch,
        );

    test('skips planned dives', () {
      expect(mapOrNull(_dive(isPlanned: true)), isNull);
    });

    test('skips drafts', () {
      expect(mapOrNull(_dive(isDraft: true)), isNull);
    });

    test('skips dives imported from Apple Health', () {
      expect(mapOrNull(_dive(importSource: 'appleWatch')), isNull);
    });

    test('skips dives the Apple Watch also recorded', () {
      expect(mapOrNull(_dive(), recordedByAppleWatch: true), isNull);
    });

    test('skips dives with no length', () {
      expect(mapOrNull(_dive(runtime: null)), isNull);
      expect(mapOrNull(_dive(runtime: Duration.zero)), isNull);
    });

    test('exports dives from other sources', () {
      expect(mapOrNull(_dive(importSource: 'garmin')), isNotNull);
    });
  });

  group('measuredLength', () {
    test('is the length of the workout, not entry to exit, when the exit '
        'clock is wrong', () {
      final dive = _dive(
        runtime: null,
        exit: DateTime.utc(2024, 6, 1, 11, 40),
        profile: const [
          DiveProfilePoint(timestamp: 0, depth: 0),
          DiveProfilePoint(timestamp: 1200, depth: 18),
          DiveProfilePoint(timestamp: 2400, depth: 0),
        ],
      );
      final payload = _map(dive);

      expect(dive.measuredRuntime, const Duration(minutes: 100));
      expect(_mapper.measuredLength(dive), const Duration(minutes: 40));
      expect(
        payload.end.difference(payload.start),
        _mapper.measuredLength(dive),
      );
    });

    test('is null for a dive with only a bottom time, or a draft', () {
      final table = _dive(
        runtime: null,
      ).copyWith(bottomTime: const Duration(minutes: 30));

      expect(_map(table).end.difference(_map(table).start).inMinutes, 30);
      expect(_mapper.measuredLength(table), isNull);
      expect(_mapper.measuredLength(_dive(isDraft: true)), isNull);
    });
  });

  group('WorkoutPayload.toChannelArguments', () {
    test('sends the dive version beside a raised workout version', () {
      final payload = _map(_dive()).copyWith(syncVersion: 1717236000009);
      final args = payload.toChannelArguments();

      expect(args['syncVersion'], 1717236000009);
      expect(args['diveVersion'], 1717236000000);
      expect(args, isNot(contains('energyOmitted')));
      expect(
        payload
            .copyWith(energyOmitted: true)
            .toChannelArguments()['energyOmitted'],
        isTrue,
      );
    });

    test('encodes instants as epoch milliseconds and series as columns', () {
      final args = _map(
        _dive(
          siteLocation: _bonaire,
          profile: const [
            DiveProfilePoint(timestamp: 0, depth: 1, temperature: 28),
            DiveProfilePoint(timestamp: 30, depth: 9, heartRate: 80),
          ],
        ),
      ).toChannelArguments();

      expect(args['diveId'], 'dive-1');
      expect(
        args['start'],
        DateTime.utc(2024, 6, 1, 14, 0).millisecondsSinceEpoch,
      );
      expect(
        args['end'],
        DateTime.utc(2024, 6, 1, 14, 40).millisecondsSinceEpoch,
      );
      expect(args['syncVersion'], 1717236000000);
      final depth = args['depth'] as Map<String, Object>;
      expect(depth['offsets'], [0, 30]);
      expect(depth['values'], [1.0, 9.0]);
      expect((args['temperature'] as Map)['offsets'], [0]);
      expect((args['heartRate'] as Map)['values'], [80.0]);
    });
  });
}
