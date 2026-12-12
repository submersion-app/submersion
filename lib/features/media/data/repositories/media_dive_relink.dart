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
