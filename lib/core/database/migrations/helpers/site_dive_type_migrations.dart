part of '../app_database_migrations.dart';

/// Dive types from the site (v422, issue #2026).
extension SiteDiveTypeMigrations on AppDatabase {
  /// Idempotent creation of the `site_type_dive_types` table, whose unique
  /// (diver, site type, dive type) key also serves reads by diver, safe from
  /// both the v422 rung and the beforeOpen backstop.
  Future<void> _assertSiteTypeDiveTypesTable() async {
    await Migrator(this).createTable(siteTypeDiveTypes);
  }

  /// `dive_sites.dive_type_ids`, a site's own dive type list. Nullable, so
  /// an older peer omits it and a site from before follows its types.
  Future<void> _assertSiteDiveTypeIdsColumn() async {
    await _addColumnIfMissing('dive_sites', 'dive_type_ids', 'TEXT');
  }
}
