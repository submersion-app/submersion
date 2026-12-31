import 'package:drift/drift.dart';

import 'package:submersion/core/data/repositories/sync_repository.dart';
import 'package:submersion/core/database/starting_gas_switch_repair.dart';
import 'package:submersion/features/change_log/domain/entities/change_log_revert_plan.dart';

/// Removes a switch that only declares the gas a dive starts on from what a
/// change log revert put back (issue #5582).
///
/// A switch logged before v436 can be a file's starting gas stored at the
/// first sample, which the rung removed from every live dive. Putting one
/// back, with a dive deleted before then say, gets the removal the rung
/// gave it. A switch logged since then is the diver's or a computer's own
/// and comes back as it was. The revert marked the row for sync, so the
/// removal is tombstoned.
Future<void> removeRestoredStartingSwitches(
  DatabaseConnectionUser db,
  SyncRepository sync,
  List<ChangeLogRevertItem> applied,
) async {
  final restored = [
    for (final item in applied)
      if (item.restoresRecord &&
          item.event.table == 'gas_switches' &&
          item.event.root.table == 'dives' &&
          item.event.schemaVersion < startingSwitchRemovalSchemaVersion)
        item.event,
  ];
  if (restored.isEmpty) return;
  final restoredIds = {for (final event in restored) event.recordId};
  final declarations = await redundantStartingGasSwitchIds(
    db,
    diveIds: {for (final event in restored) event.root.id},
  );
  for (final id in declarations.intersection(restoredIds)) {
    await db.customUpdate(
      'DELETE FROM gas_switches WHERE id = ?',
      variables: [Variable<String>(id)],
    );
    await sync.logDeletion(entityType: 'gasSwitches', recordId: id);
  }
}
