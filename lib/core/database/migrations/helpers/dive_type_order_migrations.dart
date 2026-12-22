part of '../app_database_migrations.dart';

/// Each diver's own order of dive types (v420, issue #5418).
extension DiveTypeOrderMigrations on AppDatabase {
  /// `diver_settings.dive_type_order` (TEXT, nullable): a JSON list of dive
  /// type ids in the diver's order. No backfill: null reads as alphabetical.
  /// Safe from both the v420 rung and the beforeOpen backstop.
  Future<void> _assertDiveTypeOrderColumn() async {
    await _addColumnIfMissing('diver_settings', 'dive_type_order', 'TEXT');
  }
}
