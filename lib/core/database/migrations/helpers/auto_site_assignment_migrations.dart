part of '../app_database_migrations.dart';

/// The switches for linking a downloaded dive to the nearest own site
/// (v700, issue #5967).
extension AutoSiteAssignmentMigrations on AppDatabase {
  /// `diver_settings.auto_assign_site_on_download` and
  /// `diver_settings.use_phone_location_for_site`, both defaulted on. No
  /// backfill. Safe from both the v700 rung and the beforeOpen backstop.
  Future<void> _assertAutoSiteAssignmentColumns() async {
    // The CHECKs match the constraint Drift gives a fresh install's boolean
    // columns, so an upgraded database has the same schema.
    await _addColumnIfMissing(
      'diver_settings',
      'auto_assign_site_on_download',
      'INTEGER NOT NULL DEFAULT 1 '
          'CHECK (auto_assign_site_on_download IN (0, 1))',
    );
    await _addColumnIfMissing(
      'diver_settings',
      'use_phone_location_for_site',
      'INTEGER NOT NULL DEFAULT 1 '
          'CHECK (use_phone_location_for_site IN (0, 1))',
    );
  }
}
