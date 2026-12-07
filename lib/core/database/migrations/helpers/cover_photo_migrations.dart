part of '../app_database_migrations.dart';

/// The cover photo columns on sites, dives and trips (issue #2023).
extension CoverPhotoMigrations on AppDatabase {
  /// v423: `cover_media_id` on `dive_sites`, `dives` and `trips`, the photo
  /// the diver chose to stand for the record. Nullable, no backfill, no
  /// foreign key. Called from the v423 rung and from the beforeOpen
  /// backstop; a table absent from a minimal test fixture is skipped.
  Future<void> _assertCoverMediaColumns() async {
    for (final table in const ['dive_sites', 'dives', 'trips']) {
      final cols = await customSelect("PRAGMA table_info('$table')").get();
      if (cols.isEmpty) continue;
      final names = cols.map((c) => c.read<String>('name')).toSet();
      if (!names.contains('cover_media_id')) {
        await customStatement(
          'ALTER TABLE $table ADD COLUMN cover_media_id TEXT',
        );
      }
    }
  }
}
