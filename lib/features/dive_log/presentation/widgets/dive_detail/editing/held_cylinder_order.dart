import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/cylinder_gas_order.dart';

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
