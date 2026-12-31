import 'package:submersion/core/services/change_log/change_log_scope.dart';
import 'package:submersion/features/change_log/data/repositories/change_log_repository.dart';

/// Whether reverting [operationId] undoes a Repair database (issue #6053), or
/// an undo of one.
///
/// A revert repairs what it puts back, so that a record from an older build
/// does not return in its old shape. Here the old shape is what the diver
/// asked for, and that repair would make the undo do nothing.
Future<bool> revertsDatabaseRepair(
  ChangeLogRepository log,
  String operationId,
) async {
  // Each undo names the entry it undid, so the chain ends at the first.
  final seen = <String>{};
  String? id = operationId;
  while (id != null && seen.add(id)) {
    final operation = await log.getOperation(id);
    if (operation?.label == ChangeLogLabels.databaseRepair) return true;
    id = operation?.revertOfId;
  }
  return false;
}
