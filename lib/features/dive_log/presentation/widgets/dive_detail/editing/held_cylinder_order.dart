import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/cylinder_gas_order.dart';
import 'package:submersion/features/dive_log/presentation/widgets/dive_detail/editing/dive_tanks_fields.dart';
import 'package:submersion/shared/widgets/record_editing/edit_session.dart';

/// The order the cylinder editor lists its rows in (issue #5806): by gas as
/// they were when it opened, then held, so a row does not move away while
/// its mix is typed.
///
/// Only the rows: the sitting keeps the stored order, which a save numbers
/// the cylinders from.
class HeldCylinderOrder {
  HeldCylinderOrder(List<DiveTank> atOpen)
    : _ids = [for (final tank in atOpen.inGasOrder) tank.id];

  final List<String> _ids;

  /// [tanks] with the cylinders of the opening first, in their held order,
  /// and those that came since after them, in list order.
  List<DiveTank> arrange(List<DiveTank> tanks) {
    final byId = {for (final tank in tanks) tank.id: tank};
    return [
      for (final id in _ids) ?byId[id],
      for (final tank in tanks)
        if (!_ids.contains(tank.id)) tank,
    ];
  }
}

const _openEditorOrderKey = 'openCylinderEditorOrder';

/// Lets the rest of [session]'s sitting number the cylinders as the editor
/// that holds [order] lists its rows, until [withdrawCylinderOrder].
void shareCylinderOrder(EditSession<Dive> session, HeldCylinderOrder order) =>
    session.remember(_openEditorOrderKey, order);

/// Ends [shareCylinderOrder], unless a newer editor has shared its own order
/// since: a rebuilt one starts before the one it replaces is disposed.
void withdrawCylinderOrder(EditSession<Dive> session, HeldCylinderOrder order) {
  final shared = session.recall<HeldCylinderOrder>(_openEditorOrderKey);
  if (identical(shared, order)) session.remember(_openEditorOrderKey, null);
}

/// The sitting's cylinders as its Cylinders card lists them now: in the open
/// editor's row order, else by gas (issue #5806).
List<DiveTank> cylindersAsListed(EditSession<Dive> session) {
  final tanks = session.valueOf(diveTanksField);
  final open = session.recall<HeldCylinderOrder>(_openEditorOrderKey);
  return open?.arrange(tanks) ?? tanks.inGasOrder;
}
