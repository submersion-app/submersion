import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/change_log/domain/entities/change_log_revert_plan.dart';
import 'package:submersion/features/dive_log/data/repositories/series_id_chunks.dart';
import 'package:submersion/features/media_store/data/media_deletion_coordinator.dart';
import 'package:submersion/features/species_id/data/repositories/media_identification_repository.dart';

final _log = LoggerService.forClass(MediaIdentificationRepository);

/// The repairs of media a change log revert wrote, run after its commit.
Future<void> repairRevertedMedia(
  AppDatabase db,
  MediaDeletionCoordinator media,
  List<ChangeLogRevertItem> applied,
) async {
  await renameDecisionsOfRevertedTags(db, applied);
  await repairRestoredMedia(db, media, applied);
}

/// What the delete queued may already have taken the media's blobs, so
/// restored rows cannot go on claiming they are uploaded (issue #2718).
Future<void> repairRestoredMedia(
  AppDatabase db,
  MediaDeletionCoordinator media,
  List<ChangeLogRevertItem> applied,
) async {
  final ids = [
    for (final item in applied)
      if (item.restoresRecord && item.event.table == 'media')
        item.event.recordId,
  ];
  if (ids.isEmpty) return;
  final rows = [
    for (final chunk in seriesIdChunks(ids))
      ...await (db.select(
        db.media,
      )..where((media) => media.id.isIn(chunk))).get(),
  ];
  await media.repairRestoredMedia(rows);
}

/// Per photo, the species each photo tag a revert put back had (the
/// species the entry gave it) and has again (the species put back), from
/// the `species_id` edits of `media_species` rows in [applied]. The photo is
/// read from the tag row, which the revert has just written: an event's root
/// is the photo's dive when it has one, not the photo. A tag no longer
/// stored is left out.
Future<Map<String, Map<String, String>>> revertedTagSpecies(
  AppDatabase db,
  List<ChangeLogRevertItem> applied,
) async {
  final renames = <String, Map<String, String>>{};
  for (final item in applied) {
    final event = item.event;
    if (event.table != 'media_species' || item.column != 'species_id') {
      continue;
    }
    final (from, to) = (item.logged, item.target);
    if (from is! String || to is! String || from == to) continue;
    final tag = await (db.select(
      db.mediaSpecies,
    )..where((t) => t.id.equals(event.recordId))).getSingleOrNull();
    if (tag == null) continue;
    renames.putIfAbsent(tag.mediaId, () => {})[from] = to;
  }
  return renames;
}

/// Gives the animals accepted on a photo the species its tags were put back
/// to (issue #5884).
///
/// Changing a tag's species also renames the animals accepted as the old
/// species, so the photo's label names the new one. Those decisions live in
/// `media_identifications`, which the change log does not record, so a
/// revert puts the tag back and leaves them naming a species the photo no
/// longer has; reconcile would then reject them. This renames them back the
/// same way. Runs after the commit; a failure is logged, as the revert has
/// landed.
Future<void> renameDecisionsOfRevertedTags(
  AppDatabase db,
  List<ChangeLogRevertItem> applied, {
  MediaIdentificationRepository? identifications,
}) async {
  final Map<String, Map<String, String>> renames;
  try {
    renames = await revertedTagSpecies(db, applied);
  } catch (e, stackTrace) {
    _log.error(
      'Failed to read the reverted tags',
      error: e,
      stackTrace: stackTrace,
    );
    return;
  }
  if (renames.isEmpty) return;
  final repository = identifications ?? MediaIdentificationRepository();
  for (final MapEntry(key: mediaId, value: map) in renames.entries) {
    try {
      await repository.renameDecided(mediaId, map);
    } catch (e, stackTrace) {
      _log.error(
        'Failed to rename the decisions of reverted tags on $mediaId',
        error: e,
        stackTrace: stackTrace,
      );
    }
  }
}
