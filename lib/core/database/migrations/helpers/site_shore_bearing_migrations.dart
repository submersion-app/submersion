part of '../app_database_migrations.dart';

/// A dive site's bearing to shore (v480, issue #5686).
extension SiteShoreBearingMigrations on AppDatabase {
  /// `dive_sites.shore_bearing_deg`, the magnetic bearing from the water
  /// back to shore. Nullable, so an older peer omits it and a site from
  /// before has none. Safe from both the v480 rung and the beforeOpen
  /// backstop.
  Future<void> _assertSiteShoreBearingColumn() async {
    await _addColumnIfMissing('dive_sites', 'shore_bearing_deg', 'REAL');
  }
}
