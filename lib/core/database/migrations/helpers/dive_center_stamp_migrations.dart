part of '../app_database_migrations.dart';

/// A dive center's stamp (v485, issue #6013).
extension DiveCenterStampMigrations on AppDatabase {
  /// `dive_centers.stamp_svg` (v485). Nullable, no backfill: a center with no
  /// stamp leaves the PDF's stamp box empty, as every center did before. Safe
  /// from both the v485 rung and the beforeOpen backstop.
  Future<void> _assertDiveCenterStampColumn() =>
      _addColumnIfMissing('dive_centers', 'stamp_svg', 'TEXT');
}
