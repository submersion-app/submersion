import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/entities/gear_link.dart';
import 'package:submersion/features/equipment/domain/models/equipment_arrangement.dart';
import 'package:submersion/features/equipment/domain/services/equipment_arranger.dart';
import 'package:submersion/features/equipment/domain/services/gear_tree.dart';
import 'package:submersion/features/equipment/figure/domain/figure_inputs.dart';
import 'package:submersion/features/equipment/figure/domain/figure_model.dart';

/// A dive's top-level gear rows as the gear tree shows them: parts sit
/// inside their assembly's row, and the rows follow the diver's
/// arrangement. The tree and the dive figure both read this, so the
/// figure's numbers run down the tree's rows.
List<EquipmentGroup> arrangedDiveGear(
  List<GearLink> links,
  EquipmentArrangement arrangement, {
  required String Function(EquipmentType) typeLabel,
}) => arrangeEquipment(
  [for (final node in GearTree.build(links)) node.link.item],
  arrangement,
  typeLabel: typeLabel,
);

/// The dive-tank role of each gear item a dive tank is linked to
/// (`dive_tanks.equipment_id`). On a dive logged from several computers two
/// tanks can name the same item; the first by `order` wins.
Map<String, TankRole> tankRolesByItem(List<DiveTank> tanks) {
  final sorted = [...tanks]..sort((a, b) => a.order.compareTo(b.order));
  final roles = <String, TankRole>{};
  for (final tank in sorted) {
    final id = tank.equipmentId;
    if (id != null) roles.putIfAbsent(id, () => tank.role);
  }
  return roles;
}

/// Whether any of a dive's tanks is carried at the diver's side, linked to
/// a cylinder or not. A diver who sets Sidemount left and right on the
/// dive's tanks without linking them still dived a sidemount rig, so the
/// figure draws the dive's cylinders at the sides (issue #4493).
bool sidemountRigFromTanks(List<DiveTank> tanks) => tanks.any(
  (tank) =>
      tank.role == TankRole.sidemountLeft ||
      tank.role == TankRole.sidemountRight,
);

/// Composer inputs for a dive's [topLevel] rows, in that order. Every row is
/// numbered, even one the tree promoted from an orphaned part, so each row's
/// badge has a label; a tank carries its dive role from [tankRoles].
///
/// A top-level assembly with no place on the body (a camera tray) is drawn
/// through its parts in [tree], the dive's `GearTree` (issue #5922): those
/// `figureDrawnParts` picks follow the rows, each wearing its assembly's
/// number. Without [tree] only the rows are drawn.
List<FigureItemInput> figureInputsForDive(
  List<EquipmentItem> topLevel,
  Map<String, TankRole> tankRoles, {
  List<GearNode> tree = const [],
}) {
  final nodes = {for (final node in tree) node.link.item.id: node};
  FigureItemInput input(EquipmentItem item, {String? partOf}) =>
      FigureItemInput(
        id: item.id,
        type: item.type,
        name: item.name,
        attributes: figureAttributesOf(item),
        tankRole: tankRoles[item.id],
        partOf: partOf,
      );
  return [
    for (final item in topLevel) input(item),
    for (final item in topLevel)
      if (nodes[item.id] case final node?)
        for (final part in figureDrawnParts<GearNode>(
          node,
          itemOf: (n) => n.link.item,
          partsOf: (n) => n.children,
        ))
          input(part.link.item, partOf: item.id),
  ];
}
