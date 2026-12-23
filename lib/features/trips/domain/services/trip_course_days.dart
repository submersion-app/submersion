import 'dart:convert';

import 'package:submersion/features/trips/domain/entities/trip.dart'
    show calendarDaysBetween;
import 'package:submersion/features/trips/domain/services/trip_dive_days.dart';

/// The first and last day a trip shows, as `tripStoryDaySpan` answers it.
typedef DaySpan = ({DateTime start, DateTime end});

final _isoDay = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

/// [days] as calendar days, sorted and without repeats.
List<DateTime> normalizedCourseDays(Iterable<DateTime> days) =>
    {for (final d in days) tripDay(d)}.toList()..sort();

/// Pure. [days] as `trip_courses.days` stores them: a sorted JSON array of
/// "YYYY-MM-DD" text, or null for none. Text, so the day a diver chose is
/// the same day in every time zone.
String? encodeCourseDays(Iterable<DateTime> days) {
  final sorted = normalizedCourseDays(days);
  return sorted.isEmpty ? null : jsonEncode([for (final d in sorted) _iso(d)]);
}

/// Pure. The days [text] holds, each at local midnight, sorted and without
/// repeats. Anything that is not a date is left out, so text a newer version
/// or a bad import wrote reads as fewer days rather than failing the trip.
List<DateTime> decodeCourseDays(String? text) {
  if (text == null || text.isEmpty) return const [];
  final Object? decoded;
  try {
    decoded = jsonDecode(text);
  } on FormatException {
    return const [];
  }
  if (decoded is! List) return const [];
  return normalizedCourseDays([
    for (final entry in decoded)
      if (entry is String) ?parseCourseDay(entry),
  ]);
}

/// Pure. The calendar day "YYYY-MM-DD" names, or null when [text] is not
/// one ("2027-02-31" is not).
DateTime? parseCourseDay(String text) {
  final match = _isoDay.firstMatch(text);
  if (match == null) return null;
  final day = DateTime(
    int.parse(match[1]!),
    int.parse(match[2]!),
    int.parse(match[3]!),
  );
  // A day the month does not have rolls over into another date.
  return _iso(day) == text ? day : null;
}

/// Pure. Those of [days] a trip showing [span] shows, sorted. A trip with no
/// days to show ([span] null) shows none.
List<DateTime> shownCourseDays(Iterable<DateTime> days, DaySpan? span) =>
    span == null
    ? const []
    : [
        for (final d in normalizedCourseDays(days))
          if (!d.isBefore(span.start) && !d.isAfter(span.end)) d,
      ];

/// Pure. Those of [days] inside [span] as runs of day numbers, counted from
/// the span's first day as the itinerary counts them: days 2, 3, 4 and 6 are
/// 2 to 4, then 6.
List<({int from, int to})> courseDayRanges(
  Iterable<DateTime> days,
  DaySpan span,
) {
  final ranges = <({int from, int to})>[];
  for (final day in shownCourseDays(days, span)) {
    final number = calendarDaysBetween(span.start, day) + 1;
    if (ranges.isNotEmpty && ranges.last.to == number - 1) {
      ranges.last = (from: ranges.last.from, to: number);
    } else {
      ranges.add((from: number, to: number));
    }
  }
  return ranges;
}

/// Pure. Every calendar day of [span], first to last.
List<DateTime> calendarDaysIn(DaySpan span) => [
  for (var i = 0; i <= calendarDaysBetween(span.start, span.end); i++)
    DateTime(span.start.year, span.start.month, span.start.day + i),
];

/// The most days offered one by one: a year, the longest a trip is likely to
/// be.
const _mostDaysOffered = 366;

/// Pure. The days a course can be put on, of a trip showing [span] whose own
/// dates are [dates]: all of [span]. One dive dated years off, as a computer
/// whose clock was reset logs it, stretches [span] to cover it; past a year,
/// only the trip's own dates and the [days] the course has are offered, not
/// the thousands between.
List<DateTime> offeredCourseDays(
  DaySpan span, {
  required DaySpan dates,
  required Iterable<DateTime> days,
}) => calendarDaysBetween(span.start, span.end) < _mostDaysOffered
    ? calendarDaysIn(span)
    : normalizedCourseDays([
        ...calendarDaysIn(dates),
        ...shownCourseDays(days, span),
      ]);

String _iso(DateTime day) =>
    '${day.year.toString().padLeft(4, '0')}-'
    '${day.month.toString().padLeft(2, '0')}-'
    '${day.day.toString().padLeft(2, '0')}';
