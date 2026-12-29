part of '../app_database_migrations.dart';

/// Found divers the diver asked not to be asked about (issue #5887).
extension MediaDiverDismissalMigrations on AppDatabase {
  /// v462: the media_diver_dismissals table and its lookup index.
  /// Idempotent.
  Future<void> _assertMediaDiverDismissalSchema() async {
    if (!await _tableExists('media_diver_dismissals')) {
      await Migrator(this).createTable(mediaDiverDismissals);
    }
    await customStatement(
      'CREATE INDEX IF NOT EXISTS idx_media_diver_dismissals_media '
      'ON media_diver_dismissals (media_id)',
    );
  }

  /// v468: a dismissed diver's moment in a video. Idempotent.
  Future<void> _assertMediaDiverDismissalVideoPosition() async {
    await _assertMediaDiverDismissalSchema();
    await _addColumnIfMissing(
      'media_diver_dismissals',
      'video_position_ms',
      'INTEGER',
    );
  }
}
