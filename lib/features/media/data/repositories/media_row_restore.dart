import 'package:drift/drift.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/existing_row_ids.dart';
import 'package:submersion/core/services/sync/sync_fact_groups.dart';
import 'package:submersion/features/dive_log/data/repositories/series_id_chunks.dart';
import 'package:submersion/features/media/data/repositories/media_owner_link_repository.dart';
import 'package:submersion/features/media/domain/value_objects/media_owners.dart';

/// Media rows a delete is about to remove, with the rows that hang off
/// them, so an undo can put them back (issue #2718). Enrichment, tag links
/// (issue #1970) and people tags (issue #1745) are deleted and tombstoned
/// explicitly; species tags go by the foreign-key cascade, which writes no
/// tombstone.
class MediaRowsSnapshot {
  final List<MediaData> rows;
  final List<MediaSpecy> species;
  final List<MediaEnrichmentData> enrichment;
  final List<MediaTag> tags;
  final List<MediaPeopleData> people;

  /// Found divers not to be asked about (issue #5887).
  final List<MediaDiverDismissal> diverDismissals;

  /// Gear linked to the photos (issue #5046).
  final List<MediaEquipmentData> gearLinks;

  /// The records the photos belong to (issue #5272).
  final List<MediaOwnerLink> ownerLinks;

  const MediaRowsSnapshot({
    this.rows = const [],
    this.species = const [],
    this.enrichment = const [],
    this.tags = const [],
    this.people = const [],
    this.diverDismissals = const [],
    this.gearLinks = const [],
    this.ownerLinks = const [],
  });
}

/// Reads media [ids] and their species tags, enrichment and tag links. Read
/// it before the delete, while the rows still exist.
Future<MediaRowsSnapshot> readMediaRows(
  AppDatabase db,
  List<String> ids,
) async {
  if (ids.isEmpty) return const MediaRowsSnapshot();
  final rows = <MediaData>[];
  final species = <MediaSpecy>[];
  final enrichment = <MediaEnrichmentData>[];
  final tags = <MediaTag>[];
  final people = <MediaPeopleData>[];
  final diverDismissals = <MediaDiverDismissal>[];
  final gearLinks = <MediaEquipmentData>[];
  final ownerLinks = <MediaOwnerLink>[];
  for (final chunk in seriesIdChunks(ids)) {
    ownerLinks.addAll(
      await (db.select(db.mediaOwnerLinks)
            ..where((t) => t.mediaId.isIn(chunk))
            ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
          .get(),
    );
    rows.addAll(
      await (db.select(db.media)..where((t) => t.id.isIn(chunk))).get(),
    );
    species.addAll(
      await (db.select(
        db.mediaSpecies,
      )..where((t) => t.mediaId.isIn(chunk))).get(),
    );
    enrichment.addAll(
      await (db.select(
        db.mediaEnrichment,
      )..where((t) => t.mediaId.isIn(chunk))).get(),
    );
    tags.addAll(
      await (db.select(
        db.mediaTags,
      )..where((t) => t.mediaId.isIn(chunk))).get(),
    );
    people.addAll(
      await (db.select(
        db.mediaPeople,
      )..where((t) => t.mediaId.isIn(chunk))).get(),
    );
    diverDismissals.addAll(
      await (db.select(
        db.mediaDiverDismissals,
      )..where((t) => t.mediaId.isIn(chunk))).get(),
    );
    gearLinks.addAll(
      await (db.select(
        db.mediaEquipment,
      )..where((t) => t.mediaId.isIn(chunk))).get(),
    );
  }
  return MediaRowsSnapshot(
    rows: rows,
    species: species,
    enrichment: enrichment,
    tags: tags,
    people: people,
    diverDismissals: diverDismissals,
    gearLinks: gearLinks,
    ownerLinks: ownerLinks,
  );
}

/// The sites among [siteIds] each media row is linked to, read before a
/// site delete removes the links, so an undo can link them back. A photo
/// can be on several of them (issue #5272).
Future<Map<String, Set<String>>> readMediaSiteIds(
  AppDatabase db,
  List<String> siteIds,
) async {
  if (siteIds.isEmpty) return const {};
  final l = db.mediaOwnerLinks;
  final result = <String, Set<String>>{};
  for (final chunk in seriesIdChunks(siteIds.toSet().toList())) {
    for (final row
        in await (db.selectOnly(l)
              ..addColumns([l.mediaId, l.siteId])
              ..where(l.siteId.isIn(chunk)))
            .get()) {
      final String mediaId = row.read(l.mediaId)!;
      final String siteId = row.read(l.siteId)!;
      result.putIfAbsent(mediaId, () => <String>{}).add(siteId);
    }
  }
  return result;
}

/// Puts the rows of [snapshot] back under their own ids, drops their
/// tombstones and marks them pending with fresh clocks, facts included, as
/// [MediaRepository.createMedia] does for a new row. A link whose target
/// was deleted since is cleared, as its foreign key's SET NULL would have;
/// a species tag, enrichment row, tag link or people tag whose parent is
/// gone is skipped. A row
/// already present is left alone. Returns the media rows it put back.
Future<List<MediaData>> restoreMediaRows(
  AppDatabase db,
  SyncRepository syncRepository,
  MediaRowsSnapshot snapshot, {
  required int now,
}) => db.transaction(() async {
  final rows = snapshot.rows;
  final dives = await existingRowIds(db, db.dives, {
    for (final r in snapshot.enrichment) r.diveId,
  });
  final buddies = await existingRowIds(db, db.buddies, {
    for (final r in rows) ?r.signerId,
  });
  String? kept(String? id, Set<String> existing) =>
      id != null && existing.contains(id) ? id : null;

  final restored = <MediaData>[];
  for (final row in rows) {
    final inserted = await db
        .into(db.media)
        .insertReturningOrNull(
          row.copyWith(signerId: Value(kept(row.signerId, buddies))),
          onConflict: DoNothing<$MediaTable, MediaData>(target: const []),
        );
    if (inserted == null) continue;
    // Left in place, the delete's tombstone would ride the next changeset
    // beside the row and delete it on every peer.
    await syncRepository.removeDeletion(entityType: 'media', recordId: row.id);
    await syncRepository.markRecordPending(
      entityType: 'media',
      recordId: row.id,
      localUpdatedAt: now,
      alsoStamp: SyncFactGroups.of('media'),
    );
    restored.add(inserted);
  }

  final back = {for (final r in restored) r.id};
  // Owner links to records that still exist (issue #5272); one to a record
  // deleted since is skipped, as its cascade would have removed it.
  final ownerRepo = MediaOwnerLinkRepository(
    db: db,
    syncRepository: syncRepository,
  );
  for (final link in snapshot.ownerLinks) {
    if (!back.contains(link.mediaId)) continue;
    final ref = _refOfLink(link);
    if (ref == null) continue;
    await ownerRepo.link(link.mediaId, ref, notify: false);
  }
  await _republishIdentifications(db, syncRepository, back, now: now);
  final species = await existingRowIds(db, db.species, {
    for (final r in snapshot.species) r.speciesId,
  });
  final sightings = await existingRowIds(db, db.sightings, {
    for (final r in snapshot.species) ?r.sightingId,
  });
  for (final r in snapshot.species) {
    if (!back.contains(r.mediaId) || !species.contains(r.speciesId)) continue;
    final inserted = await db
        .into(db.mediaSpecies)
        .insertReturningOrNull(
          r.copyWith(sightingId: Value(kept(r.sightingId, sightings))),
          onConflict: DoNothing<$MediaSpeciesTable, MediaSpecy>(
            target: const [],
          ),
        );
    if (inserted == null) continue;
    await syncRepository.markRecordPending(
      entityType: 'mediaSpecies',
      recordId: r.id,
      localUpdatedAt: now,
    );
  }
  for (final r in snapshot.enrichment) {
    if (!back.contains(r.mediaId) || !dives.contains(r.diveId)) continue;
    final inserted = await db
        .into(db.mediaEnrichment)
        .insertReturningOrNull(
          r,
          onConflict: DoNothing<$MediaEnrichmentTable, MediaEnrichmentData>(
            target: const [],
          ),
        );
    if (inserted == null) continue;
    await syncRepository.removeDeletion(
      entityType: 'mediaEnrichment',
      recordId: r.id,
    );
    await syncRepository.markRecordPending(
      entityType: 'mediaEnrichment',
      recordId: r.id,
      localUpdatedAt: now,
    );
  }
  final tags = await existingRowIds(db, db.tags, {
    for (final r in snapshot.tags) r.tagId,
  });
  for (final r in snapshot.tags) {
    if (!back.contains(r.mediaId) || !tags.contains(r.tagId)) continue;
    final inserted = await db
        .into(db.mediaTags)
        .insertReturningOrNull(
          r,
          onConflict: DoNothing<$MediaTagsTable, MediaTag>(target: const []),
        );
    if (inserted == null) continue;
    await syncRepository.removeDeletion(
      entityType: 'mediaTags',
      recordId: r.id,
    );
    await syncRepository.markRecordPending(
      entityType: 'mediaTags',
      recordId: r.id,
      localUpdatedAt: now,
    );
  }
  // Gear links (issue #5046), to gear that still exists.
  final linkedGear = await existingRowIds(db, db.equipment, {
    for (final r in snapshot.gearLinks) r.equipmentId,
  });
  for (final r in snapshot.gearLinks) {
    if (!back.contains(r.mediaId) || !linkedGear.contains(r.equipmentId)) {
      continue;
    }
    final inserted = await db
        .into(db.mediaEquipment)
        .insertReturningOrNull(
          r,
          onConflict: DoNothing<$MediaEquipmentTable, MediaEquipmentData>(
            target: const [],
          ),
        );
    if (inserted == null) continue;
    await syncRepository.removeDeletion(
      entityType: 'mediaEquipment',
      recordId: r.id,
    );
    await syncRepository.markRecordPending(
      entityType: 'mediaEquipment',
      recordId: r.id,
      localUpdatedAt: now,
    );
  }
  final taggedBuddies = await existingRowIds(db, db.buddies, {
    for (final r in snapshot.people) ?r.buddyId,
  });
  final taggedDivers = await existingRowIds(db, db.divers, {
    for (final r in snapshot.people) ?r.diverId,
  });
  for (final r in snapshot.people) {
    final personBack = r.buddyId != null
        ? taggedBuddies.contains(r.buddyId)
        : taggedDivers.contains(r.diverId);
    if (!back.contains(r.mediaId) || !personBack) continue;
    final inserted = await db
        .into(db.mediaPeople)
        .insertReturningOrNull(
          r.copyWith(updatedAt: now),
          onConflict: DoNothing<$MediaPeopleTable, MediaPeopleData>(
            target: const [],
          ),
        );
    if (inserted == null) continue;
    await syncRepository.removeDeletion(
      entityType: 'mediaPeople',
      recordId: r.id,
    );
    await syncRepository.markRecordPending(
      entityType: 'mediaPeople',
      recordId: r.id,
      localUpdatedAt: now,
    );
  }
  for (final r in snapshot.diverDismissals) {
    if (!back.contains(r.mediaId)) continue;
    final inserted = await db
        .into(db.mediaDiverDismissals)
        .insertReturningOrNull(
          r.copyWith(updatedAt: now),
          onConflict:
              DoNothing<$MediaDiverDismissalsTable, MediaDiverDismissal>(
                target: const [],
              ),
        );
    if (inserted == null) continue;
    await syncRepository.removeDeletion(
      entityType: 'mediaDiverDismissals',
      recordId: r.id,
    );
    await syncRepository.markRecordPending(
      entityType: 'mediaDiverDismissals',
      recordId: r.id,
      localUpdatedAt: now,
    );
  }
  return restored;
});

/// Links each media row of [siteIds] (media id -> its sites) back to those
/// sites, pending. A site or photo that no longer exists is skipped.
Future<void> relinkMediaToSites(
  AppDatabase db,
  SyncRepository syncRepository,
  Map<String, Set<String>> siteIds, {
  required int now,
}) => db.transaction(() async {
  final repo = MediaOwnerLinkRepository(db: db, syncRepository: syncRepository);
  for (final MapEntry(key: id, value: sites) in siteIds.entries) {
    for (final siteId in sites) {
      await repo.link(
        id,
        MediaOwnerRef(MediaOwnerKind.site, siteId),
        notify: false,
      );
    }
  }
});

MediaOwnerRef? _refOfLink(MediaOwnerLink link) => switch (link) {
  MediaOwnerLink(diveId: final id?) => MediaOwnerRef(MediaOwnerKind.dive, id),
  MediaOwnerLink(siteId: final id?) => MediaOwnerRef(MediaOwnerKind.site, id),
  MediaOwnerLink(tripId: final id?) => MediaOwnerRef(MediaOwnerKind.trip, id),
  MediaOwnerLink(equipmentId: final id?) => MediaOwnerRef(
    MediaOwnerKind.equipment,
    id,
  ),
  MediaOwnerLink(diveCenterId: final id?) => MediaOwnerRef(
    MediaOwnerKind.diveCenter,
    id,
  ),
  _ => null,
};

/// Marks the marine life results of media an undo put [back] pending
/// (issue #4876). They are never deleted here while a delete can be undone,
/// but a peer sweeps them once the media's tombstone reaches it, so without
/// this it would never see them again.
Future<void> _republishIdentifications(
  AppDatabase db,
  SyncRepository syncRepository,
  Set<String> back, {
  required int now,
}) async {
  if (back.isEmpty) return;
  final ids = back.toList();
  for (final chunk in seriesIdChunks(ids)) {
    final runs = db.mediaIdentificationRuns;
    final rows = db.mediaIdentifications;
    final crops = db.mediaIdentificationCrops;
    final published = [
      (
        type: 'mediaIdentificationRuns',
        ids:
            await (db.selectOnly(runs)
                  ..addColumns([runs.mediaId])
                  ..where(runs.mediaId.isIn(chunk)))
                .map((r) => r.read(runs.mediaId)!)
                .get(),
      ),
      (
        type: 'mediaIdentifications',
        ids:
            await (db.selectOnly(rows)
                  ..addColumns([rows.id])
                  ..where(rows.mediaId.isIn(chunk)))
                .map((r) => r.read(rows.id)!)
                .get(),
      ),
      (
        type: 'mediaIdentificationCrops',
        ids:
            await (db.selectOnly(crops)
                  ..addColumns([crops.id])
                  ..where(crops.mediaId.isIn(chunk)))
                .map((r) => r.read(crops.id)!)
                .get(),
      ),
    ];
    for (final entity in published) {
      await syncRepository.markRecordsPending(
        entityType: entity.type,
        recordIds: entity.ids,
        localUpdatedAt: now,
      );
    }
  }
}
