part of '../app_database_migrations.dart';

/// A diver's saved views of the Insights map (issue #6431).
extension InsightsMapViewMigrations on AppDatabase {
  /// Creates insights_map_views when it is missing. No index: a diver has a
  /// handful of views.
  Future<void> _assertInsightsMapViewSchema() async {
    if (!await _tableExists('divers')) return;
    if (await _tableExists('insights_map_views')) return;
    await Migrator(this).createTable(insightsMapViews);
  }
}
