part of '../app_database_migrations.dart';

/// The site wish list of a trip.
extension TripSiteWishMigrations on AppDatabase {
  /// Idempotent creation of the v409 `trip_site_wishes` table, whose unique
  /// (trip, site) key also serves reads by trip, safe from both the v409
  /// rung and the beforeOpen backstop.
  Future<void> _assertTripSiteWishesTable() async {
    await Migrator(this).createTable(tripSiteWishes);
  }
}
