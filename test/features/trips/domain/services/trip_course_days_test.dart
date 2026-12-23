import 'package:flutter_test/flutter_test.dart';

import 'package:submersion/features/trips/domain/services/trip_course_days.dart';

/// The days of a course on a trip (issue #5913): how they are stored, which
/// of them a trip shows, and how they read as ranges.
void main() {
  DateTime mar(int day, [int hour = 0]) => DateTime(2027, 3, day, hour);
  final span = (start: mar(12), end: mar(20));

  group('encodeCourseDays', () {
    test('sorts, drops repeats and writes dates only', () {
      expect(
        encodeCourseDays([mar(16), mar(15, 9), mar(16, 23)]),
        '["2027-03-15","2027-03-16"]',
      );
    });

    test('no days is null', () => expect(encodeCourseDays(const []), isNull));
  });

  group('decodeCourseDays', () {
    // 14 March 2027 is the US clock change; the CI suite runs in Sydney.
    test('days come back as they went in, across a clock change', () {
      final days = [mar(13), mar(14), mar(15), DateTime(2027, 4, 4)];

      final back = decodeCourseDays(encodeCourseDays(days));

      expect(back, days);
      expect(back.map((d) => d.hour), everyElement(0));
      expect(back.map((d) => d.isUtc), everyElement(isFalse));
    });

    test('sorts and drops repeats', () {
      expect(decodeCourseDays('["2027-03-16","2027-03-15","2027-03-16"]'), [
        mar(15),
        mar(16),
      ]);
    });

    for (final text in [
      null,
      '',
      'nonsense',
      '{}',
      '5',
      '[5]',
      '["2027-02-31"]',
      '["2027-3-5"]',
      '["2027-03-15T10:00:00Z"]',
    ]) {
      test('"$text" holds no days', () {
        expect(decodeCourseDays(text), isEmpty);
      });
    }

    test('a bad entry takes only itself away', () {
      expect(decodeCourseDays('["soon","2027-03-15",null]'), [mar(15)]);
    });
  });

  group('shownCourseDays', () {
    test('keeps the days inside the span, sorted', () {
      expect(shownCourseDays([mar(20), mar(21), mar(12), mar(11)], span), [
        mar(12),
        mar(20),
      ]);
    });

    test('an undated trip shows none', () {
      expect(shownCourseDays([mar(12)], null), isEmpty);
    });
  });

  group('courseDayRanges', () {
    test('joins days in a row and numbers them from the first day', () {
      expect(courseDayRanges([mar(13), mar(15), mar(14), mar(17)], span), [
        (from: 2, to: 4),
        (from: 6, to: 6),
      ]);
    });

    test('leaves out days outside the span', () {
      expect(courseDayRanges([mar(1), mar(12), mar(30)], span), [
        (from: 1, to: 1),
      ]);
    });

    test('runs over a clock change', () {
      expect(courseDayRanges([mar(13), mar(14), mar(15)], span), [
        (from: 2, to: 4),
      ]);
    });
  });

  group('offeredCourseDays', () {
    final dates = (start: DateTime(2030, 6, 1), end: DateTime(2030, 6, 8));
    List<DateTime> offered(DaySpan span, [List<DateTime> days = const []]) =>
        offeredCourseDays(span, dates: dates, days: days);

    test('is every day shown, those outside the dates among them', () {
      final span = (start: DateTime(2030, 5, 30), end: DateTime(2030, 6, 9));
      expect(offered(span), calendarDaysIn(span));
    });

    test('keeps to the dates and the days of the course once a day years off '
        'stretches the span', () {
      final span = (start: DateTime(1970), end: dates.end);
      expect(offered(span), calendarDaysIn(dates));
      expect(offered(span, [DateTime(1970), DateTime(2030, 6, 2)]), [
        DateTime(1970),
        ...calendarDaysIn(dates),
      ]);
    });
  });
}
