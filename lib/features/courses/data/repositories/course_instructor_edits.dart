import 'package:uuid/uuid.dart';

import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/courses/data/repositories/course_repository.dart';
import 'package:submersion/features/courses/domain/course_instructor_ids.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/courses/domain/entities/course_instructor.dart';

/// One course instructor at a time, for an agent write (issue #5728). Each
/// reads the course, edits its list and saves it through updateCourse, so
/// the clocks, tombstones and single-instructor copy follow as for the
/// course page.
extension CourseInstructorEdits on CourseRepository {
  /// Adds [entry] to the end of [courseId]'s instructors. Returns the id it
  /// is stored under, which a course's first Instructor does not choose
  /// ([withCourseInstructorLegacyId]). Throws [StateError] when the course is
  /// gone.
  Future<String> addInstructor(String courseId, CourseInstructor entry) async {
    final course = await getCourseById(courseId);
    if (course == null) {
      throw StateError('No course found with id "$courseId"');
    }
    final id = entry.id.isEmpty ? const Uuid().v4() : entry.id;
    final instructors = withCourseInstructorLegacyId(
      courseId,
      [...course.instructors, entry.copyWith(id: id, courseId: courseId)],
      storedIds: {for (final e in course.instructors) e.id},
    );
    await updateCourse(course.copyWith(instructors: instructors));
    return instructors.last.id;
  }

  /// Applies [change] to instructor [id]. Returns whether it exists.
  Future<bool> updateInstructor(
    String id,
    CourseInstructor Function(CourseInstructor) change,
  ) async {
    final course = await _courseOfInstructor(id);
    if (course == null) return false;
    await updateCourse(
      course.copyWith(
        instructors: [
          for (final e in course.instructors) e.id == id ? change(e) : e,
        ],
      ),
    );
    return true;
  }

  /// Removes instructor [id]. Returns whether it existed.
  Future<bool> removeInstructor(String id) async {
    final course = await _courseOfInstructor(id);
    if (course == null) return false;
    await updateCourse(
      course.copyWith(
        instructors: [
          for (final e in course.instructors)
            if (e.id != id) e,
        ],
      ),
    );
    return true;
  }

  /// The course instructor [id] belongs to, stored or only read from the old
  /// columns; null when there is no such instructor.
  Future<Course?> _courseOfInstructor(String id) async {
    final db = DatabaseService.instance.database;
    final row = await (db.select(
      db.courseInstructors,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    final courseId =
        row?.courseId ?? (await coursesOfUnstoredInstructors([id]))[id];
    return courseId == null ? null : getCourseById(courseId);
  }

  /// The course of each of [ids] that names an instructor with no row yet:
  /// one a course written by an older version shows from its old columns
  /// ([courseInstructorsOrLegacy]). An id that names none is absent.
  Future<Map<String, String>> coursesOfUnstoredInstructors(
    Iterable<String> ids,
  ) async {
    final wanted = ids.toSet();
    if (wanted.isEmpty) return const {};
    final rows = await DatabaseService.instance.database
        .customSelect(
          'SELECT c.id FROM courses c '
          'WHERE (c.instructor_id IS NOT NULL OR c.instructor_name IS NOT NULL '
          'OR c.instructor_number IS NOT NULL) AND NOT EXISTS '
          '(SELECT 1 FROM course_instructors e WHERE e.course_id = c.id)',
        )
        .get();
    final courseIds = [for (final row in rows) row.read<String>('id')];
    final byInstructor = {
      for (final id in courseIds) courseInstructorLegacyId(id): id,
    };
    return {for (final id in wanted) id: ?byInstructor[id]};
  }
}
