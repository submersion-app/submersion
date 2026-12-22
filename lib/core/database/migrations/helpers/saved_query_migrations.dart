part of '../app_database_migrations.dart';

/// v429 (issue #5510): saved searches the Refine sheet's old gas chips made.
extension SavedQueryMigrations on AppDatabase {
  /// [repairLegacyGasChipSavedQueries], guarded on the column, as the other
  /// helpers are, for migration fixtures that build only part of the schema.
  Future<void> _rewriteLegacyGasChipSavedQueries() async {
    if (await _columnExists('saved_queries', 'query_json')) {
      await repairLegacyGasChipSavedQueries(this);
    }
  }
}
