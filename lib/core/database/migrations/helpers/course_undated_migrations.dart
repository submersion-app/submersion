part of '../app_database_migrations.dart';

/// Courses without dates (issue #5677, v521). Idempotent so it is safe as
/// both the migration rung and the beforeOpen backstop.
extension UndatedCourseMigrations on AppDatabase {
  Future<void> _assertUndatedCoursesSchema() async {
    // Existing courses retain their dates; only the NOT NULL constraint is
    // removed so a new course can be planned before it is scheduled.
    await _dropNotNullByRebuild('courses', const {'start_date': 'INTEGER'});
  }
}
