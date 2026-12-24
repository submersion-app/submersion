import 'package:submersion/core/text/text_sort.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/trips/domain/entities/trip_course.dart';
import 'package:submersion/features/trips/domain/entities/trip_course_link.dart';
import 'package:submersion/features/trips/domain/services/trip_dive_days.dart';

/// Pure. The courses [tripId] shows (issue #5913): those in [links] and
/// those with a dive in [dives], each once, ordered by [_byFirstDay].
///
/// [links] and [dives] are the trip's and its side trips'; [courses] are the
/// active diver's, so another diver's link on a shared trip is left out.
List<TripCourse> mergeTripCourses({
  required String tripId,
  required List<Course> courses,
  required List<TripCourseLink> links,
  required List<CourseDiveDay> dives,
}) {
  final merged = <TripCourse>[];
  for (final course in courses) {
    final linked = [
      for (final l in links)
        if (l.courseId == course.id) l,
    ];
    final dived = [
      for (final d in dives)
        if (d.courseId == course.id) d,
    ];
    if (linked.isEmpty && dived.isEmpty) continue;
    // Where it was put says more than where it was dived.
    final homes = linked.isEmpty
        ? [for (final d in dived) d.tripId]
        : [for (final l in linked) l.tripId];
    merged.add(
      TripCourse(
        course: course,
        link: linked.where((l) => l.tripId == tripId).firstOrNull,
        chosenDays: {for (final l in linked) ...l.days.map(tripDay)},
        diveDays: {for (final d in dived) tripDay(d.day)},
        sideTripId: homes.contains(tripId) ? null : homes.first,
        fromDivesOnly: linked.isEmpty,
      ),
    );
  }
  return merged..sort(_byFirstDay);
}

/// Pure. Those of [courses] that run on the calendar day of [day].
List<TripCourse> coursesOnDay(List<TripCourse> courses, DateTime day) {
  final date = tripDay(day);
  return [
    for (final c in courses)
      if (c.days.contains(date)) c,
  ];
}

/// By first day, those with no day after, then by name; the id
/// last, so two courses alike in both keep one order.
int _byFirstDay(TripCourse a, TripCourse b) {
  final first = _firstDay(a), other = _firstDay(b);
  if (first != null && other != null && first != other) {
    return first.compareTo(other);
  }
  if ((first == null) != (other == null)) return first == null ? 1 : -1;
  final byName = compareTextForSort(a.course.name, b.course.name);
  return byName != 0 ? byName : a.course.id.compareTo(b.course.id);
}

DateTime? _firstDay(TripCourse course) =>
    course.days.isEmpty ? null : (course.days.toList()..sort()).first;
