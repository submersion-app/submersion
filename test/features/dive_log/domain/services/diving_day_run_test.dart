import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/deco/entities/otu_run.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_times.dart';
import 'package:submersion/features/dive_log/domain/services/diving_day_run.dart';

void main() {
  group('lastDayOfDive', () {
    test('is the day the dive surfaced', () {
      expect(
        lastDayOfDive(
          DateTime.utc(2026, 3, 8, 23, 30),
          DateTime.utc(2026, 3, 9, 0, 20),
        ),
        DateTime.utc(2026, 3, 9),
      );
    });

    test('a dive surfacing exactly at midnight ends on the day before', () {
      expect(
        lastDayOfDive(
          DateTime.utc(2026, 3, 8, 22, 30),
          DateTime.utc(2026, 3, 9),
        ),
        DateTime.utc(2026, 3, 8),
      );
    });

    test('a dive with no length ends on its entry day', () {
      final entry = DateTime.utc(2026, 3, 9);
      expect(lastDayOfDive(entry, entry), DateTime.utc(2026, 3, 9));
    });
  });

  DiveTimes dive(String id, DateTime entry, {int minutes = 50}) => DiveTimes(
    id: id,
    dateTime: entry,
    runtime: Duration(minutes: minutes),
  );

  DateTime day(int d) => DateTime.utc(2026, 3, d);

  group('divingDayRun', () {
    test('a single diving day is a run of one day', () {
      final run = divingDayRun(
        dives: [dive('a', DateTime.utc(2026, 3, 10, 9))],
        lastDay: day(10),
      );
      expect(run, (start: day(10), days: 1, startedEarlier: false));
    });

    test('counts back over consecutive days with any dive', () {
      final run = divingDayRun(
        dives: [
          dive('a', DateTime.utc(2026, 3, 8, 9)),
          dive('b', DateTime.utc(2026, 3, 9, 14)),
          dive('c', DateTime.utc(2026, 3, 9, 16)),
          dive('d', DateTime.utc(2026, 3, 10, 9)),
        ],
        lastDay: day(10),
      );
      expect(run, (start: day(8), days: 3, startedEarlier: false));
    });

    test('one day without a dive ends the run', () {
      final run = divingDayRun(
        dives: [
          dive('a', DateTime.utc(2026, 3, 6, 9)),
          dive('b', DateTime.utc(2026, 3, 7, 9)),
          dive('c', DateTime.utc(2026, 3, 9, 9)),
          dive('d', DateTime.utc(2026, 3, 10, 9)),
        ],
        lastDay: day(10),
      );
      expect(run, (start: day(9), days: 2, startedEarlier: false));
    });

    test('a night dive crossing midnight marks both days', () {
      final run = divingDayRun(
        dives: [
          dive('night', DateTime.utc(2026, 3, 8, 23, 30), minutes: 60),
          dive('b', DateTime.utc(2026, 3, 10, 9)),
        ],
        lastDay: day(10),
      );
      expect(run, (start: day(8), days: 3, startedEarlier: false));
    });

    test('ignores dives after the last day', () {
      final run = divingDayRun(
        dives: [
          dive('a', DateTime.utc(2026, 3, 10, 9)),
          dive('later', DateTime.utc(2026, 3, 11, 9)),
        ],
        lastDay: day(10),
      );
      expect(run, (start: day(10), days: 1, startedEarlier: false));
    });

    test('stops at the longest run REPEX tabulates', () {
      final dives = [
        for (var d = 1; d <= 25; d++) dive('d$d', DateTime.utc(2026, 3, d, 9)),
      ];
      final run = divingDayRun(dives: dives, lastDay: day(25));
      expect(run, (start: day(11), days: OtuRun.maxDays, startedEarlier: true));
    });

    test(
      'a run of exactly the longest REPEX tabulates did not start earlier',
      () {
        final dives = [
          for (var d = 11; d <= 25; d++)
            dive('d$d', DateTime.utc(2026, 3, d, 9)),
        ];
        final run = divingDayRun(dives: dives, lastDay: day(25));
        expect(run, (
          start: day(11),
          days: OtuRun.maxDays,
          startedEarlier: false,
        ));
      },
    );

    test('lastDay is normalised to its calendar day', () {
      final run = divingDayRun(
        dives: [dive('a', DateTime.utc(2026, 3, 10, 9))],
        lastDay: DateTime.utc(2026, 3, 10, 17, 45),
      );
      expect(run, (start: day(10), days: 1, startedEarlier: false));
    });
  });
}
