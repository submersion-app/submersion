part of '../app_database_migrations.dart';

/// The dives and the course of a trip cost line (issue #5959).
extension TripCostDiveMigrations on AppDatabase {
  /// v466: trip_costs.dives_each and trip_costs.course_id, both nullable and
  /// not backfilled, and the trip_cost_dives table with its lookup indexes.
  /// Safe from both the rung and the beforeOpen backstop. Idempotent.
  Future<void> _assertTripCostDivesSchema() async {
    if (!await _tableExists('trip_costs')) return;
    await _addColumnIfMissing('trip_costs', 'dives_each', 'INTEGER');
    await _addColumnIfMissing(
      'trip_costs',
      'course_id',
      'TEXT REFERENCES courses (id) ON DELETE SET NULL',
    );
    if (!await _tableExists('trip_cost_dives')) {
      await Migrator(this).createTable(tripCostDives);
    }
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_trip_cost_dives_trip_cost '
      'ON trip_cost_dives (trip_cost_id)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_trip_cost_dives_dive '
      'ON trip_cost_dives (dive_id)',
    );
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_trip_costs_course '
      'ON trip_costs (course_id)',
    );
  }
}
