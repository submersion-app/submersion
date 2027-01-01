part of '../app_database_migrations.dart';

/// The chart overlay switches every map's layers menu shows (v415, issue
/// #5356).
extension MapOverlayMigrations on AppDatabase {
  /// The two `diver_settings` columns (v415, issue #5356): seamarks and
  /// NOAA charts, both defaulted off. No backfill. Safe from both the v415
  /// rung and the beforeOpen backstop.
  Future<void> _assertMapOverlayColumns() async {
    // The CHECK matches the constraint Drift gives a fresh install's boolean
    // column, so an upgraded database has the same schema.
    await _addColumnIfMissing(
      'diver_settings',
      'map_seamarks',
      'INTEGER NOT NULL DEFAULT 0 CHECK (map_seamarks IN (0, 1))',
    );
    await _addColumnIfMissing(
      'diver_settings',
      'map_noaa_charts',
      'INTEGER NOT NULL DEFAULT 0 CHECK (map_noaa_charts IN (0, 1))',
    );
  }
}
