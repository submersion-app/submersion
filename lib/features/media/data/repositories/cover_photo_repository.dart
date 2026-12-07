import 'package:drift/drift.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/core/utils/stream_debounce.dart';
import 'package:submersion/features/dive_log/data/repositories/series_id_chunks.dart';
import 'package:submersion/features/media/data/repositories/media_repository.dart';
import 'package:submersion/features/media/data/repositories/media_row_mapper.dart';
import 'package:submersion/features/media/domain/cover_owner.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';

/// The photo a diver chose to stand for a site, a dive or a trip (issue
/// #2023), kept in the record's own `cover_media_id` column.
///
/// The column is a soft reference with no foreign key. One rule per owner
/// says which photos may stand for it, and both the writer and every reader
/// apply it, so what is saved is what is shown:
///
/// - a site: a photo attached to the site, or a photo of a dive at it;
/// - a dive: one of its own photos;
/// - a trip: a photo on the trip itself, or a photo of one of its dives.
///
/// Only photos qualify, never a video or a document. A cover that no longer
/// passes (its row gone, its dive moved to another site or trip) reads as
/// no cover; nothing is written on read, so it comes back if the dive does.
class CoverPhotoRepository {
  CoverPhotoRepository({AppDatabase? db, SyncRepository? syncRepository})
    : _dbOverride = db,
      _syncRepository = syncRepository ?? SyncRepository();

  final AppDatabase? _dbOverride;
  final SyncRepository _syncRepository;

  AppDatabase get _db => _dbOverride ?? DatabaseService.instance.database;

  /// The rule for [owner] as SQL over the media row `m`, with [ownerId] the
  /// SQL expression naming the owner: a `?` or a column of the owner row.
  static String _qualifies(CoverOwner owner, String ownerId) =>
      "m.file_type = 'photo' AND ${switch (owner) {
        CoverOwner.site => '(m.site_id = $ownerId OR m.dive_id IN '
            '(SELECT d.id FROM dives d WHERE d.site_id = $ownerId))',
        CoverOwner.dive => 'm.dive_id = $ownerId',
        CoverOwner.trip => '(m.trip_id = $ownerId OR m.dive_id IN '
            '(SELECT d.id FROM dives d WHERE d.trip_id = $ownerId))',
      }}";

  /// Ticks when a cover can have changed: a media row, or a site, dive or
  /// trip row (its cover, or a dive moving to another site or trip).
  Stream<void> watchChanges() => _db
      .tableUpdates(
        TableUpdateQuery.onAllTables([
          _db.media,
          _db.dives,
          _db.diveSites,
          _db.trips,
        ]),
      )
      .debounce(MediaRepository.changeTickDebounce);

  /// The photo [mediaId] when it may stand for [ownerId], else null (also
  /// for a null id).
  Future<MediaItem?> coverFor(
    CoverOwner owner,
    String ownerId,
    String? mediaId,
  ) async {
    if (mediaId == null) return null;
    final rows = await _db
        .customSelect(
          'SELECT m.id FROM media m WHERE m.id = ? AND '
          '${_qualifies(owner, '?')}',
          variables: [
            Variable(mediaId),
            for (var i = 0; i < _placeholders(owner); i++) Variable(ownerId),
          ],
          readsFrom: {_db.media, _db.dives},
        )
        .get();
    if (rows.isEmpty) return null;
    final row = await (_db.select(
      _db.media,
    )..where((t) => t.id.equals(mediaId))).getSingleOrNull();
    return row == null ? null : mediaItemFromRow(row);
  }

  /// Every photo that may stand for [ownerId], newest first.
  Future<List<MediaItem>> candidates(CoverOwner owner, String ownerId) async {
    final ids = [
      for (final row
          in await _db
              .customSelect(
                'SELECT m.id FROM media m WHERE ${_qualifies(owner, '?')}',
                variables: [
                  for (var i = 0; i < _placeholders(owner); i++)
                    Variable(ownerId),
                ],
                readsFrom: {_db.media, _db.dives},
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

  /// Every [owner] record whose cover passes the rule, as record id to
  /// photo id, in one query: the lists read covers this way, never per row.
  Future<Map<String, String>> validCovers(CoverOwner owner) async {
    final rows = await _db
        .customSelect(
          'SELECT o.id AS owner_id, o.cover_media_id AS media_id '
          'FROM ${owner.table} o JOIN media m ON m.id = o.cover_media_id '
          'WHERE ${_qualifies(owner, 'o.id')}',
          readsFrom: {_db.media, _db.dives, _db.diveSites, _db.trips},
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

  /// How many times the rule names the owner: twice for a site or a trip
  /// (its own photos and its dives' photos), once for a dive.
  int _placeholders(CoverOwner owner) => owner == CoverOwner.dive ? 1 : 2;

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
