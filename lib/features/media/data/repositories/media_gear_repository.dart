import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/data/visibility/visibility_filter.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/existing_row_ids.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/features/dive_log/data/repositories/series_id_chunks.dart';
import 'package:submersion/features/equipment/data/repositories/dive_gear_usage_sql.dart';
import 'package:submersion/features/media/data/repositories/media_row_mapper.dart';
import 'package:submersion/features/media/domain/entities/media_library_filter.dart';
import 'package:submersion/core/database/media_owner_sql.dart';

/// Gear items linked to photos and videos (issue #5046): "this photo shows
/// my drysuit". Reads and writes the `media_equipment` junction only.
///
/// Like TagLinkRepository, a write marks only the junction rows it inserts
/// pending and tombstones the rows it deletes; it never touches the photo's
/// or the gear's own row (#1769). Inserts are conflict-guarded against the
/// (media, equipment) unique key. Writers take `notify: false` inside a
/// caller's transaction; the caller notifies once afterwards.
///
/// A linked photo stays an ordinary photo: nothing here writes
/// `media.equipment_id`, which is what makes a row a gear photo.
class MediaGearRepository {
  MediaGearRepository({AppDatabase? db, SyncRepository? syncRepository})
    : _dbOverride = db,
      _syncRepository = syncRepository ?? SyncRepository();

  final AppDatabase? _dbOverride;
  final SyncRepository _syncRepository;
  final _uuid = const Uuid();

  static const _entityType = 'mediaEquipment';

  /// The media a link may name: photos and videos that are neither a
  /// signature nor a gear photo, as `m`.
  static final linkableSql =
      "m.file_type IN ('photo', 'video') "
      "AND m.source_type <> 'signature' "
      // Not a gear photo: on no gear item itself (issue #5272).
      "AND NOT ${mediaHasOwnerSql('m', 'equipment_id')}";

  AppDatabase get _db => _dbOverride ?? DatabaseService.instance.database;

  /// Emits when a link is made or removed.
  Stream<void> watchChanges() =>
      _db.tableUpdates(TableUpdateQuery.onTable(_db.mediaEquipment));

  /// Whether [mediaId] is a photo or video gear can be linked to.
  Future<bool> isLinkable(String mediaId) async {
    final row = await _db
        .customSelect(
          'SELECT COUNT(*) AS n FROM media m WHERE m.id = ? AND $linkableSql',
          variables: [Variable.withString(mediaId)],
          readsFrom: {_db.media},
        )
        .getSingle();
    return row.read<int>('n') > 0;
  }

  /// Every gear id linked to [mediaId], oldest link first. Unscoped: the
  /// caller hides gear the diver cannot see.
  Future<List<String>> gearIdsFor(String mediaId) async => [
    for (final r in await _linksOfMedia([mediaId]))
      r.read<String>('equipment_id'),
  ];

  /// The linked gear ids of each of [mediaIds] that has any.
  Future<Map<String, Set<String>>> gearIdsByMedia(List<String> mediaIds) async {
    final out = <String, Set<String>>{};
    for (final chunk in seriesIdChunks(mediaIds.toSet().toList())) {
      for (final r in await _linksOfMedia(chunk)) {
        out
            .putIfAbsent(r.read<String>('media_id'), () => <String>{})
            .add(r.read<String>('equipment_id'));
      }
    }
    return out;
  }

  /// For each gear id linked to any of [mediaIds], how many of them it is
  /// linked to.
  Future<Map<String, int>> gearCountsFor(List<String> mediaIds) async {
    final counts = <String, int>{};
    for (final ids in (await gearIdsByMedia(mediaIds)).values) {
      for (final id in ids) {
        counts[id] = (counts[id] ?? 0) + 1;
      }
    }
    return counts;
  }

  /// Makes [mediaId]'s gear exactly [equipmentIds]. A pair that stays keeps
  /// its row, so its id and clock survive the save.
  Future<void> replaceGear(
    String mediaId,
    List<String> equipmentIds, {
    bool notify = true,
  }) async {
    await _db.transaction(() async {
      final wanted = equipmentIds.toSet();
      final existing = await _linksOfMedia([mediaId]);
      await _deleteLinks([
        for (final r in existing)
          if (!wanted.contains(r.read<String>('equipment_id')))
            r.read<String>('id'),
      ]);
      final have = {for (final r in existing) r.read<String>('equipment_id')};
      await _insertPairs([
        for (final id in wanted)
          if (!have.contains(id)) (mediaId: mediaId, equipmentId: id),
      ]);
    });
    if (notify) SyncEventBus.notifyLocalChange();
  }

  /// Links every item in [equipmentIds] to every photo in [mediaIds]; never
  /// removes one. A pair that already exists is skipped.
  Future<void> addGear(
    List<String> mediaIds,
    List<String> equipmentIds, {
    bool notify = true,
  }) async {
    final gear = equipmentIds.toSet();
    if (mediaIds.isEmpty || gear.isEmpty) return;
    await _db.transaction(() async {
      final have = await gearIdsByMedia(mediaIds);
      await _insertPairs([
        for (final media in mediaIds.toSet())
          for (final id in gear)
            if (!(have[media]?.contains(id) ?? false))
              (mediaId: media, equipmentId: id),
      ]);
    });
    if (notify) SyncEventBus.notifyLocalChange();
  }

  /// Unlinks every item in [equipmentIds] from every photo in [mediaIds],
  /// tombstoning each removed link. A pair that does not exist is ignored.
  Future<void> removeGear(
    List<String> mediaIds,
    List<String> equipmentIds, {
    bool notify = true,
  }) async {
    final gear = equipmentIds.toSet();
    if (mediaIds.isEmpty || gear.isEmpty) return;
    await _db.transaction(() async {
      for (final chunk in seriesIdChunks(mediaIds.toSet().toList())) {
        await _deleteLinks([
          for (final r in await _linksOfMedia(chunk))
            if (gear.contains(r.read<String>('equipment_id')))
              r.read<String>('id'),
        ]);
      }
    });
    if (notify) SyncEventBus.notifyLocalChange();
  }

  /// The ids of the linkable photos linked to [equipmentId] that [diverId]
  /// can see, newest first by the Library's date (taken, else added): a
  /// photo on another diver's dive is left out, a photo on no dive is kept,
  /// as the Library scopes them, and nothing is shown for gear [diverId]
  /// neither owns nor has shared with them (issue #2046). A null [diverId]
  /// sees all. Ids only, so an item linked to thousands of photos costs one
  /// narrow read; callers read the rows of the photos they draw.
  Future<List<String>> linkedMediaIdsFor(
    String equipmentId, {
    required String? diverId,
  }) async {
    final rows = await _db
        .customSelect(
          'SELECT m.id AS id FROM media m '
          'JOIN media_equipment l ON l.media_id = m.id '
          'JOIN equipment e ON e.id = l.equipment_id '
          "LEFT JOIN dives d ON d.id = ${mediaFirstOwnerSql('m', 'dive_id')} "
          'WHERE l.equipment_id = ?1 AND $linkableSql '
          "AND (?2 IS NULL OR ${mediaFirstOwnerSql('m', 'dive_id')} IS NULL "
          'OR d.diver_id = ?2) '
          // A photo on a trip itself shows where its trip does (#1746).
          'AND (?2 IS NULL OR ${VisibilityFilter.tripMediaVisibleSql('m', '?2')}) '
          // The gear's own visibility: owned, or shared with the viewer.
          'AND (?2 IS NULL OR e.diver_id = ?2 OR e.id IN '
          '(SELECT equipment_id FROM equipment_shares WHERE diver_id = ?2)) '
          'ORDER BY COALESCE(m.taken_at, m.created_at) DESC, m.id',
          variables: [
            Variable.withString(equipmentId),
            Variable<String>(diverId),
          ],
          readsFrom: {
            _db.media,
            _db.mediaOwnerLinks,
            _db.mediaEquipment,
            _db.dives,
            _db.equipment,
            _db.equipmentShares,
          },
        )
        .get();
    return [for (final r in rows) r.read<String>('id')];
  }

  /// Every photo id linked to [equipmentId]. Unscoped.
  Future<List<String>> mediaIdsFor(String equipmentId) async => [
    for (final r in await _linksOfEquipment(equipmentId))
      r.read<String>('media_id'),
  ];

  /// Makes [equipmentId]'s photos exactly [mediaIds]. The caller merges
  /// what it could not see into [mediaIds] first.
  Future<void> replaceMedia(
    String equipmentId,
    List<String> mediaIds, {
    bool notify = true,
  }) async {
    await _db.transaction(() async {
      final wanted = mediaIds.toSet();
      final existing = await _linksOfEquipment(equipmentId);
      await _deleteLinks([
        for (final r in existing)
          if (!wanted.contains(r.read<String>('media_id')))
            r.read<String>('id'),
      ]);
      final have = {for (final r in existing) r.read<String>('media_id')};
      await _insertPairs([
        for (final id in wanted)
          if (!have.contains(id)) (mediaId: id, equipmentId: equipmentId),
      ]);
    });
    if (notify) SyncEventBus.notifyLocalChange();
  }

  /// The linkable photos on [diveIds] as Library entries, with each dive's
  /// number, time and site: grouped by dive, newest dive first, newest
  /// photo first within a dive, so a photo taken during another dive never
  /// splits its own dive's group. Callers page by slices of dive ids.
  Future<List<MediaLibraryEntry>> linkableEntriesOnDives(
    List<String> diveIds,
  ) async {
    final out = <({int at, String dive, MediaLibraryEntry entry})>[];
    for (final chunk in seriesIdChunks(diveIds.toSet().toList())) {
      final rows = await _db
          .customSelect(
            // A photo once for each of these dives it is on (issue #5272).
            'SELECT m.*, ol.dive_id AS g_dive_id, '
            'd.dive_number AS g_dive_number, '
            'd.dive_date_time AS g_dive_at, s.name AS g_site_name '
            'FROM media m JOIN media_owner_links ol ON ol.media_id = m.id '
            'JOIN dives d ON d.id = ol.dive_id '
            'LEFT JOIN dive_sites s ON s.id = d.site_id '
            'WHERE ol.dive_id IN (${_marks(chunk)}) AND $linkableSql',
            variables: _vars(chunk),
            readsFrom: {
              _db.media,
              _db.mediaOwnerLinks,
              _db.dives,
              _db.diveSites,
            },
          )
          .get();
      for (final r in rows) {
        final at = r.read<int>('g_dive_at');
        out.add((
          at: at,
          dive: r.read<String>('g_dive_id'),
          entry: MediaLibraryEntry(
            item: mediaItemFromRow(_db.media.map(r.data)),
            diveNumber: r.readNullable<int>('g_dive_number'),
            // dive_date_time is wall-clock-as-UTC, as the Library reads it.
            diveDateTime: DateTime.fromMillisecondsSinceEpoch(at, isUtc: true),
            siteName: r.readNullable<String>('g_site_name'),
          ),
        ));
      }
    }
    out.sort((a, b) {
      final byDive = b.at.compareTo(a.at);
      if (byDive != 0) return byDive;
      final sameDive = a.dive.compareTo(b.dive);
      if (sameDive != 0) return sameDive;
      final byTime = b.entry.item.takenAt.compareTo(a.entry.item.takenAt);
      return byTime != 0 ? byTime : a.entry.item.id.compareTo(b.entry.item.id);
    });
    return [for (final o in out) o.entry];
  }

  /// The gear used on [diveId], every way gear reaches a dive.
  Future<Set<String>> gearOnDive(String diveId) async => {
    for (final row in await gearUsageForDives(_db, [diveId])) row.equipmentId,
  };

  /// Deletes and tombstones every link of [mediaIds], for the photos' own
  /// delete: a cascade writes no tombstone, so a peer would keep the links.
  /// Runs inside the caller's transaction and does not notify.
  Future<void> deleteForMedia(List<String> mediaIds) async {
    for (final chunk in seriesIdChunks(mediaIds.toSet().toList())) {
      await _deleteLinks([
        for (final r in await _linksOfMedia(chunk)) r.read<String>('id'),
      ]);
    }
  }

  /// Deletes and tombstones every link of [equipmentId], for the item's own
  /// delete. Runs inside the caller's transaction and does not notify.
  Future<void> deleteForEquipment(String equipmentId) async {
    await _deleteLinks([
      for (final r in await _linksOfEquipment(equipmentId))
        r.read<String>('id'),
    ]);
  }

  Future<List<QueryRow>> _linksOfMedia(List<String> mediaIds) => _db
      .customSelect(
        'SELECT id, media_id, equipment_id FROM media_equipment '
        'WHERE media_id IN (${_marks(mediaIds)}) ORDER BY created_at, id',
        variables: _vars(mediaIds),
        readsFrom: {_db.mediaEquipment},
      )
      .get();

  Future<List<QueryRow>> _linksOfEquipment(String equipmentId) => _db
      .customSelect(
        'SELECT id, media_id, equipment_id FROM media_equipment '
        'WHERE equipment_id = ? ORDER BY created_at, id',
        variables: [Variable.withString(equipmentId)],
        readsFrom: {_db.mediaEquipment},
      )
      .get();

  Future<void> _deleteLinks(List<String> linkIds) async {
    for (final chunk in seriesIdChunks(linkIds)) {
      await _db.customUpdate(
        'DELETE FROM media_equipment WHERE id IN (${_marks(chunk)})',
        variables: _vars(chunk),
        updates: {_db.mediaEquipment},
        updateKind: UpdateKind.delete,
      );
      for (final id in chunk) {
        await _syncRepository.logDeletion(
          entityType: _entityType,
          recordId: id,
        );
      }
    }
  }

  /// Inserts in the given order, `created_at` is `now + index` so the read
  /// order never falls to random uuids. A pair that raced in since the
  /// caller's read inserts nothing and is not marked pending.
  Future<void> _insertPairs(
    List<({String mediaId, String equipmentId})> pairs,
  ) async {
    if (pairs.isEmpty) return;
    // A photo or gear item deleted since the caller read it (by sync, or
    // in another window) is skipped: its foreign key would fail the whole
    // save the link is written in.
    final media = await existingRowIds(_db, _db.media, {
      for (final p in pairs) p.mediaId,
    });
    final gear = await existingRowIds(_db, _db.equipment, {
      for (final p in pairs) p.equipmentId,
    });
    final live = [
      for (final p in pairs)
        if (media.contains(p.mediaId) && gear.contains(p.equipmentId)) p,
    ];
    final now = DateTime.now().millisecondsSinceEpoch;
    for (var i = 0; i < live.length; i++) {
      final id = _uuid.v4();
      final inserted = await _db.customUpdate(
        'INSERT INTO media_equipment (id, media_id, equipment_id, created_at) '
        'VALUES (?, ?, ?, ?) ON CONFLICT DO NOTHING',
        variables: [
          Variable.withString(id),
          Variable.withString(live[i].mediaId),
          Variable.withString(live[i].equipmentId),
          Variable.withInt(now + i),
        ],
        updates: {_db.mediaEquipment},
        updateKind: UpdateKind.insert,
      );
      if (inserted == 0) continue;
      await _syncRepository.markRecordPending(
        entityType: _entityType,
        recordId: id,
        localUpdatedAt: now,
      );
    }
  }

  static String _marks(List<String> ids) =>
      List.filled(ids.length, '?').join(', ');

  static List<Variable<String>> _vars(List<String> ids) => [
    for (final id in ids) Variable.withString(id),
  ];
}
