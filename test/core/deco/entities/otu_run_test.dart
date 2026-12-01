import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/deco/entities/otu_run.dart';

void main() {
  group('OtuRun.limitForDays (REPEX, Hamilton 1997 Table 1)', () {
    test('follows the published total for each day of a run', () {
      const totals = {
        1: 850.0,
        2: 1400.0,
        3: 1860.0,
        4: 2100.0,
        5: 2300.0,
        6: 2520.0,
        7: 2660.0,
        8: 2800.0,
        9: 2970.0,
        10: 3100.0,
        11: 3300.0,
        12: 3600.0,
        13: 3900.0,
        14: 4200.0,
        15: 4500.0,
      };
      for (final MapEntry(key: days, value: total) in totals.entries) {
        expect(OtuRun.limitForDays(days), total, reason: '$days days');
      }
    });

    test('rejects a run of no days or more than the table covers', () {
      expect(() => OtuRun.limitForDays(0), throwsArgumentError);
      expect(() => OtuRun.limitForDays(16), throwsArgumentError);
    });
  });

  group('the run', () {
    test('is measured against the REPEX total for its length', () {
      const run = OtuRun(otu: 930, days: 3, dayOtu: 310);
      expect(run.runLimit, 1860);
      expect(run.runPercent, 50);
    });

    test('a nitrox liveaboard week of four dives a day reads about a third '
        'of its limit (#5215)', () {
      const run = OtuRun(otu: 4 * 7 * 32.0, days: 7, dayOtu: 4 * 32.0);
      expect(run.runPercent, closeTo(33.7, 0.1));
    });

    test('is counted up to the last day REPEX tabulates', () {
      expect(OtuRun.maxDays, 15);
      expect(const OtuRun(otu: 0, days: 15, dayOtu: 0).startedEarlier, isFalse);
    });
  });

  group('the day', () {
    test('a single day allows 850', () {
      const run = OtuRun.singleDay(425);
      expect(run.days, 1);
      expect(run.dayOtu, 425);
      expect(run.dayLimit, 850);
      expect(run.dayPercent, 50);
    });

    test('allows 850 while the run is far from its total', () {
      // Day 7 of a liveaboard week: 6 x 128 before it.
      const run = OtuRun(otu: 7 * 128.0, days: 7, dayOtu: 128);
      expect(run.dayLimit, 850);
    });

    test('allows only what the run total leaves after the earlier days', () {
      // 1500 over the first two days leaves 1860 - 1500 for day 3.
      const run = OtuRun(otu: 1600, days: 3, dayOtu: 100);
      expect(run.dayLimit, 360);
    });

    test('a heavy day after a light one is over its 850', () {
      const run = OtuRun(otu: 1400, days: 2, dayOtu: 1200);
      expect(run.dayLimit, 850);
      expect(run.dayPercent, closeTo(141.2, 0.1));
    });

    test('allows nothing once the earlier days used up the run total', () {
      const run = OtuRun(otu: 1500, days: 2, dayOtu: 0);
      expect(run.dayLimit, 0);
    });
  });

  group('nextDay', () {
    test('is the run as it stands on the following day, nothing dived yet', () {
      const run = OtuRun(otu: 900, days: 3, dayOtu: 300);
      expect(run.nextDay, const OtuRun(otu: 900, days: 4, dayOtu: 0));
      // 2100 for four days less the 900 before: still at most 850.
      expect(run.nextDay.dayLimit, 850);
    });

    test('stays at the longest run REPEX tabulates, which then started '
        'earlier', () {
      const run = OtuRun(otu: 3000, days: 15, dayOtu: 200);
      expect(run.nextDay.days, 15);
      expect(run.nextDay.startedEarlier, isTrue);
      expect(
        const OtuRun(otu: 900, days: 3, dayOtu: 0).nextDay.startedEarlier,
        isFalse,
      );
    });
  });

  group('perDay (#5215 review)', () {
    test('moving past the longest REPEX tabulates drops the oldest day', () {
      final run = OtuRun(
        otu: 4500,
        days: 15,
        dayOtu: 300,
        perDay: List.filled(15, 300.0),
      );
      final next = run.nextDay;
      expect(next.days, 15);
      expect(next.otu, 4200);
      expect(next.dayOtu, 0);
      expect(next.perDay, [...List.filled(14, 300.0), 0.0]);
      // 4500 for the window less the 14 days still in it.
      expect(next.dayLimit, 300);
    });

    test('a shorter run keeps every day on the next', () {
      const run = OtuRun(
        otu: 900,
        days: 3,
        dayOtu: 300,
        perDay: [300, 300, 300],
      );
      expect(run.nextDay.perDay, [300, 300, 300, 0]);
      expect(run.nextDay.otu, 900);
    });
  });

  test('copyWith replaces only the given fields', () {
    const run = OtuRun(otu: 100, days: 2, dayOtu: 40);
    expect(run.copyWith(otu: 150), const OtuRun(otu: 150, days: 2, dayOtu: 40));
    expect(
      run.copyWith(days: 3, dayOtu: 10),
      const OtuRun(otu: 100, days: 3, dayOtu: 10),
    );
  });
}
