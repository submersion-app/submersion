part of '../app_database_migrations.dart';

/// Notes pinned to points of a plan's profile (v428, issue #3533).
extension DivePlanAnnotationsMigrations on AppDatabase {
  /// `dive_plans.annotations_json` (v428, issue #3533). Safe from both the
  /// v428 rung and the beforeOpen backstop.
  Future<void> _assertPlanAnnotationsColumn() async {
    await _addColumnIfMissing('dive_plans', 'annotations_json', 'TEXT');
  }
}
