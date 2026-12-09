part of '../app_database_migrations.dart';

/// The records a photo, video or document belongs to (issue #5272).
extension OwnerLinkMigrations on AppDatabase {
  /// v433: the media_owner_links and document_owner_links tables and an
  /// index per owner column. The unique (item, owner) pairs are part of the
  /// tables. Idempotent; a partial fixture without an item table is left
  /// alone.
  Future<void> _assertOwnerLinkSchema() async {
    if (await _tableExists('media') &&
        !await _tableExists('media_owner_links')) {
      await Migrator(this).createTable(mediaOwnerLinks);
    }
    if (await _tableExists('documents') &&
        !await _tableExists('document_owner_links')) {
      await Migrator(this).createTable(documentOwnerLinks);
    }
    if (await _tableExists('media_owner_links')) {
      for (final column in const [
        'dive_id',
        'site_id',
        'trip_id',
        'equipment_id',
        'dive_center_id',
      ]) {
        await customStatement(
          'CREATE INDEX IF NOT EXISTS idx_media_owner_links_$column '
          'ON media_owner_links ($column)',
        );
      }
    }
    if (await _tableExists('document_owner_links')) {
      for (final column in const [
        'dive_id',
        'site_id',
        'trip_id',
        'equipment_id',
        'course_id',
        'certification_id',
        'buddy_id',
        'dive_center_id',
      ]) {
        await customStatement(
          'CREATE INDEX IF NOT EXISTS idx_document_owner_links_$column '
          'ON document_owner_links ($column)',
        );
      }
    }
    // What writes an old owner column becomes a link (a peer below v433).
    await assertLegacyOwnerTriggers(this);
  }

  /// v433: ownership moves into the link tables. The per-owner asset
  /// uniqueness of v40 and v148 no longer holds (one photo, many owners),
  /// so those indexes go; the fold then moves every owner column.
  Future<void> _moveOwnersIntoLinks() async {
    await customStatement('DROP INDEX IF EXISTS idx_media_asset_dive_unique');
    await customStatement('DROP INDEX IF EXISTS idx_media_asset_site_unique');
    await _assertOwnerLinkSchema();
    await foldLegacyOwnerColumns(this);
  }
}
