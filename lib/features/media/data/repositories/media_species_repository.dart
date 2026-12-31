import 'dart:math';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/data/visibility/visibility_filter.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/database_service.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';
import 'package:submersion/core/util/wall_clock_utc.dart';
import 'package:submersion/features/media/data/repositories/media_owner_link_repository.dart';
import 'package:submersion/features/media/data/repositories/media_row_mapper.dart';
import 'package:submersion/features/media/domain/value_objects/media_owners.dart';
import 'package:submersion/features/media/domain/entities/media_item.dart';
import 'package:submersion/features/media/domain/entities/media_library_filter.dart';
import 'package:submersion/features/media/domain/entities/species_media_count.dart';
import 'package:submersion/features/media/domain/entities/species_tag_candidate_group.dart';
import 'package:submersion/features/media/domain/entities/species_tag_chip.dart';
import 'package:submersion/core/database/media_owner_sql.dart';

/// Species tags on photos: the `media_species` link table.
///
/// A tag sits on a photo that already belongs to a dive or a site; this
/// repository never creates media rows. The row is write-once but carries
/// its own `hlc` (v195). Adding a tag marks the row pending, and that is
/// what stamps the clock; the incremental export then filters on it.
/// Removing a tag tombstones the row by id.
///
/// Riding the parent `media.hlc` instead, as this table did until v195,
/// published nothing, because tagging a photo never edits the photo
/// (issue #1638).
class MediaSpeciesRepository {
  /// [database] is the open logbook unless given: the Identify viewer gives
  /// its own in-memory one (issue #5122), and sync bookkeeping goes there
  /// with the rows.
  MediaSpeciesRepository({AppDatabase? database})
    : _database = database,
      _syncRepository = SyncRepository(database: database);

  final AppDatabase? _database;
  AppDatabase get _db => _database ?? DatabaseService.instance.database;
  final SyncRepository _syncRepository;
  static const Uuid _uuid = Uuid();

  /// Bound-variable budget per `isIn` chunk, well under SQLite's 999 limit.
  static const int _chunkSize = 500;

  /// Ticks whenever `media_species` changes, from any writer.
  Stream<void> watchTagChanges() =>
      _db.tableUpdates(TableUpdateQuery.onTable(_db.mediaSpecies));

  /// Ticks when a dive or a site changes, which is what moves the date and
  /// site name [getMediaEntriesForSpecies] reads (issue #4740). Narrower than
  /// the dive detail stream, which also ticks on profile and gear writes.
  Stream<void> watchDiveAndSiteChanges() => _db.tableUpdates(
    TableUpdateQuery.allOf([
      TableUpdateQuery.onTable(_db.dives),
      TableUpdateQuery.onTable(_db.diveSites),
    ]),
  );

  Future<List<MediaSpeciesTag>> getTagsForMedia(String mediaId) async {
    final rows =
        await (_db.select(_db.mediaSpecies)
              ..where((t) => t.mediaId.equals(mediaId))
              ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
            .get();
    return rows.map(_tagFromRow).toList();
  }

  /// Tags for many photos in one pass, keyed by media id. Photos without a
  /// tag are absent from the map.
  Future<Map<String, List<MediaSpeciesTag>>> getTagsForMediaIds(
    List<String> mediaIds,
  ) async {
    final result = <String, List<MediaSpeciesTag>>{};
    for (var i = 0; i < mediaIds.length; i += _chunkSize) {
      final chunk = mediaIds.sublist(i, min(i + _chunkSize, mediaIds.length));
      final rows = await (_db.select(
        _db.mediaSpecies,
      )..where((t) => t.mediaId.isIn(chunk))).get();
      for (final row in rows) {
        result.putIfAbsent(row.mediaId, () => []).add(_tagFromRow(row));
      }
    }
    return result;
  }

  /// Tags [mediaId] with [speciesId]. Returns the existing tag when the pair
  /// is already linked: uniqueness lives here, not in a schema constraint.
  ///
  /// [unconfirmed] marks a tag the app applied (issue #4727);
  /// [createdSighting] and [createdSpecies] record what was created for it,
  /// so removing the tag can take them too. A hand tag can carry
  /// [createdSighting] (issue #5845), never the other two. False is stored
  /// as null.
  Future<MediaSpeciesTag> addTag({
    required String mediaId,
    required String speciesId,
    String? sightingId,
    bool unconfirmed = false,
    bool createdSighting = false,
    bool createdSpecies = false,
    String? id,
  }) async {
    final existing = await _findTag(mediaId, speciesId);
    if (existing != null) return _tagFromRow(existing);

    // A caller that writes the same tag on several devices (a merge every
    // polling device makes) gives it one id, so sync folds the copies into
    // one row rather than keeping a tag per device.
    final tagId = id ?? _uuid.v4();
    final now = DateTime.now().millisecondsSinceEpoch;
    await _db
        .into(_db.mediaSpecies)
        .insert(
          MediaSpeciesCompanion(
            id: Value(tagId),
            mediaId: Value(mediaId),
            speciesId: Value(speciesId),
            sightingId: Value(sightingId),
            createdAt: Value(now),
            unconfirmed: Value(_flag(unconfirmed)),
            createdSighting: Value(_flag(createdSighting)),
            createdSpecies: Value(_flag(createdSpecies)),
          ),
        );
    await _syncRepository.markRecordPending(
      entityType: 'mediaSpecies',
      recordId: tagId,
      localUpdatedAt: now,
    );
    SyncEventBus.notifyLocalChange();

    return MediaSpeciesTag(
      id: tagId,
      mediaId: mediaId,
      speciesId: speciesId,
      sightingId: sightingId,
      createdAt: DateTime.fromMillisecondsSinceEpoch(now),
      unconfirmed: unconfirmed,
      createdSighting: createdSighting,
      createdSpecies: createdSpecies,
    );
  }

  /// The tag linking [mediaId] and [speciesId], or null.
  Future<MediaSpeciesTag?> findTag(String mediaId, String speciesId) async {
    final row = await _findTag(mediaId, speciesId);
    return row == null ? null : _tagFromRow(row);
  }

  /// Makes a tag the app applied the diver's own (issue #4727): clears the
  /// unconfirmed and created-species marks and, when given, links
  /// [sightingId]. The created-sighting mark stays (issue #5845): the tag
  /// still created that sighting, so removing the tag later takes it.
  /// [createdSighting] marks a [sightingId] logged now for this tag. The
  /// row's clock is restamped so the confirm reaches peers and wins over
  /// older copies. A hand tag, or no tag, is left alone.
  Future<void> confirmTag({
    required String mediaId,
    required String speciesId,
    String? sightingId,
    bool createdSighting = false,
  }) async {
    final existing = await _findTag(mediaId, speciesId);
    if (existing == null || existing.unconfirmed != 1) return;
    await (_db.update(
      _db.mediaSpecies,
    )..where((t) => t.id.equals(existing.id))).write(
      MediaSpeciesCompanion(
        unconfirmed: const Value(null),
        createdSighting: createdSighting
            ? const Value(1)
            : const Value.absent(),
        createdSpecies: const Value(null),
        sightingId: sightingId == null
            ? const Value.absent()
            : Value(sightingId),
      ),
    );
    await _syncRepository.markRecordPending(
      entityType: 'mediaSpecies',
      recordId: existing.id,
      localUpdatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    SyncEventBus.notifyLocalChange();
  }

  /// Makes [speciesId] the diver's when a tag they confirmed, or tagged by
  /// hand, is removed: no tag of it keeps the "created its species" mark,
  /// so removing the app's tags after it never takes a species the diver
  /// accepted (issue #5845). While that tag remains, it already keeps the
  /// species, so a confirm or hand tag writes no other row: a rewrite would
  /// restamp an app tag with unconfirmed = 1, and that newer copy undoes a
  /// confirm another device made meanwhile. Each cleared tag is restamped so
  /// peers follow.
  Future<void> claimSpecies(String speciesId) async {
    final marked =
        await (_db.select(_db.mediaSpecies)..where(
              (t) => t.speciesId.equals(speciesId) & t.createdSpecies.equals(1),
            ))
            .get();
    for (final row in marked) {
      await (_db.update(_db.mediaSpecies)..where((t) => t.id.equals(row.id)))
          .write(const MediaSpeciesCompanion(createdSpecies: Value(null)));
      await _syncRepository.markRecordPending(
        entityType: 'mediaSpecies',
        recordId: row.id,
        localUpdatedAt: DateTime.now().millisecondsSinceEpoch,
      );
    }
  }

  /// Points the tag linking [mediaId] and [speciesId] at [sightingId], or at
  /// no sighting when null, for media moved onto another dive (issue #5122).
  /// The tag's "created the sighting" mark stays with the old sighting: it
  /// passes to another tag still linking it, if any. The tag keeps a mark
  /// only when [createdSighting] says [sightingId] was logged now for it
  /// (issue #5845). No tag, or a tag already pointing there, is left alone.
  Future<void> setTagSighting({
    required String mediaId,
    required String speciesId,
    required String? sightingId,
    bool createdSighting = false,
  }) async {
    final existing = await _findTag(mediaId, speciesId);
    if (existing == null || existing.sightingId == sightingId) return;
    // The old sighting keeps a tag to take it: the mark passes to another
    // tag still linking it, as a removal hands it on (issue #5845).
    final left = existing.sightingId;
    if (existing.createdSighting == 1 && left != null) {
      final others = [
        for (final t in await tagsForSighting(left))
          if (t.id != existing.id) t,
      ];
      if (others.isNotEmpty) {
        await handOverCreatedMarks(others.first.id, sighting: true);
      }
    }
    await (_db.update(
      _db.mediaSpecies,
    )..where((t) => t.id.equals(existing.id))).write(
      MediaSpeciesCompanion(
        sightingId: Value(sightingId),
        createdSighting: Value(_flag(createdSighting && sightingId != null)),
      ),
    );
    await _syncRepository.markRecordPending(
      entityType: 'mediaSpecies',
      recordId: existing.id,
      localUpdatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    SyncEventBus.notifyLocalChange();
  }

  /// Changes the species of the tag row [tagId] to [speciesId] (issue #5884),
  /// rewriting the same row so its id, notes, box and confirmed state stay
  /// and sync sees one edit rather than a delete and a new tag.
  ///
  /// [relink] also points the tag at [sightingId] (null for no sighting);
  /// [createdSighting], when given, replaces the "created its sighting"
  /// mark. The "created its species" mark is cleared: the species the tag
  /// now names was not made for it.
  ///
  /// When the photo already carries a tag of [speciesId] the two are merged
  /// into that tag, whose id survives: notes are joined, the tag counts as
  /// confirmed unless both are unconfirmed, and the tag being changed is
  /// deleted by id, so peers drop the same row. Returns the tag that is
  /// left, or null when [tagId] does not exist.
  Future<MediaSpeciesTag?> changeTagSpecies({
    required String tagId,
    required String speciesId,
    bool relink = false,
    String? sightingId,
    bool? createdSighting,
    bool mergeExisting = true,
  }) async {
    final row = await (_db.select(
      _db.mediaSpecies,
    )..where((t) => t.id.equals(tagId))).getSingleOrNull();
    if (row == null) return null;
    // Another row of the species on this photo, never the row itself: a
    // caller may hold two rows of one species for a moment (a swap).
    final other = mergeExisting
        ? await (_db.select(_db.mediaSpecies)
                ..where(
                  (t) =>
                      t.mediaId.equals(row.mediaId) &
                      t.speciesId.equals(speciesId) &
                      t.id.isNotValue(row.id),
                )
                ..limit(1))
              .getSingleOrNull()
        : null;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (other != null) {
      final adoptsSighting =
          !relink && other.sightingId == null && row.sightingId != null;
      final notes = [
        for (final n in [other.notes, row.notes])
          if (n != null && n.trim().isNotEmpty) n,
      ];
      await (_db.update(
        _db.mediaSpecies,
      )..where((t) => t.id.equals(other.id))).write(
        MediaSpeciesCompanion(
          notes: Value(notes.isEmpty ? null : notes.join('\n')),
          unconfirmed: Value(
            _flag(other.unconfirmed == 1 && row.unconfirmed == 1),
          ),
          sightingId: relink
              ? Value(sightingId ?? other.sightingId)
              : Value(other.sightingId ?? row.sightingId),
          // The survivor that takes the absorbed tag's sighting takes the
          // mark that the tag created it too, or removing the tag later
          // would orphan a sighting the app made.
          createdSighting: createdSighting == null && !adoptsSighting
              ? const Value.absent()
              : Value(
                  _flag(
                    (createdSighting ?? false) ||
                        other.createdSighting == 1 ||
                        (adoptsSighting && row.createdSighting == 1),
                  ),
                ),
        ),
      );
      await (_db.delete(
        _db.mediaSpecies,
      )..where((t) => t.id.equals(row.id))).go();
      await _syncRepository.logDeletion(
        entityType: 'mediaSpecies',
        recordId: row.id,
      );
      await _syncRepository.markRecordPending(
        entityType: 'mediaSpecies',
        recordId: other.id,
        localUpdatedAt: now,
      );
      SyncEventBus.notifyLocalChange();
      return findTagById(other.id);
    }
    await (_db.update(
      _db.mediaSpecies,
    )..where((t) => t.id.equals(row.id))).write(
      MediaSpeciesCompanion(
        speciesId: Value(speciesId),
        createdSpecies: const Value(null),
        sightingId: relink ? Value(sightingId) : const Value.absent(),
        createdSighting: createdSighting == null
            ? const Value.absent()
            : Value(_flag(createdSighting)),
      ),
    );
    await _syncRepository.markRecordPending(
      entityType: 'mediaSpecies',
      recordId: row.id,
      localUpdatedAt: now,
    );
    SyncEventBus.notifyLocalChange();
    return findTagById(row.id);
  }

  /// Hands the species of a ring of tags round (issue #5884), for changes
  /// that swap or cycle the species of tags on one photo: row `i` takes the
  /// species, the sighting link and the created marks of row `i + 1`, the
  /// last taking the first's. Each row keeps its id, notes and confirmed
  /// state. No two rows are merged: the ring only exchanges the species the
  /// rows already hold, so a swap ends with two tags, not one.
  Future<void> rotateTagSpecies(List<String> tagIds) async {
    if (tagIds.length < 2) return;
    final rows = <MediaSpecy>[];
    for (final id in tagIds) {
      final row = await (_db.select(
        _db.mediaSpecies,
      )..where((t) => t.id.equals(id))).getSingleOrNull();
      if (row == null) return;
      rows.add(row);
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    for (var i = 0; i < rows.length; i++) {
      final from = rows[(i + 1) % rows.length];
      await (_db.update(
        _db.mediaSpecies,
      )..where((t) => t.id.equals(rows[i].id))).write(
        MediaSpeciesCompanion(
          speciesId: Value(from.speciesId),
          sightingId: Value(from.sightingId),
          createdSighting: Value(from.createdSighting),
          createdSpecies: Value(from.createdSpecies),
        ),
      );
      await _syncRepository.markRecordPending(
        entityType: 'mediaSpecies',
        recordId: rows[i].id,
        localUpdatedAt: now,
      );
    }
    SyncEventBus.notifyLocalChange();
  }

  /// Runs [body] as one transaction, so a multi-step species change either
  /// happens whole or not at all. Joins the transaction already open, if any.
  Future<T> inTransaction<T>(Future<T> Function() body) =>
      _db.transaction(body);

  /// The tag row [id], or null.
  Future<MediaSpeciesTag?> findTagById(String id) async {
    final row = await (_db.select(
      _db.mediaSpecies,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    return row == null ? null : _tagFromRow(row);
  }

  /// Every tag the app applied that the diver has not confirmed, on the
  /// media of [diveId] when given, else across the log. [diverId] keeps the
  /// log to that diver's dives and the photos on no dive, the library's
  /// own rule.
  Future<List<MediaSpeciesTag>> unconfirmedTags({
    String? diveId,
    String? diverId,
  }) async {
    final query = _db.select(_db.mediaSpecies)
      ..where((t) => t.unconfirmed.equals(1))
      ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]);
    if (diveId != null) {
      final onDive = _db.selectOnly(_db.mediaOwnerLinks)
        ..addColumns([_db.mediaOwnerLinks.mediaId])
        ..where(_db.mediaOwnerLinks.diveId.equals(diveId));
      query.where((t) => t.mediaId.isInQuery(onDive));
    } else if (diverId != null) {
      final m = _db.media;
      final mine = _db.selectOnly(m)
        ..addColumns([m.id])
        ..where(
          MediaOwnerLinkRepository.onNoDiveOrDiversDive(_db, diverId) &
              VisibilityFilter.tripMediaVisibleTo(_db, m, diverId),
        );
      query.where((t) => t.mediaId.isInQuery(mine));
    }
    return (await query.get()).map(_tagFromRow).toList();
  }

  /// Every tag linking [sightingId], oldest first.
  Future<List<MediaSpeciesTag>> tagsForSighting(String sightingId) async {
    final rows =
        await (_db.select(_db.mediaSpecies)
              ..where((t) => t.sightingId.equals(sightingId))
              ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
            .get();
    return rows.map(_tagFromRow).toList();
  }

  /// Every tag of [speciesId], on any media, oldest first.
  Future<List<MediaSpeciesTag>> tagsOfSpecies(String speciesId) async {
    final rows =
        await (_db.select(_db.mediaSpecies)
              ..where((t) => t.speciesId.equals(speciesId))
              ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
            .get();
    return rows.map(_tagFromRow).toList();
  }

  /// Hands the "created its sighting" and "created its species" marks to
  /// [tagId], another tag of the same sighting or species, when the tag
  /// that held them is removed (issue #4727): the last of them to go then
  /// takes what was created. The species mark only ever goes to another
  /// unconfirmed app tag; the sighting mark to any tag still linking that
  /// sighting (issue #5845). Restamped, so the hand-over reaches peers.
  Future<void> handOverCreatedMarks(
    String tagId, {
    bool sighting = false,
    bool species = false,
  }) async {
    if (!sighting && !species) return;
    await (_db.update(
      _db.mediaSpecies,
    )..where((t) => t.id.equals(tagId))).write(
      MediaSpeciesCompanion(
        createdSighting: sighting ? const Value(1) : const Value.absent(),
        createdSpecies: species ? const Value(1) : const Value.absent(),
      ),
    );
    await _syncRepository.markRecordPending(
      entityType: 'mediaSpecies',
      recordId: tagId,
      localUpdatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    SyncEventBus.notifyLocalChange();
  }

  static int? _flag(bool value) => value ? 1 : null;

  /// Removes the tag linking [mediaId] and [speciesId], tombstoning it by
  /// row id so other devices drop the same row. No-op when absent.
  Future<void> removeTag({
    required String mediaId,
    required String speciesId,
  }) async {
    final existing = await _findTag(mediaId, speciesId);
    if (existing == null) return;

    await (_db.delete(
      _db.mediaSpecies,
    )..where((t) => t.id.equals(existing.id))).go();
    await _syncRepository.logDeletion(
      entityType: 'mediaSpecies',
      recordId: existing.id,
    );
    SyncEventBus.notifyLocalChange();
  }

  /// Every photo tagged with [speciesId], newest first, once each.
  ///
  /// Scoped to [diverId] through the photo's dive while keeping site-only
  /// photos, the library's own rule (`media.dive_id IS NULL OR
  /// dives.diver_id = ?`). [diveId] narrows to that dive's photos in SQL,
  /// same ordering, for the viewer a sighting row opens.
  Future<List<MediaItem>> getMediaForSpecies(
    String speciesId, {
    String? diverId,
    String? diveId,
  }) async => [
    for (final entry in await getMediaEntriesForSpecies(
      speciesId,
      diverId: diverId,
      diveId: diveId,
    ))
      entry.item,
  ];

  /// [getMediaForSpecies] with each photo's dive date and site name, which
  /// the species page captions its photos with (issue #4740). The date is
  /// null for a photo with no dive, and the site name for a dive with no
  /// site. Each photo appears once.
  Future<List<MediaLibraryEntry>> getMediaEntriesForSpecies(
    String speciesId, {
    String? diverId,
    String? diveId,
  }) async {
    final m = _db.media;
    final d = _db.dives;
    final s = _db.diveSites;
    final query =
        _db.select(m, distinct: true).join([
            innerJoin(
              _db.mediaSpecies,
              _db.mediaSpecies.mediaId.equalsExp(m.id),
              useColumns: false,
            ),
            leftOuterJoin(
              _db.mediaEnrichment,
              enrichmentJoinOn(_db, diveId: diveId),
            ),
            // Only the two columns an entry carries: a dive row is wide,
            // and DISTINCT compares every column selected. The photo's
            // first dive (issue #5272).
            leftOuterJoin(
              d,
              MediaOwnerLinkRepository.joinsFirstOwner(d, MediaOwnerKind.dive),
              useColumns: false,
            ),
            leftOuterJoin(s, s.id.equalsExp(d.siteId), useColumns: false),
          ])
          ..addColumns([d.diveDateTime, s.name])
          ..where(
            _db.mediaSpecies.speciesId.equals(speciesId) &
                _diverScope(diverId) &
                (diveId == null
                    ? const Constant(true)
                    : MediaOwnerLinkRepository.ownedBy(
                        _db,
                        MediaOwnerKind.dive,
                        diveId,
                      )),
          )
          ..orderBy([
            OrderingTerm.desc(m.takenAt),
            OrderingTerm.asc(m.id),
            // Ties a photo's enrichment rows, so the same one always wins.
            OrderingTerm.asc(_db.mediaEnrichment.id),
          ]);
    final rows = await query.get();
    // media_enrichment is keyed by its own id, so a sync can leave a photo
    // two rows (one per device that enriched it); keep the photo once.
    final seen = <String>{};
    return [
      for (final row in rows)
        if (seen.add(row.readTable(m).id)) _speciesEntry(row),
    ];
  }

  /// One row of [getMediaEntriesForSpecies] as an entry.
  MediaLibraryEntry _speciesEntry(TypedResult row) {
    final diveDateTime = row.read(_db.dives.diveDateTime);
    return MediaLibraryEntry(
      item: mediaItemFromRow(
        row.readTable(_db.media),
        row.readTableOrNull(_db.mediaEnrichment),
      ),
      diveDateTime: diveDateTime == null
          ? null
          : wallClockUtcFromMillis(diveDateTime),
      siteName: row.read(_db.diveSites.name),
    );
  }

  /// Photos the diver could tag with [speciesId]: the photos and videos on
  /// dives with a sighting of it that carry no tag for it yet, grouped by
  /// dive, newest dive first. Documents are not candidates.
  Future<List<SpeciesTagCandidateGroup>> getTagCandidatesForSpecies(
    String speciesId, {
    String? diverId,
  }) async {
    final diverClause = diverId != null ? 'AND d.diver_id = ?' : '';
    final diveRows = await _db
        .customSelect(
          '''
      SELECT s.id AS sighting_id, d.id AS dive_id, d.dive_number,
             d.dive_date_time, ds.name AS site_name
      FROM sightings s
      JOIN dives d ON d.id = s.dive_id
      LEFT JOIN dive_sites ds ON ds.id = d.site_id
      WHERE s.species_id = ? $diverClause
      ORDER BY d.dive_date_time DESC, s.id ASC
    ''',
          variables: [
            Variable.withString(speciesId),
            if (diverId != null) Variable.withString(diverId),
          ],
        )
        .get();
    if (diveRows.isEmpty) return const [];

    // One group per dive even if the dive logged the species twice.
    final seenDives = <String>{};
    final headers = diveRows
        .where((r) => seenDives.add(r.read<String>('dive_id')))
        .toList();
    final diveIds = headers.map((r) => r.read<String>('dive_id')).toList();

    final taggedIds = _db.selectOnly(_db.mediaSpecies)
      ..addColumns([_db.mediaSpecies.mediaId])
      ..where(_db.mediaSpecies.speciesId.equals(speciesId));
    final m = _db.media;
    // Chunked like the id lookups above: a species logged on many dives
    // would otherwise push `IN (...)` past SQLite's bound-variable limit.
    final byDive = <String, List<MediaItem>>{};
    for (var i = 0; i < diveIds.length; i += _chunkSize) {
      final chunk = diveIds.sublist(i, min(i + _chunkSize, diveIds.length));
      // Through the owner links: a photo on two of the dives is a
      // candidate under each, with that dive's enrichment (issue #5272),
      // the newest row when sync left two for one dive (issue #5787).
      final l = _db.mediaOwnerLinks;
      final e = _db.mediaEnrichment;
      final mediaQuery =
          _db.select(m).join([
              innerJoin(l, l.mediaId.equalsExp(m.id)),
              leftOuterJoin(
                e,
                e.mediaId.equalsExp(m.id) &
                    e.diveId.equalsExp(l.diveId) &
                    enrichmentIsNewestOfItsDive(),
              ),
            ])
            ..where(l.diveId.isIn(chunk) & m.id.isNotInQuery(taggedIds))
            ..orderBy([OrderingTerm.asc(m.takenAt), OrderingTerm.asc(m.id)]);
      for (final row in await mediaQuery.get()) {
        final item = mediaItemFromRow(row.readTable(m), row.readTableOrNull(e));
        if (item.isDocument) continue;
        byDive.putIfAbsent(row.readTable(l).diveId!, () => []).add(item);
      }
    }

    return [
      for (final r in headers)
        if (byDive[r.read<String>('dive_id')] case final items?
            when items.isNotEmpty)
          SpeciesTagCandidateGroup(
            diveId: r.read<String>('dive_id'),
            diveNumber: r.read<int?>('dive_number'),
            diveDateTime: wallClockUtcFromMillis(r.read<int>('dive_date_time')),
            siteName: r.read<String?>('site_name'),
            sightingId: r.read<String>('sighting_id'),
            items: items,
          ),
    ];
  }

  /// The species tagged on one photo, in tag order, with what a chip needs.
  /// `rowid` breaks same-millisecond ties in insertion order; the uuid id
  /// would shuffle them.
  Future<List<SpeciesTagChip>> getTagChipsForMedia(String mediaId) async {
    final rows = await _db
        .customSelect(
          '''
      SELECT sp.id, sp.common_name, sp.category, sp.is_built_in,
        ms.unconfirmed
      FROM media_species ms
      JOIN species sp ON sp.id = ms.species_id
      WHERE ms.media_id = ?
      ORDER BY ms.created_at ASC, ms.rowid ASC
    ''',
          variables: [Variable.withString(mediaId)],
        )
        .get();
    return rows.map((row) {
      final categoryName = row.read<String>('category');
      return SpeciesTagChip(
        speciesId: row.read<String>('id'),
        storedName: row.read<String>('common_name'),
        category: SpeciesCategory.values.firstWhere(
          (c) => c.name == categoryName,
          orElse: () => SpeciesCategory.other,
        ),
        isBuiltIn: row.read<bool>('is_built_in'),
        unconfirmed: row.readNullable<int>('unconfirmed') == 1,
      );
    }).toList();
  }

  /// How many distinct photos and videos on [diveId] are tagged with each
  /// species. Videos are counted apart, so the dive page can call them
  /// videos (issue #5177); every other tagged item counts as a photo, as
  /// the dive's species viewer shows it among the photos.
  Future<Map<String, SpeciesMediaCount>> getMediaCountsBySpeciesForDive(
    String diveId,
  ) async {
    final rows = await _db
        .customSelect(
          '''
      SELECT ms.species_id,
             COUNT(DISTINCT CASE WHEN m.file_type = 'video'
                                 THEN NULL ELSE ms.media_id END) AS photos,
             COUNT(DISTINCT CASE WHEN m.file_type = 'video'
                                 THEN ms.media_id END) AS videos
      FROM media_species ms
      JOIN media m ON m.id = ms.media_id
      WHERE ${mediaOwnedBySql('m', 'dive_id', '?')}
      GROUP BY ms.species_id
    ''',
          variables: [Variable.withString(diveId)],
        )
        .get();
    return {
      for (final row in rows)
        row.read<String>('species_id'): SpeciesMediaCount(
          photos: row.read<int>('photos'),
          videos: row.read<int>('videos'),
        ),
    };
  }

  /// The newest tagged photo per species, for cover thumbnails. Derived,
  /// never chosen: a chosen cover would live on the species row, and
  /// built-in species rows never sync. [speciesIds] narrows it to those
  /// species.
  Future<Map<String, MediaItem>> getCoverMediaBySpecies({
    String? diverId,
    List<String>? speciesIds,
  }) async {
    if (speciesIds != null && speciesIds.isEmpty) return const {};
    final diverClause = diverId != null
        ? "AND (${mediaFirstOwnerSql('m', 'dive_id')} IS NULL "
              'OR d.diver_id = ?) '
              'AND ${VisibilityFilter.tripMediaVisibleSql('m', '?')}'
        : '';
    final speciesClause = speciesIds == null
        ? ''
        : 'AND ms.species_id IN '
              '(${List.filled(speciesIds.length, '?').join(', ')})';
    final rows = await _db
        .customSelect(
          '''
      SELECT species_id, media_id FROM (
        SELECT ms.species_id, ms.media_id,
               ROW_NUMBER() OVER (
                 PARTITION BY ms.species_id
                 ORDER BY m.taken_at DESC, m.id ASC
               ) AS rn
        FROM media_species ms
        JOIN media m ON m.id = ms.media_id
        LEFT JOIN dives d ON d.id = ${mediaFirstOwnerSql('m', 'dive_id')}
        WHERE 1=1 $diverClause $speciesClause
      ) WHERE rn = 1
    ''',
          variables: [
            // The dive and the trip halves of the diver clause.
            if (diverId != null) ...[
              Variable.withString(diverId),
              Variable.withString(diverId),
            ],
            ...?speciesIds?.map(Variable.withString),
          ],
        )
        .get();
    if (rows.isEmpty) return const {};
    final coverIdBySpecies = {
      for (final row in rows)
        row.read<String>('species_id'): row.read<String>('media_id'),
    };
    final items = await _getMediaByIds(coverIdBySpecies.values.toList());
    return {
      for (final entry in coverIdBySpecies.entries)
        entry.key: ?items[entry.value],
    };
  }

  /// Tag rows per species, the photo-side twin of
  /// `SpeciesRepository.sightingCountsBySpecies`.
  Future<Map<String, int>> tagCountsBySpecies() async {
    final rows = await _db
        .customSelect(
          'SELECT species_id, COUNT(*) AS n FROM media_species '
          'GROUP BY species_id',
        )
        .get();
    return {
      for (final row in rows)
        row.read<String>('species_id'): row.read<int>('n'),
    };
  }

  Future<Map<String, MediaItem>> _getMediaByIds(List<String> ids) async {
    final m = _db.media;
    final result = <String, MediaItem>{};
    for (var i = 0; i < ids.length; i += _chunkSize) {
      final chunk = ids.sublist(i, min(i + _chunkSize, ids.length));
      final query = _db.select(m).join([
        leftOuterJoin(_db.mediaEnrichment, enrichmentJoinOn(_db)),
      ])..where(m.id.isIn(chunk));
      for (final row in await query.get()) {
        final item = mediaItemFromRow(
          row.readTable(m),
          row.readTableOrNull(_db.mediaEnrichment),
        );
        result[item.id] = item;
      }
    }
    return result;
  }

  Expression<bool> _diverScope(String? diverId) {
    if (diverId == null) return const Constant(true);
    return MediaOwnerLinkRepository.onNoDiveOrDiversDive(_db, diverId) &
        VisibilityFilter.tripMediaVisibleTo(_db, _db.media, diverId);
  }

  Future<MediaSpecy?> _findTag(String mediaId, String speciesId) =>
      (_db.select(_db.mediaSpecies)
            ..where(
              (t) => t.mediaId.equals(mediaId) & t.speciesId.equals(speciesId),
            )
            ..limit(1))
          .getSingleOrNull();

  MediaSpeciesTag _tagFromRow(MediaSpecy row) => MediaSpeciesTag(
    id: row.id,
    mediaId: row.mediaId,
    speciesId: row.speciesId,
    sightingId: row.sightingId,
    bboxX: row.bboxX,
    bboxY: row.bboxY,
    bboxWidth: row.bboxWidth,
    bboxHeight: row.bboxHeight,
    notes: row.notes,
    createdAt: DateTime.fromMillisecondsSinceEpoch(row.createdAt),
    unconfirmed: row.unconfirmed == 1,
    createdSighting: row.createdSighting == 1,
    createdSpecies: row.createdSpecies == 1,
    hlc: row.hlc,
  );
}
