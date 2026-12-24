import 'package:uuid/uuid.dart';

import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/courses/domain/entities/course_instructor.dart';

/// The id of the entry a course's single-instructor columns stand for (issue
/// #5728): made by the v610 migration on every device, by an upgraded device
/// reading a course an older version wrote, and by a save of the entry those
/// columns copy ([withCourseInstructorLegacyId]). Deterministic, so every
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

/// [entries] of course [courseId] with the first Instructor, whom the old
/// columns copy, under [courseInstructorLegacyId]. A device upgraded later
/// makes an entry from those columns under that id, and the two must be one
/// row. Unchanged when an entry already has the id, or when the Instructor
/// is stored under another ([storedIds]): a row keeps its id.
List<CourseInstructor> withCourseInstructorLegacyId(
  String courseId,
  List<CourseInstructor> entries, {
  Set<String> storedIds = const {},
}) {
  final legacyId = courseInstructorLegacyId(courseId);
  final lead = courseInstructorRepresentative(entries);
  if (lead == null ||
      storedIds.contains(lead.id) ||
      entries.any((e) => e.id == legacyId)) {
    return entries;
  }
  return [
    for (final e in entries) e.id == lead.id ? e.copyWith(id: legacyId) : e,
  ];
}

/// [course] with its instructors: [stored], or the one its old columns name
/// ([courseInstructorsOrLegacy]). With any stored, the single-instructor
/// values copy the first Instructor among them, not the old columns: a sync
/// settles a course and its entries on clocks of their own, so the columns
/// can name somebody the list no longer does.
Course courseWithInstructors(Course course, List<CourseInstructor> stored) {
  final instructors = courseInstructorsOrLegacy(course, stored);
  if (stored.isEmpty) return course.copyWith(instructors: instructors);
  final lead = courseInstructorRepresentative(stored);
  return course.copyWith(
    instructors: instructors,
    clearInstructor: true,
    instructorId: lead?.buddyId,
    instructorName: lead?.name,
    instructorNumber: lead?.number,
  );
}
