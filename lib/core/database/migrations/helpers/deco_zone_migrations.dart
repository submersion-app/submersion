part of '../app_database_migrations.dart';

/// The default visibility and the palette colour of the deco zone line on the
/// dive profile (v410, issue #5275).
extension DecoZoneMigrations on AppDatabase {
  /// The two `diver_settings` columns (v410, issue #5275): visibility
  /// defaulted off, colour null (the metric's default). No backfill. Safe
  /// from both the v410 rung and the beforeOpen backstop.
  Future<void> _assertDecoZoneColumns() async {
    // The CHECK matches the constraint Drift gives a fresh install's boolean
    // column, so an upgraded database has the same schema.
    await _addColumnIfMissing(
      'diver_settings',
      'default_show_deco_zone',
      'INTEGER NOT NULL DEFAULT 0 CHECK (default_show_deco_zone IN (0, 1))',
    );
    await _addColumnIfMissing(
      'diver_settings',
      'profile_color_deco_zone',
      'INTEGER',
    );
  }
}
