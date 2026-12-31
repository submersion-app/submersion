part of '../app_database_migrations.dart';

/// What launch remembers about the last full check (issue #6053).
extension OpenCheckMigrations on AppDatabase {
  /// v465: the device-local open_check table. Idempotent.
  Future<void> _assertOpenCheckSchema() async {
    if (!await _tableExists('open_check')) {
      await Migrator(this).createTable(openCheck);
    }
  }
}
