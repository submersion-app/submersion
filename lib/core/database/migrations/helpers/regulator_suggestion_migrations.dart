part of '../app_database_migrations.dart';

/// The tank editor's regulator suggestion switch (v434, issue #5569).
extension RegulatorSuggestionMigrations on AppDatabase {
  /// `diver_settings.suggest_regulator_from_last_dive`, defaulted on so every
  /// existing diver keeps the suggestion. No backfill. Safe from both the
  /// v434 rung and the beforeOpen backstop.
  Future<void> _assertRegulatorSuggestionColumn() =>
      // The CHECK matches the constraint Drift gives a fresh install's
      // boolean column, so an upgraded database has the same schema.
      _addColumnIfMissing(
        'diver_settings',
        'suggest_regulator_from_last_dive',
        'INTEGER NOT NULL DEFAULT 1 '
            'CHECK (suggest_regulator_from_last_dive IN (0, 1))',
      );
}
