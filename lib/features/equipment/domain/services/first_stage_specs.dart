import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_catalog.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_component.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';

/// The attributes a regulator and a first stage both have that describe the
/// first stage, in the order both show them. A regulator with a first stage
/// part (a set) reads them from that part and keeps none of its own (issue
/// #5807).
const List<String> kFirstStageSpecKeys = [
  EquipmentAttrKeys.connection,
  EquipmentAttrKeys.dinThread,
  'cold_water_rated',
  'environmentally_sealed',
  'lp_ports',
  'hp_ports',
];

/// Whether [attribute] is one of [kFirstStageSpecKeys]; a custom field of
/// the same name is the diver's own.
bool _isFirstStageSpec(EquipmentAttribute attribute) =>
    !attribute.isCustom && kFirstStageSpecKeys.contains(attribute.key);

/// The first stages [item] is assembled from, in part order: its direct
/// parts of that type, whatever their status. Empty for anything but a
/// regulator, and for a regulator with no first stage part, which keeps its
/// own values. A part whose item is not known is left out.
List<EquipmentItem> firstStagesOf(
  EquipmentItem item,
  Iterable<EquipmentComponent> parts,
) => [
  if (item.type == EquipmentType.regulator)
    for (final part in parts)
      if (part.component case final component?)
        if (component.type == EquipmentType.firstStage) component,
];

/// The first-stage values [item] itself stores, in field order.
List<EquipmentAttribute> firstStageSpecsOf(EquipmentItem item) => [
  for (final key in kFirstStageSpecKeys)
    if (item.attr(key) case final attribute?)
      if (attribute.hasValue) attribute,
];

/// [item] storing none of the first-stage values.
EquipmentItem withoutFirstStageSpecs(EquipmentItem item) => item.copyWith(
  attributes: [
    for (final a in item.attributes)
      if (!_isFirstStageSpec(a)) a,
  ],
);

/// [set] holding [stage]'s first-stage values in place of its own, so code
/// that reasons about one item (a catalogue offer) sees what the set shows.
/// [splitFirstStageSpecs] takes it apart again.
EquipmentItem withFirstStageSpecsOf(EquipmentItem set, EquipmentItem stage) =>
    _withSpecs(set, stage.attributes);

/// Takes [projected], a [withFirstStageSpecsOf] that may have been changed
/// since, apart: its first-stage values go to [stage], and everything else
/// to [set], which keeps the first-stage values it stores itself.
({EquipmentItem set, EquipmentItem stage}) splitFirstStageSpecs(
  EquipmentItem projected, {
  required EquipmentItem set,
  required EquipmentItem stage,
}) => (
  set: _withSpecs(projected, set.attributes),
  stage: _withSpecs(stage, projected.attributes),
);

/// [item] with exactly the first-stage values among [source], as its own
/// rows. A value it already has a row for stays in that row's place.
EquipmentItem _withSpecs(EquipmentItem item, List<EquipmentAttribute> source) {
  final specs = {
    for (final a in source)
      if (_isFirstStageSpec(a))
        a.key: a.copyWith(
          id: EquipmentAttribute.curatedId(item.id, a.key),
          equipmentId: item.id,
        ),
  };
  return item.copyWith(
    attributes: [
      for (final a in item.attributes)
        if (_isFirstStageSpec(a)) ?specs.remove(a.key) else a,
      ...specs.values,
    ],
  );
}
