import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/festive/festive_calendar.dart';
import 'package:submersion/core/festive/festive_motif.dart';

import '../../helpers/global_test_defaults.dart';

void main() {
  FestiveMotif? on(int y, int m, int d) =>
      FestiveCalendar.on(DateTime(y, m, d, 12));

  test('an ordinary day has no festival', () {
    expect(on(2027, 8, 20), isNull);
    expect(on(2027, 12, 23), isNull);
  });

  test('each festival of 2027 covers its own days and no more', () {
    void covers(FestiveMotif motif, (int, int) first, int days) {
      final start = DateTime(2027, first.$1, first.$2, 12);
      for (var i = 0; i < days; i++) {
        final day = DateTime(2027, start.month, start.day + i, 12);
        expect(FestiveCalendar.on(day), motif, reason: '$day');
      }
      for (final offset in [-1, days]) {
        final day = DateTime(2027, start.month, start.day + offset, 12);
        expect(FestiveCalendar.on(day), isNot(motif), reason: '$day');
      }
    }

    covers(FestiveMotif.orthodoxChristmas, (1, 7), 1);
    covers(FestiveMotif.lunarNewYear, (2, 6), 3);
    covers(FestiveMotif.eidAlFitr, (3, 9), 3);
    covers(FestiveMotif.easter, (3, 28), 2);
    covers(FestiveMotif.orthodoxEaster, (5, 2), 1);
    covers(FestiveMotif.eidAlAdha, (5, 16), 3);
    covers(FestiveMotif.oceanDay, (6, 8), 1);
    covers(FestiveMotif.marineDay, (7, 19), 1);
    covers(FestiveMotif.midAutumn, (9, 15), 1);
    covers(FestiveMotif.diwali, (10, 28), 2);
    covers(FestiveMotif.christmas, (12, 24), 3);
    covers(FestiveMotif.hanukkah, (12, 27), 4);
  });

  test('New Year runs across the turn of the year', () {
    expect(on(2027, 12, 31), FestiveMotif.newYear);
    expect(on(2028, 1, 1), FestiveMotif.newYear);
    expect(on(2028, 1, 2), isNull);
  });

  test('of two festivals on one day the larger is shown', () {
    expect(on(2027, 12, 25), FestiveMotif.christmas); // Hanukkah
    expect(on(2033, 12, 24), FestiveMotif.christmas); // Eid al-Fitr
    expect(on(2028, 4, 16), FestiveMotif.easter); // both Easters
    expect(on(2029, 2, 14), FestiveMotif.eidAlFitr); // Lunar New Year
    expect(on(2033, 12, 23), FestiveMotif.eidAlFitr); // Hanukkah
  });

  test('no festival but a shared Easter is hidden for a whole year', () {
    for (var year = 2027; year <= 2036; year++) {
      final shown = <FestiveMotif>{};
      for (var d = 0; d < 366; d++) {
        final day = DateTime(year, 1, 1 + d);
        if (day.year == year) {
          final motif = FestiveCalendar.on(day);
          if (motif != null) shown.add(motif);
        }
      }
      final missing = FestiveMotif.values.toSet().difference(shown);
      final sharedEaster =
          FestiveCalendar.easterSunday(year) ==
          FestiveCalendar.orthodoxEasterSunday(year);
      expect(
        missing,
        sharedEaster ? {FestiveMotif.orthodoxEaster} : isEmpty,
        reason: '$year',
      );
    }
  });

  test('past the tables only the reckoned festivals remain', () {
    expect(on(2050, 12, 25), FestiveMotif.christmas);
    expect(on(2050, 6, 8), FestiveMotif.oceanDay);
  });

  test('both Easters follow the known dates', () {
    expect(FestiveCalendar.easterSunday(2027), DateTime(2027, 3, 28));
    expect(FestiveCalendar.easterSunday(2030), DateTime(2030, 4, 21));
    expect(FestiveCalendar.orthodoxEasterSunday(2027), DateTime(2027, 5, 2));
    expect(FestiveCalendar.orthodoxEasterSunday(2032), DateTime(2032, 5, 2));
  });

  test('today follows the clock, and is off in the harness', () {
    withClock(Clock.fixed(DateTime(2027, 6, 8)), () {
      expect(FestiveCalendar.today(), isNull);
      addTearDown(applyGlobalTestDefaults);
      FestiveCalendar.enabled = true;
      expect(FestiveCalendar.today(), FestiveMotif.oceanDay);
    });
  });
}
