part of '../app_database_migrations.dart';

/// Whether a species entry is a group (v478, issue #5692).
extension SpeciesGroupMigrations on AppDatabase {
  /// species.is_group: not null, default false, no backfill, since every
  /// entry before it is one species. Safe from both the v478 rung and the
  /// beforeOpen backstop, and a no-op when the table does not exist yet.
  Future<void> _assertSpeciesGroupColumn() async {
    await _addColumnIfMissing(
      'species',
      'is_group',
      'INTEGER NOT NULL DEFAULT 0',
    );
  }
}
