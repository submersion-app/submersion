part of '../app_database_migrations.dart';

/// Whether the diver arranged the Dive Details cards (issue #5940).
extension DiveDetailOrderMigrations on AppDatabase {
  /// v458: diver_settings.dive_detail_order_customised. Not null, default 0,
  /// and never backfilled: a diver from before it is judged on read by
  /// whether the saved order is one of the shipped defaults, so no stored
  /// value is rewritten. Idempotent; called from the rung and the beforeOpen
  /// backstop.
  Future<void> _assertDiveDetailOrderCustomisedColumn() => _addColumnIfMissing(
    'diver_settings',
    'dive_detail_order_customised',
    'INTEGER NOT NULL DEFAULT 0',
  );
}
