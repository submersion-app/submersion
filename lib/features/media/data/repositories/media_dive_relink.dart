import 'package:drift/drift.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/data/repositories/series_id_chunks.dart';
import 'package:submersion/features/media/data/repositories/media_owner_link_repository.dart';
import 'package:submersion/features/media/domain/value_objects/media_owners.dart';

/// Moving photos between dives when dives merge, consolidate or come back
/// on an undo (issue #5272): a photo names its dives in owner links, and may
/// be on several.

/// The dives among [diveIds] each media row is linked to, read before a
/// merge moves the links, so an undo can put them back.
Future<Map<String, Set<String>>> readMediaDiveIds(
  AppDatabase db,
  Iterable<String> diveIds,
) async {
  final l = db.mediaOwnerLinks;
  final result = <String, Set<String>>{};
  for (final chunk in seriesIdChunks(diveIds.toSet().toList())) {
    for (final row
        in await (db.selectOnly(l)
              ..addColumns([l.mediaId, l.diveId])
              ..where(l.diveId.isIn(chunk)))
            .get()) {
      final String mediaId = row.read(l.mediaId)!;
      final String diveId = row.read(l.diveId)!;
      result.putIfAbsent(mediaId, () => <String>{}).add(diveId);
    }
  }
  return result;
}

/// Moves each photo's links to the dives in [byMedia] onto [toDiveId]: the
/// photo is linked there, and its links to those dives go, tombstoned.
Future<void> moveMediaDiveLinks(
  AppDatabase db,
  SyncRepository sync,
  Map<String, Set<String>> byMedia,
  String toDiveId,
) async {
  final links = MediaOwnerLinkRepository(db: db, syncRepository: sync);
  final target = MediaOwnerRef(MediaOwnerKind.dive, toDiveId);
  for (final MapEntry(key: mediaId, value: dives) in byMedia.entries) {
    // Off the sources first: a signature belongs to one dive for good, so
    // it can take the merged dive only once it is on none.
    for (final dive in dives) {
      if (dive == toDiveId) continue;
      await links.unlink(
        mediaId,
        MediaOwnerRef(MediaOwnerKind.dive, dive),
        notify: false,
      );
    }
    await links.link(mediaId, target, notify: false);
  }
}

/// The species tags pointing at [sightingIds], read before a merge or
/// consolidation replaces those sightings, so an undo can point them back.
Future<List<MediaSpecy>> readSightingTags(
  AppDatabase db,
  Iterable<String> sightingIds,
) async => [
  for (final chunk in seriesIdChunks(sightingIds.toSet().toList()))
    ...await (db.select(
      db.mediaSpecies,
    )..where((t) => t.sightingId.isIn(chunk))).get(),
];

/// Points each species tag on one of [fromSightingIds] at [toDiveId]'s
/// sighting of the same species. A merge or consolidation carries a dive's
/// sightings over under new ids, and the old ones' delete would otherwise
/// clear the tag's link (FK SET NULL) with no clock, as moving a photo to
/// another dive relinks its tags (#5122). Call it before the old sightings
/// are deleted. The "created the sighting" mark goes with the old link, as
/// `MediaSpeciesRepository.setTagSighting` drops it.
Future<void> relinkSightingTags(
  AppDatabase db,
  SyncRepository sync, {
  required Iterable<String> fromSightingIds,
  required String toDiveId,
  required int now,
}) async {
  final tags = await readSightingTags(db, fromSightingIds);
  if (tags.isEmpty) return;
  final bySpecies = <String, String>{};
  for (final s
      in await (db.select(db.sightings)
            ..where((t) => t.diveId.equals(toDiveId))
            ..orderBy([(t) => OrderingTerm.asc(t.id)]))
          .get()) {
    bySpecies.putIfAbsent(s.speciesId, () => s.id);
  }
  for (final tag in tags) {
    final target = bySpecies[tag.speciesId];
    if (target == tag.sightingId) continue;
    await (db.update(db.mediaSpecies)..where((t) => t.id.equals(tag.id))).write(
      MediaSpeciesCompanion(
        sightingId: Value(target),
        createdSighting: const Value(null),
      ),
    );
    await sync.markRecordPending(
      entityType: 'mediaSpecies',
      recordId: tag.id,
      localUpdatedAt: now,
    );
  }
}

/// Undoes [relinkSightingTags] once the captured sightings exist again:
/// each tag in [captured] that is on no sighting, or on one of
/// [keptDiveId]'s, points at its own again, with its mark. A tag the diver
/// has linked to another dive's sighting since, or removed, is left alone.
Future<void> restoreSightingTags(
  AppDatabase db,
  SyncRepository sync,
  List<MediaSpecy> captured, {
  required String keptDiveId,
  required int now,
}) async {
  Future<Sighting?> sightingOf(String? id) async => id == null
      ? null
      : await (db.select(
          db.sightings,
        )..where((t) => t.id.equals(id))).getSingleOrNull();
  for (final was in captured) {
    final current = await (db.select(
      db.mediaSpecies,
    )..where((t) => t.id.equals(was.id))).getSingleOrNull();
    if (current == null) continue;
    if (current.sightingId == was.sightingId &&
        current.createdSighting == was.createdSighting) {
      continue;
    }
    // The undo's delete usually clears the link already (FK SET NULL); a
    // link still naming the kept dive's sighting is the fold's own.
    final linked = await sightingOf(current.sightingId);
    if (linked != null && linked.diveId != keptDiveId) continue;
    if (await sightingOf(was.sightingId) == null) continue;
    await (db.update(db.mediaSpecies)..where((t) => t.id.equals(was.id))).write(
      MediaSpeciesCompanion(
        sightingId: Value(was.sightingId),
        createdSighting: Value(was.createdSighting),
      ),
    );
    await sync.markRecordPending(
      entityType: 'mediaSpecies',
      recordId: was.id,
      localUpdatedAt: now,
    );
  }
}

/// Undoes [moveMediaDiveLinks]: each photo goes back on its own dives, and
/// off [movedTo] unless it was on that dive before.
Future<void> restoreMediaDiveLinks(
  AppDatabase db,
  SyncRepository sync,
  Map<String, Set<String>> byMedia,
  String movedTo,
) async {
  final links = MediaOwnerLinkRepository(db: db, syncRepository: sync);
  for (final MapEntry(key: mediaId, value: dives) in byMedia.entries) {
    // Off the merged dive first, as [moveMediaDiveLinks] leaves the
    // sources first, for a signature's one dive.
    if (!dives.contains(movedTo)) {
      await links.unlink(
        mediaId,
        MediaOwnerRef(MediaOwnerKind.dive, movedTo),
        notify: false,
      );
    }
    for (final dive in dives) {
      await links.link(
        mediaId,
        MediaOwnerRef(MediaOwnerKind.dive, dive),
        notify: false,
      );
    }
  }
}
