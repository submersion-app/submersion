import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/dive_start_time_repair.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';

/// [repairDiveStartTimes] with the change log silenced (issue #5702), for
/// the callers that repair what the diver did not change: an inbound sync
/// apply, inside the sync's own scope, and an import. Repair database, which
/// the diver starts and can undo, logs it. The other places it runs are listed
/// on [repairDiveStartTimes].
///
/// The diver changed nothing, so the repair is no edit of theirs to list or
/// undo, and every device makes it alike. It runs in one transaction, so no
/// other write can land while the triggers are off and an edit the diver
/// makes meanwhile is still logged. Naming no dive, as most sync payloads
/// do, it opens neither.
Future<int> repairDiveStartTimesUnlogged(
  AppDatabase db, {
  Iterable<String>? diveIds,
}) async {
  if (diveIds != null && diveIds.isEmpty) return 0;
  return db.transaction(
    () => ChangeLogScope.suppressed(
      db,
      label: 'dive_start_time_repair',
      source: ChangeLogSource.system,
      recordSummary: false,
      body: () => repairDiveStartTimes(db, diveIds: diveIds),
    ),
  );
}
