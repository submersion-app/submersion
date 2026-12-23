import 'package:submersion/features/trips/domain/entities/trip_course.dart';
import 'package:submersion/features/trips/domain/services/trip_course_days.dart';
import 'package:submersion/l10n/arb/app_localizations.dart';

/// What a trip says of [course]'s days, numbered from the start of [span] as
/// the itinerary numbers them: "Days 2 to 4, 6". Null on a trip with no
/// dates ([dated] false), which has no days to name.
String? tripCourseDayText(
  AppLocalizations l10n,
  TripCourse course,
  DaySpan? span, {
  required bool dated,
}) {
  if (!dated || span == null) return null;
  if (course.days.isEmpty) return l10n.trips_courses_noDays;
  final ranges = courseDayRanges(course.days, span);
  if (ranges.isEmpty) return l10n.trips_courses_daysOutside;
  final count = ranges.fold(0, (n, r) => n + r.to - r.from + 1);
  return l10n.trips_courses_days(
    count,
    [
      for (final r in ranges)
        // Two days next to each other read shorter as "2, 3".
        if (r.to - r.from > 1)
          l10n.trips_courses_dayRange(r.from, r.to)
        else
          for (var day = r.from; day <= r.to; day++) '$day',
    ].join(', '),
  );
}
