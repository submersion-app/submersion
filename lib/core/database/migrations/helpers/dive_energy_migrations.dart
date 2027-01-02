part of '../app_database_migrations.dart';

extension DiveEnergyMigrations on AppDatabase {
  /// Idempotent creation for the active-energy ledger and export receipts.
  Future<void> _assertDiveEnergyTables() async {
    await Migrator(this).createTable(diveEnergyRecords);
    await Migrator(this).createTable(diveEnergyExports);
  }
}
