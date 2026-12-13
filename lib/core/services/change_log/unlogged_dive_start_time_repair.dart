import 'package:submersion/core/database/database.dart';
import 'package:submersion/core/database/dive_start_time_repair.dart';
import 'package:submersion/core/services/change_log/change_log_scope.dart';

/// [repairDiveStartTimes] with the change log silenced, for a caller that
/// runs it outside the ladder: after an inbound sync apply, inside the sync's
/// own scope, and after a UDDF import (issue #5702).
///
/// The diver changed nothing, so the repair is no edit of theirs to list or
/// undo, and every device makes it alike. It runs in one transaction, so no
/// other write can land while the triggers are off and an edit the diver
/// makes meanwhile is still logged.
Future<int> repairDiveStartTimesUnlogged(
  AppDatabase db, {
  Iterable<String>? diveIds,
}) => db.transaction(
  () => ChangeLogScope.suppressed(
    db,
    label: 'dive_start_time_repair',
    source: ChangeLogSource.system,
    recordSummary: false,
    body: () => repairDiveStartTimes(db, diveIds: diveIds),
  ),
);
