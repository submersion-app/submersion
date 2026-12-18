part of '../app_database_migrations.dart';

/// Archived certifications (v438, issue #5601).
extension CertificationArchiveMigrations on AppDatabase {
  /// `certifications.is_archived`, defaulted off so every existing card stays
  /// active. No backfill. Safe from both the v438 rung and the beforeOpen
  /// backstop.
  Future<void> _assertCertificationArchiveColumn() =>
      // The CHECK matches the constraint Drift gives a fresh install's
      // boolean column, so an upgraded database has the same schema.
      _addColumnIfMissing(
        'certifications',
        'is_archived',
        'INTEGER NOT NULL DEFAULT 0 CHECK (is_archived IN (0, 1))',
      );
}
