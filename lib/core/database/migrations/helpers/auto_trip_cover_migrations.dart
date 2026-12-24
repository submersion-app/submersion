part of '../app_database_migrations.dart';

/// The automatic trip photo setting (issue #6062).
extension AutoTripCoverMigrations on AppDatabase {
  /// v481: diver_settings.auto_trip_cover. Not null, default 1, so a diver
  /// from before it has it on. Idempotent and column-guarded, so it is safe
  /// from both onUpgrade and beforeOpen.
  Future<void> _assertAutoTripCoverColumn() => _addColumnIfMissing(
    'diver_settings',
    'auto_trip_cover',
    'INTEGER NOT NULL DEFAULT 1',
  );
}
