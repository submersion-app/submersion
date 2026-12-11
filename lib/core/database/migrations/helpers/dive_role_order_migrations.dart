part of '../app_database_migrations.dart';

/// Each diver's own order of dive roles (v437, issue #5581).
extension DiveRoleOrderMigrations on AppDatabase {
  /// `diver_settings.dive_role_order` (TEXT, nullable): a JSON list of dive
  /// role ids in the diver's order. No backfill: null reads as the default
  /// order. Safe from both the v437 rung and the beforeOpen backstop.
  Future<void> _assertDiveRoleOrderColumn() async {
    await _addColumnIfMissing('diver_settings', 'dive_role_order', 'TEXT');
  }
}
