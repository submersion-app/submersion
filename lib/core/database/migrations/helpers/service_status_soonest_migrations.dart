part of '../app_database_migrations.dart';

/// The service cache's soonest dated clock (v416, issue #1713).
extension ServiceStatusSoonestMigrations on AppDatabase {
  /// `equipment_service_status.soonest_due_date`: nullable, no backfill,
  /// since the engine rewrites the cache. Safe from both the v416 rung and
  /// the beforeOpen backstop; skipped on a partial fixture with no cache
  /// table.
  Future<void> _assertServiceStatusSoonestColumn() async {
    if (!await _tableExists('equipment_service_status')) return;
    await _addColumnIfMissing(
      'equipment_service_status',
      'soonest_due_date',
      'INTEGER',
    );
  }
}
