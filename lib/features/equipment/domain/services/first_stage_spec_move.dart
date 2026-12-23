import 'package:submersion/features/equipment/domain/catalogue/equipment_catalogue_offer.dart';
import 'package:submersion/features/equipment/domain/constants/equipment_attribute_dependency.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_attribute.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_item.dart';
import 'package:submersion/features/equipment/domain/services/first_stage_specs.dart';

/// The first-stage fields [set] and [stage] both hold with different
/// values, in field order: what a move from the one to the other has to ask
/// about.
List<String> firstStageSpecConflicts(EquipmentItem set, EquipmentItem stage) =>
    [
      for (final own in firstStageSpecsOf(set))
        if (stage.attr(own.key) case final theirs?)
          if (theirs.hasValue &&
              catalogueComparableValue(own) != catalogueComparableValue(theirs))
            own.key,
    ];

/// [stage] once [set]'s own first-stage values have moved to it: its blank
/// fields filled, and its value replaced for each key in [takeFromSet]. A
/// value the result has no use for, such as a DIN thread beside the yoke
/// connection the stage kept, is left out.
EquipmentItem stageAfterMove(
  EquipmentItem set,
  EquipmentItem stage, {
  Set<String> takeFromSet = const {},
}) {
  final moved = {
    for (final own in firstStageSpecsOf(set))
      if (takeFromSet.contains(own.key) ||
          !(stage.attr(own.key)?.hasValue ?? false))
        own.key: own.copyWith(
          id: EquipmentAttribute.curatedId(stage.id, own.key),
          equipmentId: stage.id,
        ),
  };
  return stage.copyWith(
    attributes: dropUnmetDependents([
      for (final a in stage.attributes)
        if (a.isCustom || !moved.containsKey(a.key)) a,
      ...moved.values,
    ]),
  );
}
