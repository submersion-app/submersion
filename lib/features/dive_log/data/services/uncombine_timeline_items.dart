import 'dart:math' as math;

import 'package:drift/drift.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/features/dive_log/data/services/consolidation_sighting_times.dart';

/// Moves what the diver placed on a departing segment's stretch of a
/// combined dive's timeline, its Dive Lab scenarios and its timed
/// sightings, onto the dive Separate restores it to: the inverse of
/// Combine's move, which shifted them onto the combined timeline by the
/// segment's offset (DiveScenarioFold.move, DiveMergeBuilder's sightings).
///
/// The stretch runs from [fromSeconds] up to, not including, [untilSeconds]
/// (the next segment's start; null for the last segment), so a moment in the
/// gap after a segment stays with it, as it came from that dive. Each moved
/// row goes back [fromSeconds] earlier, never before the restored dive's
/// start, and is marked for sync. An untimed sighting has no moment to say
/// which segment it came from, so it stays on [fromDiveId] with the rest of
/// the logbook entry. Runs inside Separate's transaction.
Future<void> moveSegmentTimelineItems({
  required AppDatabase db,
  required SyncRepository sync,
  required String fromDiveId,
  required String toDiveId,
  required int fromSeconds,
  required int? untilSeconds,
  required int now,
}) async {
  bool inStretch(int seconds) =>
      seconds >= fromSeconds &&
      (untilSeconds == null || seconds < untilSeconds);

  final scenarios = await (db.select(
    db.diveScenarios,
  )..where((t) => t.diveId.equals(fromDiveId))).get();
  for (final row in scenarios) {
    if (!inStretch(row.branchSeconds)) continue;
    await (db.update(
      db.diveScenarios,
    )..where((t) => t.id.equals(row.id))).write(
      DiveScenariosCompanion(
        diveId: Value(toDiveId),
        branchSeconds: Value(math.max(0, row.branchSeconds - fromSeconds)),
        updatedAt: Value(now),
      ),
    );
    await sync.markRecordPending(
      entityType: 'diveScenarios',
      recordId: row.id,
      localUpdatedAt: now,
    );
  }

  final timed =
      await (db.select(db.sightings)..where(
            (t) => t.diveId.equals(fromDiveId) & t.seenAtSeconds.isNotNull(),
          ))
          .get();
  for (final row in timed) {
    if (!inStretch(row.seenAtSeconds!)) continue;
    await (db.update(db.sightings)..where((t) => t.id.equals(row.id))).write(
      SightingsCompanion(
        diveId: Value(toDiveId),
        seenAtSeconds: Value(
          shiftedSightingTime(row.seenAtSeconds, -fromSeconds),
        ),
      ),
    );
    await sync.markRecordPending(
      entityType: 'sightings',
      recordId: row.id,
      localUpdatedAt: now,
    );
  }
}
