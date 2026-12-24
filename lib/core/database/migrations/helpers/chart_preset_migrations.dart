part of '../app_database_migrations.dart';

/// A diver's named dive profile chart presets (issue #5504).
extension ChartPresetMigrations on AppDatabase {
  /// v600: the chart_presets table and its per-diver list index.
  /// Idempotent, so the beforeOpen backstop can run it on every open.
  /// Skipped on a partial fixture with no divers table to reference.
  Future<void> _assertChartPresetSchema() async {
    if (!await _tableExists('divers')) return;
    if (!await _tableExists('chart_presets')) {
      await Migrator(this).createTable(chartPresets);
    }
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_chart_presets_diver '
      'ON chart_presets(diver_id, sort_order)',
    );
  }
}
