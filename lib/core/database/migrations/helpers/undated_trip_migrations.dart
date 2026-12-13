part of '../app_database_migrations.dart';

/// Trips without dates (issue #5287, v441). Idempotent, so it serves as the
/// rung and the beforeOpen backstop.
extension UndatedTripMigrations on AppDatabase {
  Future<void> _assertUndatedTripsSchema() async {
    // A trip may have no dates until it is booked. The rebuild keeps every
    // row, index and trigger, and is a no-op once both columns are
    // nullable.
    await _dropNotNullByRebuild('trips', const {
      'start_date': 'INTEGER',
      'end_date': 'INTEGER',
    });
    // The template's due offset, kept beside the due date it produced, so
    // an item applied to an undated trip gets its due date once the trip
    // is dated. Existing rows stay null: their due dates stand.
    await _addMissingColumns('trip_checklist_items', {
      'due_offset_days': 'INTEGER',
    });
  }

  /// Test hook: re-assert the v441 schema on demand, to prove it is
  /// idempotent.
  Future<void> assertUndatedTripsSchemaForTest() => _assertUndatedTripsSchema();
}
