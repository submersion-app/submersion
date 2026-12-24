part of '../app_database_migrations.dart';

/// Everyone who taught a course (issue #5728).
extension CourseInstructorMigrations on AppDatabase {
  /// v580: the course_instructors table and its lookup index. Idempotent, so
  /// the ladder and the beforeOpen backstop can both call it.
  Future<void> _assertCourseInstructorSchema() async {
    if (!await _tableExists('course_instructors')) {
      await Migrator(this).createTable(courseInstructors);
    }
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_course_instructors_course '
      'ON course_instructors (course_id)',
    );
  }

  /// v580: each course's single instructor (courses.instructor_*) as its
  /// first entry, role Instructor. The id is courseInstructorLegacyId and the
  /// timestamps are the course's own, so every device running the rung makes
  /// the same row; insert-or-ignore makes a repeat a no-op. The old columns
  /// stay as they are. Run by the rung only, never by beforeOpen: a repeat
  /// after the diver removed the entry could bring its id back.
  Future<void> _seedCourseInstructorsFromLegacy() async {
    // A test database built at an old version may have no courses table, or
    // one without the columns this reads: nothing to move then.
    for (final column in const [
      'instructor_id',
      'instructor_name',
      'instructor_number',
      'created_at',
      'updated_at',
    ]) {
      if (!await _columnExists('courses', column)) return;
    }
    final rows = await customSelect(
      'SELECT id, instructor_id, instructor_name, instructor_number, '
      'created_at, updated_at FROM courses '
      'WHERE instructor_id IS NOT NULL OR instructor_name IS NOT NULL '
      'OR instructor_number IS NOT NULL',
    ).get();
    for (final row in rows) {
      final courseId = row.read<String>('id');
      await customStatement(
        'INSERT OR IGNORE INTO course_instructors (id, course_id, buddy_id, '
        "name, number, role, sort_order, created_at, updated_at) "
        "VALUES (?, ?, ?, ?, ?, 'instructor', 0, ?, ?)",
        [
          courseInstructorLegacyId(courseId),
          courseId,
          row.readNullable<String>('instructor_id'),
          row.readNullable<String>('instructor_name'),
          row.readNullable<String>('instructor_number'),
          row.read<int>('created_at'),
          row.read<int>('updated_at'),
        ],
      );
    }
  }

  /// Test-only wrapper. The seed runs only on upgrade, so a test needs a
  /// direct handle to prove a repeat adds nothing.
  Future<void> seedCourseInstructorsFromLegacyForTesting() =>
      _seedCourseInstructorsFromLegacy();
}
