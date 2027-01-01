part of '../app_database_migrations.dart';

/// The switch for the modeled buoyancy on a dive's page (v790, issue #6320).
extension ModeledBuoyancyMigrations on AppDatabase {
  /// `diver_settings.show_modeled_buoyancy`, defaulted on. No backfill. Safe
  /// from both the v790 rung and the beforeOpen backstop.
  Future<void> _assertShowModeledBuoyancyColumn() => _addColumnIfMissing(
    'diver_settings',
    'show_modeled_buoyancy',
    // The CHECK matches the constraint Drift gives a fresh install's boolean
    // column, so an upgraded database has the same schema.
    'INTEGER NOT NULL DEFAULT 1 CHECK (show_modeled_buoyancy IN (0, 1))',
  );
}
