import 'package:uuid/uuid.dart';

import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/courses/data/repositories/course_repository.dart';
import 'package:submersion/features/courses/domain/entities/course.dart';
import 'package:submersion/features/courses/domain/entities/course_instructor.dart';

/// One course instructor at a time, for an agent write (issue #5728). Each
/// reads the course, edits its list and saves it through updateCourse, so
/// the clocks, tombstones and single-instructor copy follow as for the
/// course page.
extension CourseInstructorEdits on CourseRepository {
  /// Adds [entry] to the end of [courseId]'s instructors; returns its id.
  /// Throws [StateError] when the course is gone.
  Future<String> addInstructor(String courseId, CourseInstructor entry) async {
    final course = await getCourseById(courseId);
    if (course == null) {
      throw StateError('No course found with id "$courseId"');
    }
    final id = entry.id.isEmpty ? const Uuid().v4() : entry.id;
    await updateCourse(
      course.copyWith(
        instructors: [
          ...course.instructors,
          entry.copyWith(id: id, courseId: courseId),
        ],
      ),
    );
    return id;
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

  /// The course stored instructor [id] belongs to; null when no such row.
  Future<Course?> _courseOfInstructor(String id) async {
    final db = DatabaseService.instance.database;
    final row = await (db.select(
      db.courseInstructors,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    return row == null ? null : getCourseById(row.courseId);
  }
}
