part of '../app_database_migrations.dart';

/// CCR ascent setpoint stages (v670, issue #5923).
extension CcrAscentSetpointStageMigrations on AppDatabase {
  /// `diver_settings.ccr_ascent_setpoint_stages` and
  /// `dive_plans.ascent_setpoint_stages`, both nullable JSON text, no
  /// backfill: an existing diver has no stages, an existing plan follows the
  /// diver's. Safe from both the v670 rung and the beforeOpen backstop.
  Future<void> _assertCcrAscentSetpointStageColumns() async {
    await _addColumnIfMissing(
      'diver_settings',
      'ccr_ascent_setpoint_stages',
      'TEXT',
    );
    await _addColumnIfMissing('dive_plans', 'ascent_setpoint_stages', 'TEXT');
  }
}
