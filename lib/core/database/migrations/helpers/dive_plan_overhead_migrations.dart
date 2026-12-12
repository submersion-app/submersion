part of '../app_database_migrations.dart';

/// The overhead (cave) settings of a plan (v435, issue #5534).
extension DivePlanOverheadMigrations on AppDatabase {
  /// `dive_plans.overhead_json` (v435, issue #5534). Safe from both the v435
  /// rung and the beforeOpen backstop.
  Future<void> _assertPlanOverheadColumn() async {
    await _addColumnIfMissing('dive_plans', 'overhead_json', 'TEXT');
  }
}
