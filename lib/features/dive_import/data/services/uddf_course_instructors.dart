import 'package:uuid/uuid.dart';

import 'package:submersion/features/courses/domain/entities/course_instructor.dart';

/// A course's instructors from a parsed UDDF course (issue #5728): its
/// `instructors` list when the file has one, each linked to the buddy its
/// ref maps to; otherwise its single instructor as one Instructor entry.
/// Every entry gets a fresh id.
List<CourseInstructor> uddfCourseInstructors(
  Map<String, dynamic> courseData, {
  required String courseId,
  required Map<String, String> buddyIdMapping,
  required String? singleBuddyId,
  required DateTime now,
}) {
  const uuid = Uuid();
  CourseInstructor entry({
    required int sortOrder,
    String? role,
    String? name,
    String? number,
    String? buddyId,
  }) => CourseInstructor(
    id: uuid.v4(),
    courseId: courseId,
    buddyId: buddyId,
    name: name,
    number: number,
    role: CourseInstructorRole.fromSlug(role),
    sortOrder: sortOrder,
    createdAt: now,
    updatedAt: now,
  );

  final list = courseData['instructors'];
  if (list is List) {
    return [
      for (final (i, raw) in list.whereType<Map>().indexed)
        entry(
          sortOrder: i,
          role: raw['role'] as String?,
          name: raw['name'] as String?,
          number: raw['number'] as String?,
          buddyId: buddyIdMapping[raw['buddyRef']],
        ),
    ].where((e) => !e.isBlank).toList();
  }
  final single = entry(
    sortOrder: 0,
    name: courseData['instructorName'] as String?,
    number: courseData['instructorNumber'] as String?,
    buddyId: singleBuddyId,
  );
  return single.isBlank ? const [] : [single];
}
