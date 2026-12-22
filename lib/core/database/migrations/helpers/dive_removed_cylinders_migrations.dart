part of '../app_database_migrations.dart';

/// The cylinders a diver removed from a dive (v432, issue #5520).
extension DiveRemovedCylindersMigrations on AppDatabase {
  /// `dives.removed_cylinders` (v432). Nullable, no backfill: a dive's first
  /// resync or re-parse after the update records what it finds. Idempotent,
  /// so the ladder and the beforeOpen backstop can both call it.
  Future<void> _assertDiveRemovedCylindersColumn() =>
      _addColumnIfMissing('dives', 'removed_cylinders', 'TEXT');
}
