import 'package:submersion/features/courses/domain/entities/course.dart';

/// Orders courses by [Course.listedDate]. A course not dated yet comes first
/// in either direction, as an undated trip does (issue #5677).
int compareCoursesByDate(Course a, Course b, {bool newestFirst = true}) {
  final first = a.listedDate, second = b.listedDate;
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
