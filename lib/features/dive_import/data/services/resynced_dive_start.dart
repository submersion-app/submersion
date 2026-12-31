import 'package:drift/drift.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/dive_start_time_repair.dart';

/// Whether the v443 repair may start [dive] at its entry time (issue
/// #5702): a logged dive none of whose [sources] sits at an offset from its
/// zero, the rules [repairDiveStartTimes] reads beside the two times.
bool startFollowsEntry(Dive dive, Iterable<DiveDataSourcesData> sources) =>
    !dive.isPlanned &&
    !dive.isDraft &&
    sources.every((s) => (s.timeOffsetSeconds ?? 0) == 0);

/// The start a resync writes for a file that starts at [fileStart] and
/// enters at [fileEntry]: where [followsEntry], the one the repair would
/// leave (see [repairedDiveStart]).
///
/// A backup taken before v443 holds a filled dive's planned start beside
/// the computer's entry. Written as it stands, it would read as a change of
/// a dive the rung or the import already repaired, and stamp it for a value
/// the repair puts straight back (issue #5529).
int resyncedDiveStart(
  DateTime fileStart,
  DateTime? fileEntry, {
  required bool followsEntry,
}) {
  final start = fileStart.millisecondsSinceEpoch;
  return followsEntry
      ? repairedDiveStart(start, fileEntry?.millisecondsSinceEpoch)
      : start;
}

/// Starts [diveId] at its entry time where the v443 repair would, after a
/// resync wrote its row, and queues it for sync when that moved it.
///
/// A dive still in the old shape, from before the rung or a peer below it,
/// is repaired as the import and every sync apply repair it. Called inside
/// the resync's entry, so reverting the resync takes the start back with
/// the rest. A repair is a change of the row: a file holding the row's own
/// values writes nothing before it, and unqueued the start would stay on
/// this device. Raw SQL, which Drift's streams do not see.
Future<void> repairResyncedDiveStart(
  AppDatabase db,
  SyncRepository sync, {
  required String diveId,
  required DateTime now,
}) async {
  if (await repairDiveStartTimes(db, diveIds: [diveId]) == 0) return;
  await sync.markRecordPending(
    entityType: 'dives',
    recordId: diveId,
    localUpdatedAt: now.millisecondsSinceEpoch,
  );
  db.notifyUpdates({TableUpdate.onTable(db.dives)});
}
