import 'package:drift/drift.dart';

import 'package:submersion/core/database/dive_start_time_repair.dart';
import 'package:submersion/features/change_log/domain/entities/change_log_revert_plan.dart';

/// Starts each dive a change log revert put back or edited at its entry
/// time where the v443 repair would (issue #5702), and returns how many it
/// rewrote.
///
/// A dive logged before v443 can hold a filled plan's planned start beside
/// the computer's entry time, which the rung rewrote on every live dive and
/// every peer's sync apply rewrites too. Putting one back, with a dive
/// deleted before then say, gets the same repair, so the devices agree on
/// the start. Written inside the revert's scope, so undoing the revert takes
/// it back with the rest.
Future<int> repairRestoredDiveStarts(
  DatabaseConnectionUser db,
  List<ChangeLogRevertItem> applied,
) async {
  final diveIds = {
    for (final item in applied)
      if (!item.removesRecord && item.event.table == 'dives')
        item.event.recordId,
  };
  if (diveIds.isEmpty) return 0;
  return repairDiveStartTimes(db, diveIds: diveIds);
}
