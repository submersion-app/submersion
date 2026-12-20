part of '../app_database_migrations.dart';

/// A service record's optional time of day (v453, issue #5851).
extension ServiceTimeMigrations on AppDatabase {
  /// `service_records.service_time_minutes` (INTEGER, nullable): the
  /// wall-clock minutes after midnight the service was done, which the
  /// clocks count usage from. No backfill: an existing record states no
  /// time. Safe from both the v453 rung and the beforeOpen backstop.
  Future<void> _assertServiceTimeColumn() async {
    await _addColumnIfMissing(
      'service_records',
      'service_time_minutes',
      'INTEGER',
    );
  }
}
