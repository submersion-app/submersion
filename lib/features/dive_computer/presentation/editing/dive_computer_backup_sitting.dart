import 'package:submersion/features/dive_log/data/repositories/dive_computer_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

const String _key = 'equipment.diveComputer.backup';
const String _note = 'equipment.diveComputer.backup.choice';

/// The backup mark the gear item's sitting holds (issue #6410), or null
/// while it holds none.
bool? heldBackupMark(EditSession<EquipmentItem> session) =>
    session.isDisposed ? null : session.recall<bool>(_note);

/// Holds [next] as [computer]'s backup mark in the gear item's sitting,
/// written with its Save beside the computer's other settings. Back to the
/// stored mark releases it.
void holdBackupMark(
  EditSession<EquipmentItem> session, {
  required DiveComputer computer,
  required bool next,
}) {
  if (session.isDisposed || session.isFrozen) return;
  if (next == computer.isBackup) {
    session
      ..remember(_note, null)
      ..releaseWrite(_key);
    return;
  }
  session
    ..remember(_note, next)
    ..holdChange(
      _key,
      cardId: 'diveComputer',
      write: () => DiveComputerRepository().setBackup(computer.id, next),
    );
}
