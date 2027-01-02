import 'package:drift/drift.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/data/visibility/visibility_filter.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/media_owner_sql.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/core/utils/stream_debounce.dart';
import 'package:submersion/features/dive_log/data/repositories/series_id_chunks.dart';
import 'package:submersion/features/dive_log/domain/card_photo/card_photo_tuning.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/repositories/media_row_mapper.dart';
import 'package:submersion/features/media/domain/cover_owner.dart';
import 'package:submersion/features/media/domain/cover_ranking.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_source_type.dart';
import 'package:submersion/features/trips/data/side_trip_sql.dart';

/// The photo or video a diver chose to stand for a site, a dive or a trip
/// (issue #2023), kept in the record's own `cover_media_id` column.
///
/// The column is a soft reference with no foreign key. One rule per owner
/// says which photos and videos may stand for it, and both the writer and
/// every reader apply it, so what is saved is what is shown:
///
/// - a site: one attached to the site, or one of a dive at it;
/// - a dive: one of its own;
/// - a trip: one on the trip itself, or one of its dives, counting its
///   valid side trips as the trip pages do (issue #3658).
///
/// Photos and videos qualify (a video stands for the record through its
/// poster frame: most dive media is video, issue #5767), never a document
/// or a signature. A cover that no longer passes (its row gone, its dive
/// moved to another site or trip) reads as no cover; nothing is written on
/// read, so it comes back if the dive does.
///
/// A reader that names a viewer (a profile) also gets only what the site
/// and trip pages show that profile: on a trip, its own dives' photos, and
/// a photo on a trip itself only where that trip is visible to it. The
/// writer checks the rule without a viewer, as the record is one row for
/// every profile.
class CoverPhotoRepository {
  CoverPhotoRepository({AppDatabase? db, SyncRepository? syncRepository})
    : _dbOverride = db,
      _syncRepository = syncRepository ?? SyncRepository();

  final AppDatabase? _dbOverride;
  final SyncRepository _syncRepository;

  AppDatabase get _db => _dbOverride ?? DatabaseService.instance.database;

  /// A photo or a video, as SQL over the media row `m`: everything but a
  /// document or a signature. Named by what it leaves out, so a photo stored
  /// under a legacy file_type spelling, which [parseMediaType] reads as a
  /// photo, still qualifies. The spellings are constants, inlined as
  /// literals because the rule's parameters are numbered.
  static final _browsable =
      'm.file_type NOT IN '
      "(${kNonBrowsableFileTypes.map((type) => "'$type'").join(', ')})";

  /// Whether the media store holds a copy of the row `m` that a cover can
  /// draw, so one whose original is gone still shows. As `storeConfirmed`
  /// asks for the header's request: a video draws only its poster, the stored
  /// thumbnail, and a photo only its original or the smaller upload, save a
  /// connected service's or a photo library's, whose thumbnail stands in
  /// (`isLibraryThumbnailOnly`, issue #5815). Drawing such a copy anywhere
  /// else, as in the photo grid, flags the row as missing, so the flag alone
  /// does not say there is nothing to show.
  static final _inMediaStore =
      '(m.content_hash IS NOT NULL AND CASE '
      "WHEN m.file_type = 'video' THEN m.remote_thumb_uploaded_at IS NOT NULL "
      'ELSE m.remote_uploaded_at IS NOT NULL '
      'OR m.remote_compressed_uploaded_at IS NOT NULL '
      "OR (m.source_type IN ('${MediaSourceType.serviceConnector.name}', "
      "'${MediaSourceType.platformGallery.name}') "
      'AND m.remote_thumb_uploaded_at IS NOT NULL) END)';

  /// The rule for [owner] as SQL over the media row `m`, with [ownerId] the
  /// SQL expression naming the owner: a numbered parameter such as `?2`, or
  /// a column of the owner row. The trip rule names it more than once.
  /// [viewer], a numbered parameter, limits it to what that profile sees:
  /// the visibility the site and trip media reads apply.
  static String _qualifies(CoverOwner owner, String ownerId, {String? viewer}) {
    final visible = viewer == null
        ? ''
        : ' AND ${VisibilityFilter.tripMediaVisibleSql('m', viewer)}';
    final ownDives = viewer == null ? '' : ' AND d.diver_id = $viewer';
    return "$_browsable AND ${switch (owner) {
      // Every diver's dives at a site, as Site Details shows them.
      // Through the owner links (issue #5272).
      CoverOwner.site => '((${mediaOwnedBySql('m', 'site_id', ownerId)}$visible) OR EXISTS '
          '(SELECT 1 FROM media_owner_links cl JOIN dives d '
          'ON d.id = cl.dive_id WHERE cl.media_id = m.id '
          'AND d.site_id = $ownerId))',
      CoverOwner.dive => mediaOwnedBySql('m', 'dive_id', ownerId),
      CoverOwner.trip => '((EXISTS (SELECT 1 FROM media_owner_links cl WHERE cl.media_id = '
          'm.id AND cl.trip_id IN (SELECT $ownerId UNION ALL '
          '${sideTripIdsSql(ownerId)}))$visible) OR EXISTS '
          '(SELECT 1 FROM media_owner_links cl JOIN dives d '
          'ON d.id = cl.dive_id WHERE cl.media_id = m.id AND '
          '${tripDivesScopeSql('d', ownerId)}$ownDives))',
    }}";
  }

  /// Ticks when a cover can have changed: a media row, or a site, dive or
  /// trip row (its cover, or a dive moving to another site or trip), or a
  /// trip's sharing, which decides what a viewer sees.
  Stream<void> watchChanges() => _watch(const []);

  /// Ticks when [tripCovers] or [automaticTripCovers] can have changed: as
  /// [watchChanges], and a species tag, which lifts a photo in the ranking.
  Stream<void> watchTripCoverChanges() => _watch([_db.mediaSpecies]);

  Stream<void> _watch(List<TableInfo<Table, Object?>> also) => _db
      .tableUpdates(
        TableUpdateQuery.onAllTables([
          _db.media,
          // The records each photo is on (issue #5272).
          _db.mediaOwnerLinks,
          _db.dives,
          _db.diveSites,
          _db.trips,
          _db.tripShares,
          _db.tripHides,
          ...also,
        ]),
      )
      .debounce(MediaRepository.changeTickDebounce);

  /// The photo or video [mediaId] when it may stand for [ownerId], else
  /// null (also for a null id). With [viewerId], as that profile sees it.
  Future<MediaItem?> coverFor(
    CoverOwner owner,
    String ownerId,
    String? mediaId, {
    String? viewerId,
  }) async {
    if (mediaId == null) return null;
    final rows = await _db
        .customSelect(
          'SELECT m.id FROM media m WHERE m.id = ?1 AND '
          '${_qualifies(owner, '?2', viewer: viewerId == null ? null : '?3')}',
          variables: [
            Variable(mediaId),
            Variable(ownerId),
            if (viewerId != null) Variable(viewerId),
          ],
          readsFrom: {_db.media, _db.mediaOwnerLinks, _db.dives, _db.trips},
        )
        .get();
    if (rows.isEmpty) return null;
    final row = await (_db.select(
      _db.media,
    )..where((t) => t.id.equals(mediaId))).getSingleOrNull();
    return row == null ? null : mediaItemFromRow(row);
  }

  /// Every photo and video that may stand for [ownerId], newest first. With
  /// [viewerId], only those that profile sees.
  Future<List<MediaItem>> candidates(
    CoverOwner owner,
    String ownerId, {
    String? viewerId,
  }) async {
    final rule = _qualifies(
      owner,
      '?1',
      viewer: viewerId == null ? null : '?2',
    );
    final ids = [
      for (final row
          in await _db
              .customSelect(
                'SELECT m.id FROM media m WHERE $rule',
                variables: [
                  Variable(ownerId),
                  if (viewerId != null) Variable(viewerId),
                ],
                readsFrom: {
                  _db.media,
                  _db.mediaOwnerLinks,
                  _db.dives,
                  _db.trips,
                },
              )
              .get())
        row.read<String>('id'),
    ];
    final items = <MediaItem>[];
    for (final chunk in seriesIdChunks(ids)) {
      final rows = await (_db.select(
        _db.media,
      )..where((t) => t.id.isIn(chunk))).get();
      items.addAll(rows.map(mediaItemFromRow));
    }
    items.sort((a, b) => b.takenAt.compareTo(a.takenAt));
    return items;
  }

  /// The photos and videos a trip with no chosen cover may show (issue
  /// #6062), best first as [rankCovers] orders them, at most [limit]: one is
  /// shown, and the rest are there for when it cannot be drawn. The same
  /// ones a diver could choose, less those known to be missing with no copy
  /// in the media store. Nothing is stored, so a pick never syncs.
  Future<List<MediaItem>> automaticTripCovers(
    String tripId, {
    String? viewerId,
    int limit = CardPhotoTuning.maxPhotoAttempts,
  }) async {
    final rule = _qualifies(
      CoverOwner.trip,
      '?1',
      viewer: viewerId == null ? null : '?2',
    );
    final rows = await _db
        .customSelect(
          'SELECT m.id AS id, m.file_type AS file_type, '
          'm.is_favorite AS is_favorite, m.taken_at AS taken_at, '
          'EXISTS (SELECT 1 FROM media_species ms WHERE ms.media_id = m.id '
          'AND COALESCE(ms.unconfirmed, 0) = 0) AS tagged '
          // The rule alone asks every photo in the library; naming the
          // trip's own links first reads them through their indexes.
          'FROM media m WHERE m.id IN ('
          'SELECT tl.media_id FROM media_owner_links tl WHERE tl.trip_id IN '
          '(SELECT ?1 UNION ALL ${sideTripIdsSql('?1')}) '
          'UNION SELECT dl.media_id FROM dives d '
          'JOIN media_owner_links dl ON dl.dive_id = d.id '
          'WHERE ${tripDivesScopeSql('d', '?1')}) '
          'AND (m.is_orphaned = 0 OR $_inMediaStore) AND $rule',
          variables: [
            Variable(tripId),
            if (viewerId != null) Variable(viewerId),
          ],
          readsFrom: {
            _db.media,
            _db.mediaOwnerLinks,
            _db.mediaSpecies,
            _db.dives,
            _db.trips,
          },
        )
        .get();
    final ids = [
      for (final candidate in rankCovers([
        for (final row in rows)
          CoverCandidate(
            mediaId: row.read<String>('id'),
            isVideo:
                parseMediaType(row.read<String>('file_type')) ==
                MediaType.video,
            isFavorite: row.read<bool>('is_favorite'),
            hasSpeciesTag: row.read<bool>('tagged'),
            takenAt: switch (row.readNullable<int>('taken_at')) {
              final int ms => DateTime.fromMillisecondsSinceEpoch(
                ms,
                isUtc: true,
              ),
              null => null,
            },
          ),
      ]).take(limit))
        candidate.mediaId,
    ];
    if (ids.isEmpty) return const [];
    final items = {
      for (final row in await (_db.select(
        _db.media,
      )..where((t) => t.id.isIn(ids))).get())
        row.id: mediaItemFromRow(row),
    };
    return [for (final id in ids) ?items[id]];
  }

  /// What stands for [tripId] wherever it is pictured: the cover its diver
  /// chose, alone, else [automaticTripCovers].
  Future<List<MediaItem>> tripCovers(String tripId, {String? viewerId}) async {
    final chosen = await coverFor(
      CoverOwner.trip,
      tripId,
      await _coverIdOf(CoverOwner.trip, tripId),
      viewerId: viewerId,
    );
    return chosen != null
        ? [chosen]
        : automaticTripCovers(tripId, viewerId: viewerId);
  }

  /// Every [owner] record whose cover passes the rule, as record id to
  /// photo id, in one query: the lists read covers this way, never per row.
  /// With [viewerId], as that profile sees them.
  Future<Map<String, String>> validCovers(
    CoverOwner owner, {
    String? viewerId,
  }) async {
    final rule = _qualifies(
      owner,
      'o.id',
      viewer: viewerId == null ? null : '?1',
    );
    final rows = await _db
        .customSelect(
          'SELECT o.id AS owner_id, o.cover_media_id AS media_id '
          'FROM ${owner.table} o JOIN media m ON m.id = o.cover_media_id '
          'WHERE $rule',
          variables: [if (viewerId != null) Variable(viewerId)],
          readsFrom: {
            _db.media,
            _db.mediaOwnerLinks,
            _db.dives,
            _db.diveSites,
            _db.trips,
          },
        )
        .get();
    return {
      for (final row in rows)
        row.read<String>('owner_id'): row.read<String>('media_id'),
    };
  }

  /// Chooses [mediaId] as the photo that stands for [ownerId], or clears the
  /// choice when null. Throws an [ArgumentError] for a photo that may not
  /// stand for it, and a [StateError] when the record is gone, so nothing is
  /// marked for sync. A site in a shared library keeps its cover on this
  /// device only: it is never marked pending, as the library bridge never
  /// marks its rows.
  Future<void> setCover(
    CoverOwner owner,
    String ownerId,
    String? mediaId,
  ) async {
    if (mediaId != null && await coverFor(owner, ownerId, mediaId) == null) {
      throw ArgumentError.value(
        mediaId,
        'mediaId',
        'not a photo that may stand for ${owner.name} $ownerId',
      );
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    await _db.transaction(() async {
      final written = await _db.customUpdate(
        'UPDATE ${owner.table} SET cover_media_id = ?, updated_at = ? '
        'WHERE id = ?',
        variables: [Variable(mediaId), Variable(now), Variable(ownerId)],
        updates: {_tableOf(owner)},
        updateKind: UpdateKind.update,
      );
      if (written == 0) {
        throw StateError('No ${owner.name} $ownerId to set a cover on');
      }
      if (await _isLibrarySite(owner, ownerId)) return;
      await _syncRepository.markRecordPending(
        entityType: owner.syncEntityType,
        recordId: ownerId,
        localUpdatedAt: now,
      );
    });
    SyncEventBus.notifyLocalChange();
  }

  /// After [mediaIds] leave their records, clears every site, dive and trip
  /// cover naming one of them that no longer passes the rule. A photo still
  /// attached elsewhere keeps the covers it still qualifies for: unlinked
  /// from a dive, a photo the site also holds still stands for the site.
  Future<void> clearCoversNaming(Iterable<String> mediaIds) async {
    final ids = mediaIds.toSet().toList();
    if (ids.isEmpty) return;
    for (final owner in CoverOwner.values) {
      for (final chunk in seriesIdChunks(ids)) {
        final rows = await _db
            .customSelect(
              'SELECT id FROM ${owner.table} WHERE cover_media_id IN '
              '(${List.filled(chunk.length, '?').join(', ')})',
              variables: [for (final id in chunk) Variable(id)],
              readsFrom: {_tableOf(owner)},
            )
            .get();
        for (final row in rows) {
          final ownerId = row.read<String>('id');
          final mediaId = await _coverIdOf(owner, ownerId);
          if (await coverFor(owner, ownerId, mediaId) == null) {
            await setCover(owner, ownerId, null);
          }
        }
      }
    }
  }

  /// The [owner] records whose chosen cover is [mediaId].
  Future<List<String>> ownersShowing(CoverOwner owner, String mediaId) async {
    final rows = await _db
        .customSelect(
          'SELECT id FROM ${owner.table} WHERE cover_media_id = ?',
          variables: [Variable(mediaId)],
          readsFrom: {_tableOf(owner)},
        )
        .get();
    return [for (final row in rows) row.read<String>('id')];
  }

  Future<String?> _coverIdOf(CoverOwner owner, String ownerId) async {
    final row = await _db
        .customSelect(
          'SELECT cover_media_id FROM ${owner.table} WHERE id = ?',
          variables: [Variable(ownerId)],
          readsFrom: {_tableOf(owner)},
        )
        .getSingleOrNull();
    return row?.read<String?>('cover_media_id');
  }

  TableInfo<Table, Object?> _tableOf(CoverOwner owner) => switch (owner) {
    CoverOwner.site => _db.diveSites,
    CoverOwner.dive => _db.dives,
    CoverOwner.trip => _db.trips,
  };

  Future<bool> _isLibrarySite(CoverOwner owner, String ownerId) async {
    if (owner != CoverOwner.site) return false;
    final row = await (_db.select(
      _db.diveSites,
    )..where((t) => t.id.equals(ownerId))).getSingleOrNull();
    return row?.sharedLibraryId != null;
  }
}
