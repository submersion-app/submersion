import 'package:submersion/features/courses/domain/entities/course.dart';

/// The day a course is sorted by: its start or, for a completed course with
/// no recorded start, its completion. Null only for a course not dated yet.
DateTime? _sortDay(Course course) => course.startDate ?? course.completionDate;

/// Orders courses by date. A course not dated yet comes first in either
/// direction, as an undated trip does (issue #5677).
int compareCoursesByDate(Course a, Course b, {bool newestFirst = true}) {
  final first = _sortDay(a), second = _sortDay(b);
  if (first == null || second == null) {
    if (first == null && second == null) return 0;
    return first == null ? -1 : 1;
  }
  return newestFirst ? second.compareTo(first) : first.compareTo(second);
}

/// Courses not completed first, then [compareCoursesByDate], newest first.
int compareCoursesOpenFirst(Course a, Course b) {
  if (a.isCompleted != b.isCompleted) return a.isCompleted ? 1 : -1;
  return compareCoursesByDate(a, b);
}

/// [courses] with those not dated yet moved to the end, keeping the order
/// otherwise: a plan must not take the place of a course under way.
List<Course> undatedCoursesLast(List<Course> courses) => [
  ...courses.where((c) => !c.isUndated),
  ...courses.where((c) => c.isUndated),
];
