import 'package:submersion/features/dive_log/data/repositories/dive_computer_repository_impl.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_computer.dart';
import 'package:submersion/features/dive_log/domain/services/sidemount_stand_in.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// A dive computer's sidemount stand-in setting as its card shows it (issue
/// #5484): on or off, and the two picks, which are kept while it is off.
typedef StandInChoice = ({bool on, int realSlot, int leftSlot});

/// The fix the gear item page offers once its Save has turned the setting
/// on: the computer's past dives, with the setting saved.
typedef StandInSweepOffer = ({String computerId, StandInSetting setting});

const String _key = 'equipment.diveComputer.standIn';
const String _choiceNote = 'equipment.diveComputer.standIn.choice';
const String _offerNote = 'equipment.diveComputer.standIn.offer';

/// The choice [computer] has as stored.
StandInChoice storedStandInChoice(DiveComputer computer) => (
  on: computer.sidemountStandIn,
  realSlot: computer.standInRealSlot,
  leftSlot: computer.standInLeftSlot,
);

/// The choice the gear item's sitting holds, or null while it holds none.
StandInChoice? heldStandInChoice(EditSession<EquipmentItem> session) =>
    session.isDisposed ? null : session.recall<StandInChoice>(_choiceNote);

/// The sweep to offer after the sitting's Save: set when the held choice
/// turns the setting on, null otherwise. Read before the Save, which ends
/// the sitting.
StandInSweepOffer? standInSweepOffer(EditSession<EquipmentItem> session) =>
    session.isDisposed ? null : session.recall<StandInSweepOffer>(_offerNote);

/// Holds [next] as [computer]'s stand-in choice in the gear item's sitting,
/// written with its Save on the computer's card (issue #4527), beside the
/// computer's other settings. Back to the stored choice releases it.
void holdStandInChoice(
  EditSession<EquipmentItem> session, {
  required DiveComputer computer,
  required StandInChoice next,
}) {
  if (session.isDisposed || session.isFrozen) return;
  final stored = storedStandInChoice(computer);
  if (next == stored) {
    session
      ..remember(_choiceNote, null)
      ..remember(_offerNote, null)
      ..releaseWrite(_key);
    return;
  }
  session
    ..remember(_choiceNote, next)
    ..remember(
      _offerNote,
      next.on && !stored.on
          ? (
              computerId: computer.id,
              setting: (realSlot: next.realSlot, leftSlot: next.leftSlot),
            )
          : null,
    )
    ..holdChange(
      _key,
      cardId: 'diveComputer',
      write: () => DiveComputerRepository().setSidemountStandIn(
        computer.id,
        enabled: next.on,
        realSlot: next.realSlot,
        leftSlot: next.leftSlot,
      ),
    );
}
