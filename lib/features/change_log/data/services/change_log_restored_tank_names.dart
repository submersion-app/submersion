import 'package:drift/drift.dart';

import 'package:submersion/core/database/transmitter_label_tank_name_repair.dart';
import 'package:submersion/features/change_log/domain/entities/change_log_revert_plan.dart';

/// Clears a transmitter label filed as a cylinder name on what a change log
/// revert put back (issue #5353).
///
/// A cylinder logged before v430 can carry its transmitter's label as its
/// name, and `tank_name` is not a rewritten column, so a cylinder put back
/// from then, or a name put back from then, gets the clear the rung gave
/// it. A revert of another field (a pressure edit) leaves the name as it
/// stands, the diver's or not, and one logged since keeps its name: no
/// build from v430 on files a label.
Future<void> clearRestoredTankLabels(
  DatabaseConnectionUser db,
  List<ChangeLogRevertItem> applied,
) async {
  final restored = [
    for (final item in applied)
      if ((item.restoresRecord || item.column == 'tank_name') &&
          item.event.table == 'dive_tanks' &&
          item.event.root.table == 'dives' &&
          item.event.schemaVersion < transmitterLabelClearSchemaVersion)
        item.event,
  ];
  if (restored.isEmpty) return;
  await clearTransmitterLabelTankNames(
    db,
    diveIds: {for (final event in restored) event.root.id},
    tankIds: {for (final event in restored) event.recordId},
  );
}
