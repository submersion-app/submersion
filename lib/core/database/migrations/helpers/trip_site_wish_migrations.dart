part of '../app_database_migrations.dart';

/// The site wish list of a trip.
extension TripSiteWishMigrations on AppDatabase {
  /// Idempotent creation of the v409 `trip_site_wishes` table, its trip
  /// index and its unique (trip, site) index, safe from both the v409 rung
  /// and the beforeOpen backstop.
  Future<void> _assertTripSiteWishesTable() async {
    await Migrator(this).createTable(tripSiteWishes);
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_trip_site_wishes_trip '
      'ON trip_site_wishes (trip_id)',
    );
    await customStatement(
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_trip_site_wishes_pair '
      'ON trip_site_wishes (trip_id, site_id)',
    );
  }
}
