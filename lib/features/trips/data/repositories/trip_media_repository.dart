import 'package:flutter/foundation.dart' show visibleForTesting;

import 'package:drift/drift.dart';

import 'package:submersion/core/data/visibility/visibility_filter.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/media_owner_sql.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/core/utils/stream_debounce.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/repositories/media_row_mapper.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/trips/data/repositories/trip_media_cascade.dart'
    as trip_cascade;
import 'package:submersion/features/trips/data/side_trip_sql.dart';
import 'package:submersion/features/trips/domain/entities/trip_media_preview.dart';

/// Media of a whole trip, read in one statement rather than one per dive
/// (issue #3832). Both reads cover the dives [TripRepository.getDiveIdsForTrip]
/// lists: the trip's and its side trips', limited to [diverId] when given.
///
/// They also cover the photos on the trip itself and its side trips (issue
/// #1746), for every profile that sees the trip each photo is on: a shared
/// trip's show to all of them, a private or hidden one's to none but its
/// own.
class TripMediaRepository {
  AppDatabase get _db => DatabaseService.instance.database;
  final _log = LoggerService.forClass(TripMediaRepository);

  /// A media row `m` on trip `?1` itself or one of its side trips, with no
  /// dive (issue #1746).
  ///
  /// One IN over the trip and its side trips, and the dive test kept off
  /// the index (the unary `+`), so SQLite looks the rows up through
  /// `idx_media_trip_id`. Written as `dive_id IS NULL AND (trip_id = ?1 OR
  /// ...)`, it answers the dive test through `idx_media_dive_id` instead and
  /// walks every media row with no dive.
  /// The viewer's trip visibility over a trip row, for [tripRowsSql]
  /// (issue #1746): a private or hidden trip's photos, a side trip's
  /// included, stay out of another profile's reads. The diver clause above
  /// it binds the viewer as `?2`.
  static String _visibleTo(String? diverId) => diverId == null
      ? ''
      : ' AND ${VisibilityFilter.tripMediaVisibleSql('m', '?2')}';

  @visibleForTesting
  static final tripRowsSql =
      // Driven by the trip's links (idx_media_owner_links_trip_id), not a
      // walk of every photo (issue #5272).
      'm.id IN (SELECT tl.media_id FROM media_owner_links tl '
      'WHERE tl.trip_id IN (SELECT ?1 UNION ALL ${sideTripIdsSql('?1')})) '
      "AND NOT ${mediaHasOwnerSql('m', 'dive_id')}";

  /// Writes to what [getPreview] reads: `media`, and the trip tables that
  /// decide which trips' own photos the viewer sees (issue #1746). Narrower
  /// than [MediaRepository.watchMediaChanges] on purpose: opening a photo
  /// backfills its enrichment, which no preview shows but which would
  /// recompose the whole trip story.
  Stream<void> watchPreviewChanges() => _db
      .tableUpdates(
        TableUpdateQuery.onAllTables([
          _db.media,
          // Which photos are the trip's own (issue #5272).
          _db.mediaOwnerLinks,
          _db.trips,
          _db.tripShares,
          _db.tripHides,
        ]),
      )
      .debounce(MediaRepository.changeTickDebounce);

  /// The first of a photo `m`'s dives that is one of `trip_dives`: a photo
  /// can be on a dive off the trip too (issue #5272), and is shown under
  /// the trip's.
  static const _firstTripDive =
      '(SELECT ol.dive_id FROM media_owner_links ol '
      'WHERE ol.media_id = m.id AND ol.dive_id IN (SELECT id FROM trip_dives) '
      'ORDER BY ol.created_at, ol.id LIMIT 1)';

  /// The earliest [tripMediaPreviewLimit] items of each dive, and of each
  /// day's photos on the trip itself, with the counts of everything in each,
  /// so the row count is capped by the dives and days however many photos
  /// the trip holds.
  ///
  /// Only id and the ranking columns pass through the window functions; the
  /// full rows join back afterwards. A signature row stores its image inline,
  /// and SQLite's window sort would otherwise hold every one of them.
  Future<TripMediaPreview> getPreview(String tripId, {String? diverId}) async {
    try {
      final diverClause = diverId != null ? 'AND diver_id = ?' : '';
      final nonPhotoTypes = List.filled(
        kNonPhotoFileTypes.length,
        '?',
      ).join(', ');
      final rows = await _db
          .customSelect(
            '''
        -- stats-scope-exempt: previews the trip's displayed dive list, which
        -- shows excluded dives like the logbook does
        WITH trip_dives AS (
          SELECT id FROM dives
          WHERE ${tripDivesScopeSql('dives', '?1')}
          $diverClause
        ),
        grouped AS (
          SELECT m.id, m.taken_at, m.file_type,
            CASE WHEN $_firstTripDive IS NOT NULL
              THEN 'd:' || $_firstTripDive
              ELSE 't:' || date(COALESCE(m.taken_at, m.created_at) / 1000,
                'unixepoch')
            END AS part
          FROM media m
          WHERE EXISTS (SELECT 1 FROM media_owner_links pl
              WHERE pl.media_id = m.id
              AND pl.dive_id IN (SELECT id FROM trip_dives))
            OR ($tripRowsSql${_visibleTo(diverId)})
        ),
        ranked AS (
          SELECT g.id, g.part,
            ROW_NUMBER() OVER (
              PARTITION BY g.part
              ORDER BY g.taken_at IS NULL, g.taken_at, g.id
            ) AS position,
            COUNT(*) OVER (PARTITION BY g.part) AS media_count,
            SUM(g.file_type NOT IN ($nonPhotoTypes))
              OVER (PARTITION BY g.part) AS photo_count
          FROM grouped g
        )
        SELECT media.*, ranked.part, ranked.media_count, ranked.photo_count
        FROM ranked
        JOIN media ON media.id = ranked.id
        WHERE ranked.position <= ?
        ORDER BY ranked.part, ranked.position
      ''',
            variables: [
              Variable.withString(tripId),
              if (diverId != null) Variable.withString(diverId),
              ...kNonPhotoFileTypes.map(Variable.withString),
              Variable.withInt(tripMediaPreviewLimit),
            ],
          )
          .get();

      final rowsByPart = <String, List<QueryRow>>{};
      for (final row in rows) {
        (rowsByPart[row.read<String>('part')] ??= []).add(row);
      }
      final byDiveId = <String, DiveMediaPreview>{};
      final byDay = <DateTime, DiveMediaPreview>{};
      for (final partRows in rowsByPart.values) {
        final items = [
          for (final row in partRows) mediaItemFromRow(_db.media.map(row.data)),
        ];
        final group = DiveMediaPreview(
          items: items,
          mediaCount: partRows.first.read<int>('media_count'),
          photoCount: partRows.first.read<int>('photo_count'),
        );
        final part = partRows.first.read<String>('part');
        final diveId = part.startsWith('d:') ? part.substring(2) : null;
        if (diveId != null) {
          byDiveId[diveId] = group;
        } else {
          byDay[tripMediaDay(items.first)] = group;
        }
      }
      return TripMediaPreview(byDiveId: byDiveId, byDay: byDay);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get media preview for trip: $tripId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }

  /// The rows of [mediaIds] stored with no capture time (issue #1746). The
  /// row mapper reads their import time in its place, which says nothing of
  /// which dive a photo was taken on.
  Future<Set<String>> undatedMediaIds(List<String> mediaIds) async {
    final m = _db.media;
    final found = <String>{};
    for (var i = 0; i < mediaIds.length; i += 500) {
      final chunk = mediaIds.sublist(
        i,
        i + 500 < mediaIds.length ? i + 500 : mediaIds.length,
      );
      final rows =
          await (_db.selectOnly(m)
                ..addColumns([m.id])
                ..where(m.id.isIn(chunk) & m.takenAt.isNull()))
              .get();
      found.addAll([for (final r in rows) r.read(m.id)!]);
    }
    return found;
  }

  /// How many photos deleting [tripIds] together removes (issue #1746): see
  /// [countTripOnlyMedia] in `trip_media_cascade.dart`.
  Future<int> countTripOnlyMedia(List<String> tripIds) =>
      trip_cascade.countTripOnlyMedia(_db, tripIds);

  /// Every media item of the trip with its enrichment, in chronological
  /// order, for the gallery, the viewer and the scan's linked-asset check.
  Future<List<MediaItem>> getMediaForTrip(
    String tripId, {
    String? diverId,
  }) async {
    try {
      final diverClause = diverId != null ? 'AND diver_id = ?' : '';
      final enrichmentColumns = enrichmentSelectColumns(_db);
      final rows = await _db
          .customSelect(
            '''
        -- stats-scope-exempt: the trip's displayed dive list, which shows
        -- excluded dives like the logbook does
        SELECT m.*, $enrichmentColumns
        FROM media m
        LEFT JOIN media_enrichment e ON ${enrichmentJoinSql(m: 'm')}
        WHERE EXISTS (SELECT 1 FROM media_owner_links gl
          WHERE gl.media_id = m.id AND gl.dive_id IN (
            SELECT id FROM dives
            WHERE ${tripDivesScopeSql('dives', '?1')}
            $diverClause
          )
        )
        OR ($tripRowsSql${_visibleTo(diverId)})
        ORDER BY m.taken_at IS NULL, m.taken_at, m.id
      ''',
            variables: [
              Variable.withString(tripId),
              if (diverId != null) Variable.withString(diverId),
            ],
          )
          .get();

      return await withOwners(_db, [
        for (final row in rows) mediaItemFromJoinedRow(_db, row),
      ]);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to get media for trip: $tripId',
        error: e,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }
}
