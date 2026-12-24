import 'package:uuid/uuid.dart';

import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/courses/domain/entities/course_instructor.dart';

/// The id of the entry made from a course's single-instructor columns
/// (issue #5728): by the v540 migration on every device, and by an upgraded
/// device reading a course an older version wrote. Deterministic, so every
/// device makes the same row and sync merges them into one.
///
/// The name string must never change once shipped.
String courseInstructorLegacyId(String courseId) => const Uuid().v5(
  Namespace.url.value,
  'submersion:course-instructor-legacy:$courseId',
);

/// The course's instructors: [stored] when it has any; otherwise, when the
/// course still carries a single instructor in its old columns (written by
/// an older version), that one as an Instructor entry; otherwise none.
List<CourseInstructor> courseInstructorsOrLegacy(
  Course course,
  List<CourseInstructor> stored,
) {
  if (stored.isNotEmpty) return stored;
  if (course.instructorId == null &&
      course.instructorName == null &&
      course.instructorNumber == null) {
    return const [];
  }
  return [
    CourseInstructor(
      id: courseInstructorLegacyId(course.id),
      courseId: course.id,
      buddyId: course.instructorId,
      name: course.instructorName,
      number: course.instructorNumber,
      createdAt: course.createdAt,
      updatedAt: course.updatedAt,
    ),
  ];
}
