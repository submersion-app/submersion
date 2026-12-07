part of '../app_database_migrations.dart';

/// A visibility scale per water type (v422, issue #5212).
extension VisibilityScaleWaterTypeMigrations on AppDatabase {
  /// The fresh and brackish visibility scale columns on `diver_settings`:
  /// a preset (TEXT) and three custom thresholds (REAL) each, all nullable.
  /// No backfill: a null preset reads as "Same as salt". Safe from both the
  /// v422 rung and the beforeOpen backstop.
  Future<void> _assertVisibilityScaleWaterTypeColumns() async {
    for (final water in const ['fresh', 'brackish']) {
      await _addColumnIfMissing(
        'diver_settings',
        'visibility_scale_${water}_preset',
        'TEXT',
      );
      for (final band in const ['excellent', 'good', 'moderate']) {
        await _addColumnIfMissing(
          'diver_settings',
          'visibility_scale_${water}_${band}_m',
          'REAL',
        );
      }
    }
  }
}
