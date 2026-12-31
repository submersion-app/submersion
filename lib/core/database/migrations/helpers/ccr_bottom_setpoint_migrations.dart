part of '../app_database_migrations.dart';

/// CCR bottom-segment setpoint switch (v796, issue #6259).
extension CcrBottomSetpointMigrations on AppDatabase {
  Future<void> _assertCcrBottomSetpointColumn() async {
    await _addColumnIfMissing(
      'dive_plans',
      'setpoint_switch_at_bottom',
      'INTEGER NOT NULL DEFAULT 0',
    );
    await _addColumnIfMissing(
      'dive_plans',
      'setpoint_switch_segment_id',
      'TEXT',
    );
  }
}
