import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/core/opening_hours/opening_hours.dart';
import 'package:submersion/core/opening_hours/osm_opening_hours.dart';

/// A day open for [ranges], each given as `(opens, closes)` in hours.
DayHours _open(List<(num, num)> ranges) => DayHours.ranges([
  for (final (opens, closes) in ranges)
    TimeRange((opens * 60).round(), (closes * 60).round()),
]);

/// The same hours on every day from [first] to [last].
Map<int, DayHours> _days(int first, int last, DayHours hours) => {
  for (var day = first; day <= last; day++) day: hours,
};

/// Reads OpenStreetMap's opening hours text (issue #4663).
void main() {
  const mo = DateTime.monday;
  const tu = DateTime.tuesday;
  const we = DateTime.wednesday;
  const fr = DateTime.friday;
  const sa = DateTime.saturday;
  const su = DateTime.sunday;

  final weeks = <String, Map<int, DayHours>>{
    '08:00-17:00': _days(mo, su, _open([(8, 17)])),
    'Mo-Fr 10:00-18:00; Sa 10:00-13:00': {
      ..._days(mo, fr, _open([(10, 18)])),
      sa: _open([(10, 13)]),
    },
    'Mo,Th off; Tu,We,Fr 15:00-18:00': {
      tu: _open([(15, 18)]),
      we: _open([(15, 18)]),
      fr: _open([(15, 18)]),
    },
    'Mo-Fr 10:00-12:30,15:00-20:00': _days(
      mo,
      fr,
      _open([(10, 12.5), (15, 20)]),
    ),
    // Written later in the day first.
    'Mo 15:00-20:00, 10:00-12:30': {
      mo: _open([(10, 12.5), (15, 20)]),
    },
    'Mo 12:00-16:00;Tu, We 12:00-18:00': {
      mo: _open([(12, 16)]),
      tu: _open([(12, 18)]),
      we: _open([(12, 18)]),
    },
    'Sa-Mo 09:00-12:00': {
      sa: _open([(9, 12)]),
      su: _open([(9, 12)]),
      mo: _open([(9, 12)]),
    },
    'Mo - Fr 9:00 - 17:00;': _days(mo, fr, _open([(9, 17)])),
    'Mo-Su 00:00-24:00': _days(mo, su, const DayHours.open24h()),
    'Mo-Su 18:00-24:00': _days(mo, su, _open([(18, 24)])),
    // A later rule replaces the day.
    'Mo-Su 09:00-17:00; We off': {
      ..._days(mo, su, _open([(9, 17)])),
      we: const DayHours.closed(),
    },
    'Mo-Su 09:00-17:00; Sa 10:00-12:00': {
      ..._days(mo, su, _open([(9, 17)])),
      sa: _open([(10, 12)]),
    },
    'Mo-Sa 09:00-17:00; Su closed': _days(mo, sa, _open([(9, 17)])),
    // A comma adds to it.
    'Mo-Fr 11:00-19:00, Sa 10:00-18:00': {
      ..._days(mo, fr, _open([(11, 19)])),
      sa: _open([(10, 18)]),
    },
    'Tu-Sa 09:00-10:00, Tu-Sa 14:00-16:00': _days(
      tu,
      sa,
      _open([(9, 10), (14, 16)]),
    ),
  };
  for (final MapEntry(key: text, value: days) in weeks.entries) {
    test('reads "$text"', () {
      expect(
        openingHoursFromOsm(text),
        OpeningHours(schedules: [OpeningSchedule(days: days)]),
      );
    });
  }

  test('24/7 is always open', () {
    expect(openingHoursFromOsm(' 24/7 '), OpeningHours(alwaysOpen: true));
  });

  final holidays = <String, Map<int, DayHours>>{
    'Mo-Fr 10:00-19:00; PH off': _days(mo, fr, _open([(10, 19)])),
    'Mo-Fr 10:00-19:00; Sa, Su, PH off': _days(mo, fr, _open([(10, 19)])),
    'Mo-Fr 10:00-19:00; SH 09:00-12:00': _days(mo, fr, _open([(10, 19)])),
    'Mo-Su,PH 10:00-19:00': _days(mo, su, _open([(10, 19)])),
  };
  for (final MapEntry(key: text, value: days) in holidays.entries) {
    test('keeps the week and the text of "$text"', () {
      expect(
        openingHoursFromOsm(text),
        OpeningHours(
          schedules: [OpeningSchedule(days: days)],
          note: text,
        ),
      );
    });
  }

  test('24/7 with a holiday rule is always open, with the text', () {
    expect(
      openingHoursFromOsm('24/7; PH off'),
      OpeningHours(alwaysOpen: true, note: '24/7; PH off'),
    );
  });

  for (final text in [
    'Apr-Oct 09:00-18:00',
    'sunrise-sunset',
    '"by appointment"',
    'Mo-Fr 15:00+',
    'Mo-Fr 10:00-18:00 "ring first"',
    // Past midnight.
    'Mo-Su 10:00-08:00',
    // Overlapping, in one rule and across an added one.
    '07:00-12:00,02:30-08:00; Su 04:00-08:00',
    'Mo-Fr 09:00-12:00, Fr 11:00-15:00',
    'Mo-Su 09:00-17:00; Tu[2] closed',
    'Mo-Fr 25:00-26:00',
    'Mo-Fr 09:75-12:00',
    'Tu-Su; Mo off',
    'Mo-Fr',
    'Mo-Fr 09:00-',
    'Mo- 09:00-12:00',
    'Mo-PH 09:00-12:00',
    // Weekdays of the school holidays only.
    'SH Mo-Fr 09:00-12:00',
    'PH off',
    '24/7; Su off',
    'Mo-Fr 09:00-12:00 || "call"',
    'Mon-Fri 9am-5pm',
    ';',
  ]) {
    test('does not guess at "$text"', () {
      expect(openingHoursFromOsm(' $text '), OpeningHours(note: text));
    });
  }

  test('blank text is no hours', () {
    expect(openingHoursFromOsm(null), isNull);
    expect(openingHoursFromOsm('  '), isNull);
  });
}
