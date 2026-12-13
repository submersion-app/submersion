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

/// The species tags of [captured] and the kept dive's sightings, as they
/// stood before an undo touched the dive a fold kept: what
/// [restoreSightingTags] compares with what the fold left there.
typedef SightingTagsBeforeUndo = ({
  Map<String, MediaSpecy> tags,
  Map<String, String> keptSightingBySpecies,
});

/// Reads [SightingTagsBeforeUndo] for [captured], a fold's captured tags,
/// and [keptDiveId], the dive it kept. Call it before the undo writes.
Future<SightingTagsBeforeUndo> readSightingTagsBeforeUndo(
  AppDatabase db,
  List<MediaSpecy> captured, {
  required String keptDiveId,
}) async {
  final tags = <String, MediaSpecy>{};
  for (final chunk in seriesIdChunks([for (final t in captured) t.id])) {
    for (final row in await (db.select(
      db.mediaSpecies,
    )..where((t) => t.id.isIn(chunk))).get()) {
      tags[row.id] = row;
    }
  }
  final bySpecies = <String, String>{};
  for (final s
      in await (db.select(db.sightings)
            ..where((t) => t.diveId.equals(keptDiveId))
            ..orderBy([(t) => OrderingTerm.asc(t.id)]))
          .get()) {
    bySpecies.putIfAbsent(s.speciesId, () => s.id);
  }
  return (tags: tags, keptSightingBySpecies: bySpecies);
}

/// Undoes [relinkSightingTags] once the captured sightings exist again.
///
/// A tag still as the fold left it ([before], read before the undo wrote)
/// points at its own sighting again, with its mark: one the fold relinked
/// to the kept dive's sighting of its species, or one already on the kept
/// dive that the fold left alone. A tag the diver has changed since, linked
/// to another sighting (of any dive) or unlinked, keeps that choice while
/// the sighting it names survives the undo; one naming a sighting the undo
/// removed (the combined dive's) goes back to its own. A tag removed since
/// stays removed.
Future<void> restoreSightingTags(
  AppDatabase db,
  SyncRepository sync,
  List<MediaSpecy> captured, {
  required String keptDiveId,
  required SightingTagsBeforeUndo before,
  required int now,
}) async {
  Future<Sighting?> sightingOf(String? id) async => id == null
      ? null
      : await (db.select(
          db.sightings,
        )..where((t) => t.id.equals(id))).getSingleOrNull();
  for (final was in captured) {
    final then = before.tags[was.id];
    if (then == null) continue;
    final wasOnKept = (await sightingOf(was.sightingId))?.diveId == keptDiveId;
    final foldLeft = wasOnKept
        ? then.sightingId == was.sightingId &&
              then.createdSighting == was.createdSighting
        : then.createdSighting == null &&
              then.sightingId == before.keptSightingBySpecies[was.speciesId];
    var sightingId = was.sightingId;
    var createdSighting = was.createdSighting;
    if (!foldLeft &&
        (then.sightingId == null ||
            await sightingOf(then.sightingId) != null)) {
      sightingId = then.sightingId;
      createdSighting = then.createdSighting;
    }
    if (sightingId != null && await sightingOf(sightingId) == null) continue;
    final current = await (db.select(
      db.mediaSpecies,
    )..where((t) => t.id.equals(was.id))).getSingleOrNull();
    if (current == null ||
        (current.sightingId == sightingId &&
            current.createdSighting == createdSighting)) {
      continue;
    }
    await (db.update(db.mediaSpecies)..where((t) => t.id.equals(was.id))).write(
      MediaSpeciesCompanion(
        sightingId: Value(sightingId),
        createdSighting: Value(createdSighting),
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
