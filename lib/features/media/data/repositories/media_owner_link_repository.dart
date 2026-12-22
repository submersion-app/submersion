import 'dart:convert';

import 'package:drift/drift.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/owner_link_identity.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/features/dive_log/data/repositories/series_id_chunks.dart';
import 'package:submersion/features/media/domain/entities/media_dive_window.dart';
import 'package:submersion/features/media/domain/value_objects/media_owners.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';

/// The records a photo or video belongs to (issue #5272). Reads and writes
/// `media_owner_links` only.
///
/// A link's id is derived from the pair ([mediaOwnerLinkId]), so a link
/// made on two devices is one row. A write marks only the links it inserts
/// pending and tombstones the ones it deletes; it never touches the photo's
/// or the owner's own row (#1769). Making a link a tombstone says was
/// removed clears that tombstone: the diver asked for it again.
class MediaOwnerLinkRepository {
  MediaOwnerLinkRepository({AppDatabase? db, SyncRepository? syncRepository})
    : _dbOverride = db,
      _syncRepository = syncRepository ?? SyncRepository();

  final AppDatabase? _dbOverride;
  final SyncRepository _syncRepository;

  AppDatabase get _db => _dbOverride ?? DatabaseService.instance.database;

  static const entityType = 'mediaOwnerLinks';

  static const _columns = [
    (MediaOwnerKind.dive, 'dive_id'),
    (MediaOwnerKind.site, 'site_id'),
    (MediaOwnerKind.trip, 'trip_id'),
    (MediaOwnerKind.equipment, 'equipment_id'),
    (MediaOwnerKind.diveCenter, 'dive_center_id'),
  ];

  /// The column of `media_owner_links` naming [kind]'s record.
  static GeneratedColumn<String> linkColumn(
    $MediaOwnerLinksTable links,
    MediaOwnerKind kind,
  ) => switch (kind) {
    MediaOwnerKind.dive => links.diveId,
    MediaOwnerKind.site => links.siteId,
    MediaOwnerKind.trip => links.tripId,
    MediaOwnerKind.equipment => links.equipmentId,
    MediaOwnerKind.diveCenter => links.diveCenterId,
  };

  /// True for `media` rows linked to [ownerId] of [kind] (bound).
  static Expression<bool> ownedBy(
    AppDatabase db,
    MediaOwnerKind kind,
    String ownerId,
  ) => _exists(db, (l) => linkColumn(l, kind).equals(ownerId));

  /// True for `media` rows linked to any of [ownerIds] of [kind].
  static Expression<bool> ownedByAny(
    AppDatabase db,
    MediaOwnerKind kind,
    Iterable<String> ownerIds,
  ) => _exists(db, (l) => linkColumn(l, kind).isIn(ownerIds));

  /// True for `media` rows linked to a record of [kind] that [owners]
  /// (a one-column Drift query) returns.
  static Expression<bool> ownedByQuery(
    AppDatabase db,
    MediaOwnerKind kind,
    BaseSelectStatement owners,
  ) => _exists(db, (l) => linkColumn(l, kind).isInQuery(owners));

  /// True for `media` rows linked to any record of [kind].
  static Expression<bool> hasOwnerOfKind(AppDatabase db, MediaOwnerKind kind) =>
      _exists(db, (l) => linkColumn(l, kind).isNotNull());

  /// True for `media` rows on no dive, or on a dive of [diverId]: the
  /// dive side of a library's diver scope (issue #5272).
  static Expression<bool> onNoDiveOrDiversDive(
    AppDatabase db,
    String diverId,
  ) =>
      hasOwnerOfKind(db, MediaOwnerKind.dive).not() |
      ownedByQuery(
        db,
        MediaOwnerKind.dive,
        db.selectOnly(db.dives)
          ..addColumns([db.dives.id])
          ..where(db.dives.diverId.equals(diverId)),
      );

  /// True for `media` rows linked to any record.
  static Expression<bool> hasAnyOwner(AppDatabase db) =>
      _exists(db, (_) => const Constant(true));

  static Expression<bool> _exists(
    AppDatabase db,
    Expression<bool> Function($MediaOwnerLinksTable l) where,
  ) {
    final l = db.mediaOwnerLinks;
    return existsQuery(
      db.selectOnly(l)
        ..addColumns([l.id])
        ..where(l.mediaId.equalsExp(db.media.id) & where(l)),
    );
  }

  /// A join condition matching [owner] (a table of [kind]'s records, maybe
  /// aliased) to the first record of [kind] the media row [media] links
  /// to, so a join adds at most one row per photo however many it links.
  static Expression<bool> joinsFirstOwner(
    TableInfo owner,
    MediaOwnerKind kind, {
    String media = 'media',
  }) => CustomExpression<bool>(
    '"${owner.aliasedName}".id = (${firstOwnerSql(kind, media: media)})',
  );

  /// SQL for the first record of [kind] the media row [media] links to.
  static String firstOwnerSql(MediaOwnerKind kind, {String media = 'media'}) =>
      'SELECT ol.${kind.column} FROM media_owner_links ol '
      'WHERE ol.media_id = "$media".id AND ol.${kind.column} IS NOT NULL '
      'ORDER BY ol.created_at, ol.id LIMIT 1';

  /// SQL true when the media row [alias] links to the record bound to the
  /// next `?` of [kind].
  static String ownedBySql(MediaOwnerKind kind, {String alias = 'media'}) =>
      'EXISTS (SELECT 1 FROM media_owner_links ol '
      'WHERE ol.media_id = $alias.id AND ol.${kind.column} = ?)';

  /// SQL true when the media row [alias] links to any record of [kind] whose
  /// id is in [inSql], a subquery or a list of `?`.
  static String ownedByAnyOfSql(
    MediaOwnerKind kind,
    String inSql, {
    String alias = 'media',
  }) =>
      'EXISTS (SELECT 1 FROM media_owner_links ol '
      'WHERE ol.media_id = $alias.id AND ol.${kind.column} IN ($inSql))';

  /// SQL true when the media row [alias] links to any record.
  static String hasAnyOwnerSql({String alias = 'media'}) =>
      'EXISTS (SELECT 1 FROM media_owner_links ol '
      'WHERE ol.media_id = $alias.id)';

  /// SQL true when the media row [alias] links to any record of [kind].
  static String hasOwnerOfKindSql(
    MediaOwnerKind kind, {
    String alias = 'media',
  }) =>
      'EXISTS (SELECT 1 FROM media_owner_links ol '
      'WHERE ol.media_id = $alias.id AND ol.${kind.column} IS NOT NULL)';

  Future<MediaOwners> ownersOf(String mediaId) async =>
      (await ownersOfMany([mediaId]))[mediaId] ?? MediaOwners.none;

  /// The owners of each of [mediaIds], oldest link first; an id with no
  /// link is absent. One query per 500 ids.
  Future<Map<String, MediaOwners>> ownersOfMany(
    Iterable<String> mediaIds,
  ) async {
    final ids = mediaIds.toSet().toList();
    if (ids.isEmpty) return const {};
    final refs = <String, List<MediaOwnerRef>>{};
    // One statement however many photos: the ids go as one bound JSON
    // array, so a gallery's read costs the same at 20 photos or 20,000.
    final rows = await _db
        .customSelect(
          'SELECT media_id, dive_id, site_id, trip_id, equipment_id, '
          'dive_center_id FROM media_owner_links '
          'WHERE media_id IN (SELECT value FROM json_each(?)) '
          'ORDER BY created_at, id',
          variables: [Variable.withString(jsonEncode(ids))],
          readsFrom: {_db.mediaOwnerLinks},
        )
        .get();
    for (final row in rows) {
      final ref = _refOf(row);
      if (ref == null) continue;
      (refs[row.read<String>('media_id')] ??= []).add(ref);
    }
    return {for (final e in refs.entries) e.key: MediaOwners(e.value)};
  }

  /// Links [mediaId] to [owner]; false when it already was. Linking a dive
  /// removes the item's trip links (a trip shows only what belongs to none
  /// of its dives). A signature and a gear check-in photo belong to one
  /// record for good, so linking one throws [StateError].
  Future<bool> link(
    String mediaId,
    MediaOwnerRef owner, {
    bool notify = true,
  }) async {
    final media = await (_db.select(
      _db.media,
    )..where((t) => t.id.equals(mediaId))).getSingleOrNull();
    if (media == null) return false;
    if (isLockedRow(media) && (await ownersOf(mediaId)).isNotEmpty) {
      throw StateError('Media $mediaId belongs to one record for good');
    }
    var inserted = false;
    await _db.transaction(() async {
      if (owner.kind == MediaOwnerKind.dive) {
        await _deleteWhere('media_id = ? AND trip_id IS NOT NULL', [mediaId]);
      }
      inserted = await _insert(mediaId, owner);
    });
    if (notify && inserted) _notify();
    return inserted;
  }

  /// Links each of [mediaIds] to [owner] (an import's batch); returns the
  /// ids it newly linked.
  Future<Set<String>> linkAll(
    Iterable<String> mediaIds,
    MediaOwnerRef owner,
  ) async {
    final linked = <String>{};
    await _db.transaction(() async {
      for (final id in mediaIds.toSet()) {
        if (await link(id, owner, notify: false)) linked.add(id);
      }
    });
    if (linked.isNotEmpty) _notify();
    return linked;
  }

  /// Removes the link from [mediaId] to [owner], tombstoned; false when
  /// there was none.
  Future<bool> unlink(
    String mediaId,
    MediaOwnerRef owner, {
    bool notify = true,
  }) async {
    final removed = await _deleteWhere(
      'media_id = ? AND ${owner.kind.column} = ?',
      [mediaId, owner.id],
    );
    if (notify && removed > 0) _notify();
    return removed > 0;
  }

  /// Removes every link to [owner] (the owner is being deleted or merged
  /// away), tombstoned; returns the ids of the media that lost one.
  Future<Set<String>> unlinkAllOf(
    MediaOwnerRef owner, {
    bool notify = true,
  }) async {
    final mediaIds = await mediaIdsOf(owner);
    if (mediaIds.isEmpty) return mediaIds;
    await _deleteWhere('${owner.kind.column} = ?', [owner.id]);
    if (notify) _notify();
    return mediaIds;
  }

  /// Removes every link of [mediaIds], tombstoned (the items are being
  /// deleted).
  Future<void> unlinkAllFor(Iterable<String> mediaIds) async {
    final ids = mediaIds.toSet().toList();
    for (final chunk in seriesIdChunks(ids)) {
      await _deleteWhere('media_id IN (${_marks(chunk)})', chunk);
    }
  }

  /// Replaces [mediaId]'s links of [kind] with one to [ownerId] (a move),
  /// or with none when null. Moving to a dive also drops trip links.
  Future<void> replaceKind(
    String mediaId,
    MediaOwnerKind kind,
    String? ownerId, {
    bool notify = true,
  }) async {
    await _db.transaction(() async {
      await _deleteWhere(
        ownerId == null
            ? 'media_id = ? AND ${kind.column} IS NOT NULL'
            : 'media_id = ? AND ${kind.column} IS NOT NULL '
                  'AND ${kind.column} != ?',
        [mediaId, ?ownerId],
      );
      if (ownerId != null) {
        await link(mediaId, MediaOwnerRef(kind, ownerId), notify: false);
      }
    });
    if (notify) _notify();
  }

  /// Writes [owners] as [mediaId]'s links, added to whatever it has: a new
  /// item's owners, or a restore.
  Future<void> addAll(String mediaId, MediaOwners owners) async {
    await _db.transaction(() async {
      for (final ref in owners.refs) {
        await _insert(mediaId, ref);
      }
    });
  }

  /// The media linked to [owner].
  Future<Set<String>> mediaIdsOf(MediaOwnerRef owner) async => {
    for (final r
        in await _db
            .customSelect(
              'SELECT media_id FROM media_owner_links '
              'WHERE ${owner.kind.column} = ?',
              variables: [Variable.withString(owner.id)],
              readsFrom: {_db.mediaOwnerLinks},
            )
            .get())
      r.read<String>('media_id'),
  };

  /// The dive [mediaId] was taken on (issue #5272): of its dive links, the
  /// first whose time, widened as the dive chart widens it, holds the
  /// photo's capture time; else its first dive link; null with none.
  ///
  /// Both times are compared as stored, so the comparison never mixes a
  /// wall clock with an instant. A dive with no exit time ends after its
  /// runtime, or an hour.
  Future<String?> diveTakenOn(String mediaId) async {
    const start = 'COALESCE(d.entry_time, d.dive_date_time)';
    const end =
        'COALESCE(d.exit_time, $start + COALESCE(d.runtime, 3600) * 1000)';
    final row = await _db
        .customSelect(
          'SELECT l.dive_id AS dive_id FROM media_owner_links l '
          'JOIN media m ON m.id = l.media_id '
          'LEFT JOIN dives d ON d.id = l.dive_id '
          'WHERE l.media_id = ? AND l.dive_id IS NOT NULL '
          'ORDER BY CASE WHEN m.taken_at BETWEEN $start - ? AND $end + ? '
          'THEN 0 ELSE 1 END, l.created_at, l.id LIMIT 1',
          variables: [
            Variable.withString(mediaId),
            Variable.withInt(MediaDiveWindow.before.inMilliseconds),
            Variable.withInt(MediaDiveWindow.after.inMilliseconds),
          ],
        )
        .getSingleOrNull();
    return row?.read<String>('dive_id');
  }

  /// A signature or a gear check-in photo: it belongs to the one record it
  /// was made for.
  static bool isLockedRow(MediaData row) =>
      row.fileType == 'instructor_signature' ||
      row.sourceType == 'signature' ||
      row.observationId != null;

  Future<bool> _insert(String mediaId, MediaOwnerRef owner) async {
    final id = mediaOwnerLinkId(mediaId, owner.kind.storage, owner.id);
    final now = DateTime.now().millisecondsSinceEpoch;
    // Owner deleted since the caller read it (by sync, or another window):
    // skipped, its foreign key would fail the caller's whole write.
    final inserted = await _db.customUpdate(
      'INSERT INTO media_owner_links (id, media_id, ${owner.kind.column}, '
      'created_at) SELECT ?, ?, ?, ? '
      'WHERE EXISTS (SELECT 1 FROM ${_ownerTable(owner.kind)} WHERE id = ?) '
      'ON CONFLICT DO NOTHING',
      variables: [
        Variable.withString(id),
        Variable.withString(mediaId),
        Variable.withString(owner.id),
        Variable.withInt(now),
        Variable.withString(owner.id),
      ],
      updates: {_db.mediaOwnerLinks},
      updateKind: UpdateKind.insert,
    );
    if (inserted == 0) return false;
    await _syncRepository.removeDeletion(entityType: entityType, recordId: id);
    await _syncRepository.markRecordPending(
      entityType: entityType,
      recordId: id,
      localUpdatedAt: now,
    );
    return true;
  }

  Future<int> _deleteWhere(String where, List<String> args) async {
    final ids = [
      for (final r
          in await _db
              .customSelect(
                'SELECT id FROM media_owner_links WHERE $where',
                variables: _vars(args),
                readsFrom: {_db.mediaOwnerLinks},
              )
              .get())
        r.read<String>('id'),
    ];
    if (ids.isEmpty) return 0;
    for (final chunk in seriesIdChunks(ids)) {
      await _db.customUpdate(
        'DELETE FROM media_owner_links WHERE id IN (${_marks(chunk)})',
        variables: _vars(chunk),
        updates: {_db.mediaOwnerLinks},
        updateKind: UpdateKind.delete,
      );
    }
    await _syncRepository.logDeletions(entityType: entityType, recordIds: ids);
    return ids.length;
  }

  /// Readers of media see the change, and sync is told, as the column
  /// writes these links replaced did. A caller inside a sitting passes
  /// notify: false and tells sync once, after its commit.
  void _notify() {
    _db.notifyUpdates({TableUpdate.onTable(_db.media)});
    SyncEventBus.notifyLocalChange();
  }

  static MediaOwnerRef? _refOf(QueryRow row) {
    for (final (kind, column) in _columns) {
      final id = row.readNullable<String>(column);
      if (id != null) return MediaOwnerRef(kind, id);
    }
    return null;
  }

  static String _ownerTable(MediaOwnerKind kind) => switch (kind) {
    MediaOwnerKind.dive => 'dives',
    MediaOwnerKind.site => 'dive_sites',
    MediaOwnerKind.trip => 'trips',
    MediaOwnerKind.equipment => 'equipment',
    MediaOwnerKind.diveCenter => 'dive_centers',
  };

  static String _marks(List<String> ids) =>
      List.filled(ids.length, '?').join(', ');

  static List<Variable<String>> _vars(List<String> ids) => [
    for (final id in ids) Variable.withString(id),
  ];
}
