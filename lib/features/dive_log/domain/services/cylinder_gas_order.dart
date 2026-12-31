import 'package:submersion/core/constants/app_enums.dart';
import 'package:submersion/features/dive_log/domain/entities/dive_tank.dart';

/// What [sortedByGas] reads of a cylinder: its role, its mix in percent and
/// its stored `tank_order`.
typedef CylinderGasKey = ({TankRole role, double o2, double he, int order});

/// [items] in the order divers think of a dive's cylinders (issue #5806):
/// the diluent, the O2 supply, then every other breathed cylinder, and a
/// suit inflation bottle last, since argon would otherwise lead with its 0%
/// O2. Within each of those the lowest O2 comes first, then the highest
/// helium, then the stored order.
///
/// The shares are compared in whole percent, as gas names show them, so a
/// sidemount pair analysed at 32.1% and 31.8% keeps left and right in place.
///
/// For showing cylinders only. Nothing is stored in this order, and
/// calculations and matching read the stored one. The result is a new list.
List<T> sortedByGas<T>(
  Iterable<T> items,
  CylinderGasKey Function(T item) keyOf,
) {
  final keyed = [
    for (final (index, item) in items.indexed)
      (item: item, key: keyOf(item), index: index),
  ];
  keyed.sort((a, b) {
    final byGroup = _group(a.key.role).compareTo(_group(b.key.role));
    if (byGroup != 0) return byGroup;
    // roundToDouble, as round() throws on a share that is no number;
    // compareTo then puts that share last.
    final byO2 = a.key.o2.roundToDouble().compareTo(b.key.o2.roundToDouble());
    if (byO2 != 0) return byO2;
    final byHe = b.key.he.roundToDouble().compareTo(a.key.he.roundToDouble());
    if (byHe != 0) return byHe;
    final byOrder = a.key.order.compareTo(b.key.order);
    // Two cylinders can share a stored order (#5500), and List.sort is not
    // stable, so the place in the list settles it.
    return byOrder != 0 ? byOrder : a.index.compareTo(b.index);
  });
  return [for (final entry in keyed) entry.item];
}

int _group(TankRole role) => switch (role) {
  TankRole.diluent => 0,
  TankRole.oxygenSupply => 1,
  TankRole.suitInflation => 3,
  _ => 2,
};

/// A dive's or a plan's cylinders as the screens list them.
extension CylinderGasOrder on Iterable<DiveTank> {
  /// These cylinders in the order of [sortedByGas], as a new list.
  List<DiveTank> get inGasOrder => sortedByGas(
    this,
    (tank) => (
      role: tank.role,
      o2: tank.gasMix.o2,
      he: tank.gasMix.he,
      order: tank.order,
    ),
  );

  /// Each cylinder's number as the dive page shows it, from 1, by tank id:
  /// its place in [inGasOrder]. These are all of the dive's cylinders.
  Map<String, int> get numbersInGasOrder => {
    for (final (index, tank) in inGasOrder.indexed) tank.id: index + 1,
  };
}
