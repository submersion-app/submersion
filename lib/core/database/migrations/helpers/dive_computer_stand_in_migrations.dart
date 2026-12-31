part of '../app_database_migrations.dart';

/// A dive computer's sidemount stand-in setting (v426, issue #5484).
extension DiveComputerStandInMigrations on AppDatabase {
  /// `dive_computers.sidemount_stand_in`, `stand_in_real_slot` and
  /// `stand_in_left_slot` (v426, issue #5484). Safe from both the v426 rung
  /// and the beforeOpen backstop.
  Future<void> _assertDiveComputerStandInColumns() async {
    await _addColumnIfMissing(
      'dive_computers',
      'sidemount_stand_in',
      'INTEGER NOT NULL DEFAULT 0',
    );
    await _addColumnIfMissing(
      'dive_computers',
      'stand_in_real_slot',
      'INTEGER NOT NULL DEFAULT 0',
    );
    await _addColumnIfMissing(
      'dive_computers',
      'stand_in_left_slot',
      'INTEGER NOT NULL DEFAULT 0',
    );
  }
}
