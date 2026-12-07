part of '../app_database_migrations.dart';

/// A swell band picked instead of a height (v425, issue #5197).
extension DiveSwellRangeMigrations on AppDatabase {
  /// `dives.swell_min_meters` and `dives.swell_max_meters` (REAL, nullable).
  /// No backfill: a dive with a height keeps it. Idempotent, so the ladder
  /// rung and the beforeOpen backstop can both call it.
  Future<void> _assertSwellRangeColumns() async {
    await _addColumnIfMissing('dives', 'swell_min_meters', 'REAL');
    await _addColumnIfMissing('dives', 'swell_max_meters', 'REAL');
  }
}
