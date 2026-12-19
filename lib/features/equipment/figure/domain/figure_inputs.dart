import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/services/components_index.dart';
import 'package:submersion/features/equipment/figure/domain/figure_model.dart';
import 'package:submersion/features/equipment/figure/domain/figure_placement.dart';

/// Turns equipment entities into composer inputs, in the same order.
///
/// A child is an item with a parent link or one that is a part of an
/// assembly in [components]. Custom attributes are dropped: the figure reads
/// only catalog keys.
///
/// An assembly in [items] whose root has no place on the body (a camera
/// tray) is drawn through its parts, as a dive draws it (issue #5922): its
/// in-service parts are read from [components] and looked up in
/// [itemsById] (falling back to [items]), and those [figureDrawnParts]
/// picks follow the list, each marked [FigureItemInput.partOf] the
/// assembly. A part the set also lists is drawn once, as that.
List<FigureItemInput> figureInputsFromItems(
  List<EquipmentItem> items, {
  ComponentsIndex components = ComponentsIndex.empty,
  Map<String, EquipmentItem> itemsById = const {},
}) {
  bool isChild(EquipmentItem item) =>
      item.parentEquipmentId != null ||
      components.parentIdsOf(item.id).isNotEmpty;
  final members = {for (final item in items) item.id: item};
  List<EquipmentItem> partsOf(EquipmentItem assembly) => [
    for (final edge in components.byParent[assembly.id] ?? const [])
      if (itemsById[edge.componentEquipmentId] ??
              members[edge.componentEquipmentId]
          case final part? when _inService(part))
        part,
  ];
  final drawn = <String, ({EquipmentItem part, String assemblyId})>{};
  for (final item in items) {
    if (isChild(item)) continue;
    for (final part in figureDrawnParts<EquipmentItem>(
      item,
      itemOf: (i) => i,
      partsOf: partsOf,
    )) {
      drawn.putIfAbsent(part.id, () => (part: part, assemblyId: item.id));
    }
  }
  FigureItemInput input(EquipmentItem item, {bool child = false, String? of}) =>
      FigureItemInput(
        id: item.id,
        type: item.type,
        name: item.name,
        attributes: figureAttributesOf(item),
        isChild: child,
        partOf: of,
      );
  return [
    for (final item in items)
      if (!drawn.containsKey(item.id)) input(item, child: isChild(item)),
    for (final entry in drawn.values) input(entry.part, of: entry.assemblyId),
  ];
}

/// The parts the figure draws for an assembly [root] whose type has no
/// place on the body (issue #5922); empty when the root is drawn itself,
/// since its parts are then drawn as it (a regulator as its regulator).
///
/// Walks the parts in order: a part with a place on the body is drawn, and
/// its own parts fold into it (a camera inside its housing); a part with
/// none (an arm, a clamp) is walked through to the parts it holds. Each
/// item is visited once, so a corrupt loop ends. [partsOf] gives a node's
/// parts in order, already limited to those the walk may follow.
List<T> figureDrawnParts<T>(
  T root, {
  required EquipmentItem Function(T node) itemOf,
  required Iterable<T> Function(T node) partsOf,
}) {
  final rootItem = itemOf(root);
  if (_drawnOnBody(rootItem)) return const [];
  final out = <T>[];
  final seen = {rootItem.id};
  void walk(T node) {
    for (final part in partsOf(node)) {
      final item = itemOf(part);
      if (!seen.add(item.id)) continue;
      if (_drawnOnBody(item)) {
        out.add(part);
      } else {
        walk(part);
      }
    }
  }

  walk(root);
  return out;
}

bool _drawnOnBody(EquipmentItem item) => FigurePlacement.hasBodyPlacement(
  item.type,
  attributes: figureAttributesOf(item),
);

/// A part a dive would carry: in service and not lost, as `GearExpander`'s
/// callers read it when they expand an assembly onto a dive.
bool _inService(EquipmentItem item) =>
    item.isFitted && item.status != EquipmentStatus.lost;

/// An item's catalog attribute values by key: choice keys, its colour, and
/// flags as `'true'` or `'false'` (a flag stores 1 or 0 in `valueNum`, so a
/// vest's hood switch would otherwise reach the figure as null).
/// Custom attributes are dropped; the figure reads only catalog keys.
Map<String, String?> figureAttributesOf(EquipmentItem item) =>
    figureAttributesFrom(item.attributes);

/// [figureAttributesOf] for attribute rows not yet saved to an item, such
/// as a sitting's held values.
Map<String, String?> figureAttributesFrom(
  Iterable<EquipmentAttribute> attributes,
) => {
  for (final a in attributes)
    if (!a.isCustom)
      a.key: EquipmentAttributeCatalog.defFor(a.key)?.kind == AttributeKind.flag
          ? (a.valueNum == 1).toString()
          : a.valueText,
};
