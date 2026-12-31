part of '../app_database_migrations.dart';

/// What a course cost (v460, issue #5912).
extension CourseCostMigrations on AppDatabase {
  /// courses.cost and courses.cost_currency, both nullable, no backfill.
  /// Safe from both the v460 rung and the beforeOpen backstop, and a no-op
  /// when the table does not exist yet.
  Future<void> _assertCourseCostColumns() async {
    await _addColumnIfMissing('courses', 'cost', 'REAL');
    await _addColumnIfMissing('courses', 'cost_currency', 'TEXT');
  }
}
