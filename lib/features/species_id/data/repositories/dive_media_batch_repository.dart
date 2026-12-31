import 'package:drift/drift.dart';

import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_log/data/repositories/series_id_chunks.dart';
import 'package:submersion/features/media/data/repositories/media_row_mapper.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';

/// The media of many dives at once, for counting and running Find species
/// over a selection, a trip or the whole logbook (issue #5127).
class DiveMediaBatchRepository {
  DiveMediaBatchRepository({AppDatabase? database}) : _database = database;

  final AppDatabase? _database;

  AppDatabase get _db => _database ?? DatabaseService.instance.database;

  /// Every dive's media, oldest first, as `getMediaForDive` reads one
  /// dive's. Every id is in the map, a dive with none mapping to an empty
  /// list.
  Future<Map<String, List<MediaItem>>> mediaForDives(
    List<String> diveIds,
  ) async {
    final byDive = <String, List<MediaItem>>{
      for (final id in diveIds) id: <MediaItem>[],
    };
    if (diveIds.isEmpty) return byDive;
    final db = _db;
    for (final chunk in seriesIdChunks(diveIds)) {
      // Through the owner links: a photo on two of the dives is looked at
      // under each, with that dive's enrichment (issue #5272).
      final l = db.mediaOwnerLinks;
      final e = db.mediaEnrichment;
      final query =
          db.select(db.media).join([
              innerJoin(l, l.mediaId.equalsExp(db.media.id)),
              leftOuterJoin(
                e,
                e.mediaId.equalsExp(db.media.id) &
                    e.diveId.equalsExp(l.diveId) &
                    // One row per photo and dive (issue #5787).
                    enrichmentIsNewestOfItsDive(),
              ),
            ])
            // A missing file is not looked at: when the share listed it
            // again under a new row, that row is (issue #5404).
            ..where(l.diveId.isIn(chunk) & db.media.isOrphaned.equals(false))
            ..orderBy([OrderingTerm.asc(db.media.takenAt)]);
      for (final row in await query.get()) {
        final item = mediaItemFromRow(
          row.readTable(db.media),
          row.readTableOrNull(e),
        );
        byDive[row.readTable(l).diveId!]?.add(item);
      }
    }
    return byDive;
  }

  /// The dives with a photo or video, newest first, so a run over the whole
  /// logbook starts with the dives the diver remembers best. [diverId]
  /// keeps it to that diver's dives, and [addedAfter] (epoch millis) to the
  /// dives with a photo or video added since: the new media Home offers to
  /// look at.
  Future<List<String>> diveIdsWithMedia({
    String? diverId,
    int? addedAfter,
  }) async {
    final db = _db;
    // Not a list of photo spellings: every legacy one reads as a photo.
    final notBrowsed = List.filled(
      kNonBrowsableFileTypes.length,
      '?',
    ).join(', ');
    final rows = await db
        .customSelect(
          'SELECT d.id AS id FROM dives d '
          'WHERE EXISTS (SELECT 1 FROM media m JOIN media_owner_links ol '
          'ON ol.media_id = m.id WHERE ol.dive_id = d.id '
          'AND m.is_orphaned = 0 AND m.file_type NOT IN ($notBrowsed)'
          '${addedAfter == null ? '' : ' AND m.created_at > ?'}) '
          '${diverId == null ? '' : 'AND d.diver_id = ? '}'
          'ORDER BY d.dive_date_time DESC, d.id',
          variables: [
            for (final t in kNonBrowsableFileTypes) Variable.withString(t),
            if (addedAfter != null) Variable.withInt(addedAfter),
            if (diverId != null) Variable.withString(diverId),
          ],
          readsFrom: {db.dives, db.media},
        )
        .get();
    return [for (final row in rows) row.read<String>('id')];
  }
}
