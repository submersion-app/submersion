part of '../app_database_migrations.dart';

/// Whether a dive computer is only a backup (v840, issue #6410).
extension DiveComputerBackupMigrations on AppDatabase {
  /// `dive_computers.is_backup` (v840, issue #6410). Safe from both the v840
  /// rung and the beforeOpen backstop.
  Future<void> _assertDiveComputerBackupColumn() => _addColumnIfMissing(
    'dive_computers',
    'is_backup',
    'INTEGER NOT NULL DEFAULT 0',
  );
}
