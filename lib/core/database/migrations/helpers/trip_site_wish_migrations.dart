part of '../app_database_migrations.dart';

/// The site wish list of a trip.
extension TripSiteWishMigrations on AppDatabase {
  /// Idempotent creation of the v397 `trip_site_wishes` table and its trip
  /// index, safe from both the v397 rung and the beforeOpen backstop.
  Future<void> _assertTripSiteWishesTable() async {
    await Migrator(this).createTable(tripSiteWishes);
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_trip_site_wishes_trip '
      'ON trip_site_wishes (trip_id)',
    );
  }
}
