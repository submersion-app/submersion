part of '../app_database_migrations.dart';

/// The records a photo, video or document belongs to (issue #5272).
extension OwnerLinkMigrations on AppDatabase {
  /// v433: the media_owner_links and document_owner_links tables and an
  /// index per owner column. The unique (item, owner) pairs are part of the
  /// tables. Idempotent; a partial fixture without an item table, or
  /// without any owner table a link's foreign keys name, is left alone: a
  /// link table there would fail every delete that reaches it, since SQLite
  /// checks its foreign keys against tables that do not exist.
  Future<void> _assertOwnerLinkSchema() async {
    if (await _tablesExist([
          'media',
          for (final c in legacyMediaOwnerColumns) c.table,
        ]) &&
        !await _tableExists('media_owner_links')) {
      await Migrator(this).createTable(mediaOwnerLinks);
    }
    if (await _tablesExist([
          'documents',
          for (final c in legacyDocumentOwnerColumns) c.table,
        ]) &&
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

  Future<bool> _tablesExist(Iterable<String> tables) async {
    for (final table in tables) {
      if (!await _tableExists(table)) return false;
    }
    return true;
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
