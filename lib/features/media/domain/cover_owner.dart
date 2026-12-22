/// The kinds of record a diver can choose a cover photo for (issue #2023).
enum CoverOwner {
  site('dive_sites', 'diveSites'),
  dive('dives', 'dives'),
  trip('trips', 'trips');

  const CoverOwner(this.table, this.syncEntityType);

  /// The table holding the record and its `cover_media_id` column.
  final String table;

  /// The entity type the record is marked pending under for sync.
  final String syncEntityType;
}
