part of '../app_database_migrations.dart';

/// When a dive center is open (v481, issue #4667).
extension DiveCenterOpeningHoursMigrations on AppDatabase {
  /// `dive_centers.opening_hours` (v481), the JSON a dive site's hours use.
  /// Nullable, no backfill: a center from before has no hours recorded. Safe
  /// from both the v481 rung and the beforeOpen backstop.
  Future<void> _assertDiveCenterOpeningHoursColumn() =>
      _addColumnIfMissing('dive_centers', 'opening_hours', 'TEXT');
}
