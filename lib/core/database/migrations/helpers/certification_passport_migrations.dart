part of '../app_database_migrations.dart';

/// The diver passport's choice of certifications (v810).
extension CertificationPassportMigrations on AppDatabase {
  /// `certifications.show_in_passport`, defaulted on so every existing card
  /// stays in the passport. No backfill. Safe from both the v810 rung and the
  /// beforeOpen backstop.
  Future<void> _assertCertificationPassportColumn() =>
      // The CHECK matches the constraint Drift gives a fresh install's
      // boolean column, so an upgraded database has the same schema.
      _addColumnIfMissing(
        'certifications',
        'show_in_passport',
        'INTEGER NOT NULL DEFAULT 1 CHECK (show_in_passport IN (0, 1))',
      );
}
