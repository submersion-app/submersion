part of '../app_database_migrations.dart';

/// A plan's diluent cylinder that is also the bailout (v427, issue #5499).
extension DivePlanDiluentBailoutMigrations on AppDatabase {
  /// `dive_plan_tanks.diluent_also_bailout` (v427, issue #5499). Safe from
  /// both the v427 rung and the beforeOpen backstop.
  Future<void> _assertDiluentAlsoBailoutColumn() async {
    await _addColumnIfMissing(
      'dive_plan_tanks',
      'diluent_also_bailout',
      'INTEGER NOT NULL DEFAULT 0',
    );
  }
}
