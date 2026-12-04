part of '../app_database_migrations.dart';

/// The runtime a plan's own table prints (issue #5240). The column is
/// nullable and null means not stored yet, so no existing plan is
/// rewritten: the saved plans lists round its total until it is next saved.
extension PlanPrintedRuntimeMigrations on AppDatabase {
  /// v410: dive_plans.summary_printed_runtime_minutes. Idempotent; called
  /// from the rung and the beforeOpen backstop.
  Future<void> _assertPlanPrintedRuntimeColumn() async {
    if (!await _tableExists('dive_plans')) return;
    await _addColumnIfMissing(
      'dive_plans',
      'summary_printed_runtime_minutes',
      'INTEGER',
    );
  }
}
