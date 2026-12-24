part of '../app_database_migrations.dart';

/// The courses a diver takes on a trip.
extension TripCourseMigrations on AppDatabase {
  /// Idempotent creation of the v478 `trip_courses` table, whose unique
  /// (trip, course) key also serves reads by trip, safe from both the v478
  /// rung and the beforeOpen backstop.
  Future<void> _assertTripCoursesTable() async {
    await Migrator(this).createTable(tripCourses);
  }
}
