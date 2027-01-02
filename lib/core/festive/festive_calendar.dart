import 'package:clock/clock.dart';

import 'package:submersion/core/festive/festive_motif.dart';

/// Which festival a calendar day belongs to, offline and the same for every
/// diver wherever they are.
abstract final class FestiveCalendar {
  /// Off in the test harness, so that no other test changes with the date it
  /// runs on.
  static bool enabled = true;

  /// The festival to show now, or null on an ordinary day.
  static FestiveMotif? today() => enabled ? on(clock.now()) : null;

  /// The festival shown on [date]'s calendar day. Of two on one day, the one
  /// earlier in [FestiveMotif] wins.
  static FestiveMotif? on(DateTime date) {
    for (final motif in FestiveMotif.values) {
      if (_covers(motif, date)) return motif;
    }
    return null;
  }

  static bool _covers(FestiveMotif motif, DateTime date) {
    final y = date.year;
    bool within(DateTime? first, int days) {
      if (first == null) return false;
      // UTC, so that a clock change cannot shorten a day.
      final offset = DateTime.utc(
        date.year,
        date.month,
        date.day,
      ).difference(DateTime.utc(first.year, first.month, first.day)).inDays;
      return offset >= 0 && offset < days;
    }

    bool listed(Map<int, List<(int, int)>> table, int days) =>
        (table[y] ?? const []).any(
          (d) => within(DateTime(y, d.$1, d.$2), days),
        );

    return switch (motif) {
      FestiveMotif.newYear =>
        (date.month == 12 && date.day == 31) ||
            (date.month == 1 && date.day == 1),
      FestiveMotif.christmas => within(DateTime(y, 12, 24), 3),
      FestiveMotif.orthodoxChristmas => within(DateTime(y, 1, 7), 1),
      FestiveMotif.easter => within(easterSunday(y), 2),
      FestiveMotif.orthodoxEaster => within(orthodoxEasterSunday(y), 1),
      FestiveMotif.eidAlFitr => listed(_eidAlFitr, 3),
      FestiveMotif.eidAlAdha => listed(_eidAlAdha, 3),
      FestiveMotif.lunarNewYear => listed(_lunarNewYear, 3),
      FestiveMotif.midAutumn => listed(_midAutumn, 1),
      // Starts a day early: some countries keep it the day before India.
      FestiveMotif.diwali => (_diwali[y] ?? const []).any(
        (d) => within(DateTime(y, d.$1, d.$2 - 1), 2),
      ),
      FestiveMotif.hanukkah => listed(_hanukkahFirstEvening, 8),
      FestiveMotif.oceanDay => within(DateTime(y, 6, 8), 1),
      FestiveMotif.marineDay => within(_thirdMondayOfJuly(y), 1),
    };
  }

  static DateTime _thirdMondayOfJuly(int year) {
    final first = DateTime(year, 7);
    return DateTime(year, 7, 15 + (DateTime.monday - first.weekday) % 7);
  }

  /// Western Easter, by the anonymous Gregorian computus.
  static DateTime easterSunday(int year) {
    final a = year % 19;
    final b = year ~/ 100;
    final c = year % 100;
    final g = (b - (b + 8) ~/ 25 + 1) ~/ 3;
    final h = (19 * a + b - b ~/ 4 - g + 15) % 30;
    final l = (32 + 2 * (b % 4) + 2 * (c ~/ 4) - h - c % 4) % 7;
    final m = (a + 11 * h + 22 * l) ~/ 451;
    final n = h + l - 7 * m + 114;
    return DateTime(year, n ~/ 31, n % 31 + 1);
  }

  /// Orthodox Easter: Meeus' Julian computus, moved to the Gregorian calendar
  /// (13 days until 2099).
  static DateTime orthodoxEasterSunday(int year) {
    final d = (19 * (year % 19) + 15) % 30;
    final e = (2 * (year % 4) + 4 * (year % 7) - d + 34) % 7;
    final n = d + e + 114;
    return DateTime(year, n ~/ 31, n % 31 + 1 + 13);
  }

  // The festivals of other calendars, as (month, day) by year. They end with
  // 2036; later years simply show none of them until the tables are extended.

  /// 1 Shawwal in the Umm al-Qura calendar.
  static const _eidAlFitr = <int, List<(int, int)>>{
    2027: [(3, 9)],
    2028: [(2, 26)],
    2029: [(2, 14)],
    2030: [(2, 4)],
    2031: [(1, 24)],
    2032: [(1, 14)],
    2033: [(1, 2), (12, 23)],
    2034: [(12, 12)],
    2035: [(12, 1)],
    2036: [(11, 19)],
  };

  /// 10 Dhu al-Hijja in the Umm al-Qura calendar.
  static const _eidAlAdha = <int, List<(int, int)>>{
    2027: [(5, 16)],
    2028: [(5, 5)],
    2029: [(4, 24)],
    2030: [(4, 13)],
    2031: [(4, 2)],
    2032: [(3, 22)],
    2033: [(3, 11)],
    2034: [(3, 1)],
    2035: [(2, 18)],
    2036: [(2, 7)],
  };

  static const _lunarNewYear = <int, List<(int, int)>>{
    2027: [(2, 6)],
    2028: [(1, 26)],
    2029: [(2, 13)],
    2030: [(2, 3)],
    2031: [(1, 23)],
    2032: [(2, 11)],
    2033: [(1, 31)],
    2034: [(2, 19)],
    2035: [(2, 8)],
    2036: [(1, 28)],
  };

  /// The 15th day of the eighth lunar month.
  static const _midAutumn = <int, List<(int, int)>>{
    2027: [(9, 15)],
    2028: [(10, 3)],
    2029: [(9, 22)],
    2030: [(9, 12)],
    2031: [(10, 1)],
    2032: [(9, 19)],
    2033: [(9, 8)],
    2034: [(9, 27)],
    2035: [(9, 16)],
    2036: [(10, 4)],
  };

  /// Lakshmi Puja in New Delhi.
  static const _diwali = <int, List<(int, int)>>{
    2027: [(10, 29)],
    2028: [(10, 17)],
    2029: [(11, 5)],
    2030: [(10, 26)],
    2031: [(11, 14)],
    2032: [(11, 2)],
    2033: [(10, 22)],
    2034: [(11, 10)],
    2035: [(10, 30)],
    2036: [(10, 18)],
  };

  /// The evening the first candle is lit, 24 Kislev.
  static const _hanukkahFirstEvening = <int, List<(int, int)>>{
    2027: [(12, 24)],
    2028: [(12, 12)],
    2029: [(12, 1)],
    2030: [(12, 20)],
    2031: [(12, 9)],
    2032: [(11, 27)],
    2033: [(12, 16)],
    2034: [(12, 6)],
    2035: [(12, 25)],
    2036: [(12, 13)],
  };
}
