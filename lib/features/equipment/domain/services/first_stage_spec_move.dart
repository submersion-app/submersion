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

/// The first-stage fields on which [next] differs from [stage], in field
/// order. Empty when there is nothing to write.
List<String> changedFirstStageSpecs(EquipmentItem stage, EquipmentItem next) =>
    [
      for (final key in kFirstStageSpecKeys)
        if (catalogueComparableValue(stage.attr(key)) !=
            catalogueComparableValue(next.attr(key)))
          key,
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
  return withFirstStageValues(stage, [
    for (final own in firstStageSpecsOf(set))
      if (takeFromSet.contains(own.key) ||
          !(stage.attr(own.key)?.hasValue ?? false))
        own,
  ]);
}

/// [stage] with [values] in place of its own for the same fields, as its own
/// rows. One the result has no use for, such as a DIN thread beside a yoke
/// connection, is left out.
EquipmentItem withFirstStageValues(
  EquipmentItem stage,
  List<EquipmentAttribute> values,
) {
  final keys = {for (final value in values) value.key};
  return stage.copyWith(
    attributes: dropUnmetDependents([
      for (final a in stage.attributes)
        if (a.isCustom || !keys.contains(a.key)) a,
      for (final value in values)
        value.copyWith(
          id: EquipmentAttribute.curatedId(stage.id, value.key),
          equipmentId: stage.id,
        ),
    ]),
  );
}
