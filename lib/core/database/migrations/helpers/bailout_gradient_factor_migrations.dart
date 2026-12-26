part of '../app_database_migrations.dart';

/// Gradient factors of a loop plan's open-circuit bailout (v730, issue
/// #5924).
extension BailoutGradientFactorMigrations on AppDatabase {
  /// The diver's switch and pair on `diver_settings`, off by default so no
  /// existing bailout changes, and a plan's own pair on `dive_plans`, null
  /// to follow the diver's. Safe from both the v730 rung and the beforeOpen
  /// backstop.
  Future<void> _assertBailoutGradientFactorColumns() async {
    await _addColumnIfMissing(
      'diver_settings',
      'planner_bailout_gf_enabled',
      'INTEGER NOT NULL DEFAULT 0 CHECK (planner_bailout_gf_enabled IN (0, 1))',
    );
    await _addColumnIfMissing(
      'diver_settings',
      'planner_bailout_gf_low',
      'INTEGER NOT NULL DEFAULT 100',
    );
    await _addColumnIfMissing(
      'diver_settings',
      'planner_bailout_gf_high',
      'INTEGER NOT NULL DEFAULT 100',
    );
    await _addColumnIfMissing('dive_plans', 'bailout_gf_low', 'INTEGER');
    await _addColumnIfMissing('dive_plans', 'bailout_gf_high', 'INTEGER');
  }
}
