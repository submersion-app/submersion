import 'package:drift/drift.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/services/sync/sync_event_bus.dart';

/// Writes to a photo's home on a trip itself (issue #1746). Kept out of
/// `media_repository.dart`, which is past the file size limit.

/// Moves each photo in [diveByMediaId] from its trip to its dive: the dive
/// set, the trip cleared, stamped and marked pending. Only a row still on a
/// trip and on no dive moves, so one changed meanwhile (unlinked, or moved
/// by a peer) keeps its new state.
Future<void> moveTripMediaToDive(
  AppDatabase db,
  SyncRepository sync,
  Map<String, String> diveByMediaId,
) async {
  if (diveByMediaId.isEmpty) return;
  final now = DateTime.now().millisecondsSinceEpoch;
  await db.transaction(() async {
    for (final MapEntry(key: id, value: diveId) in diveByMediaId.entries) {
      final written = await db.customUpdate(
        'UPDATE media SET dive_id = ?, trip_id = NULL, updated_at = ? '
        'WHERE id = ? AND trip_id IS NOT NULL AND dive_id IS NULL',
        variables: [
          Variable.withString(diveId),
          Variable.withInt(now),
          Variable.withString(id),
        ],
        updates: {db.media},
        updateKind: UpdateKind.update,
      );
      if (written == 0) continue;
      await sync.markRecordPending(
        entityType: 'media',
        recordId: id,
        localUpdatedAt: now,
      );
    }
  });
  SyncEventBus.notifyLocalChange();
}

/// Splits [mediaIds] for an unlink from their trip: rows a dive, site, gear
/// item or dive center still links, and rows the diver kept in the library,
/// are kept with the trip cleared; the rest leave the library (as the dive
/// and site unlinks do).
Future<({List<String> deletable, List<String> keptIds})> partitionForTripUnlink(
  AppDatabase db,
  List<String> mediaIds,
) async {
  if (mediaIds.isEmpty) return (deletable: <String>[], keptIds: <String>[]);
  final rows = await (db.select(
    db.media,
  )..where((t) => t.id.isIn(mediaIds))).get();
  final deletable = <String>[];
  final keptIds = <String>[];
  for (final row in rows) {
    if (row.retainInLibrary ||
        row.diveId != null ||
        row.siteId != null ||
        row.equipmentId != null ||
        row.diveCenterId != null) {
      keptIds.add(row.id);
    } else {
      deletable.add(row.id);
    }
  }
  return (deletable: deletable, keptIds: keptIds);
}

/// Clears the trip link of [mediaIds], stamped and marked pending.
Future<void> unlinkMediaFromTrip(
  AppDatabase db,
  SyncRepository sync,
  List<String> mediaIds,
) async {
  if (mediaIds.isEmpty) return;
  final now = DateTime.now().millisecondsSinceEpoch;
  await db.transaction(() async {
    await (db.update(db.media)..where((t) => t.id.isIn(mediaIds))).write(
      MediaCompanion(tripId: const Value(null), updatedAt: Value(now)),
    );
    for (final id in mediaIds) {
      await sync.markRecordPending(
        entityType: 'media',
        recordId: id,
        localUpdatedAt: now,
      );
    }
  });
  SyncEventBus.notifyLocalChange();
}
