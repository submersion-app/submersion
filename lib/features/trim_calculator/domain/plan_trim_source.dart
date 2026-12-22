import 'package:submersion/core/buoyancy/trim/trim_spot.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_log/domain/services/trim/trim_placement.dart';
import 'package:submersion/features/equipment/domain/entities/equipment_set.dart';
import 'package:submersion/features/equipment/domain/entities/gear_link.dart';
import 'package:submersion/features/equipment/domain/services/set_bundle_resolver.dart';
import 'package:submersion/features/trim_calculator/domain/trim_lead_row.dart';
import 'package:submersion/features/weight_planner/domain/plan_rig.dart';
import 'package:submersion/features/weight_presets/domain/entities/weight_preset.dart';

/// The shared planning [rig] as a dive the trim scene builder reads (issue
/// #5028): its gear, as composed, and one cylinder per preset, named as the
/// model's tank inputs are ([planTankId]). It carries no weights: From your
/// gear's lead is the calculator's rows.
Dive planTrimDive(PlanRig rig) {
  final byId = {for (final p in rig.provenance) p.equipmentId: p};
  return Dive(
    id: 'plan',
    dateTime: DateTime.now(),
    gear: [
      for (final item in rig.gear)
        GearLink(
          item: item,
          viaEquipmentId: byId[item.id]?.viaEquipmentId,
          viaSetId: byId[item.id]?.viaSetId,
        ),
    ],
    tanks: [
      for (var i = 0; i < rig.tanks.length; i++)
        DiveTank(
          id: planTankId(i),
          name: rig.tanks[i].displayName,
          presetName: rig.tanks[i].name,
          volume: rig.tanks[i].volumeLiters,
          workingPressure: rig.tanks[i].workingPressureBar,
          material: rig.tanks[i].material,
        ),
    ],
  );
}

/// The equipment sets the rig's gear came from, each once, in the order
/// they were added.
List<String> planRigSetIds(PlanRig rig) => [
  ...{for (final p in rig.provenance) ?p.viaSetId},
];

/// The weights [setIds] bring, in order, as applying each set to a dive
/// does ([SetBundleResolver.resolve]): a set's included sets first, then its
/// own presets; a preset reached twice counts twice. A set no longer in
/// [setsById] brings none.
List<WeightEntryDraft> planSetWeights(
  List<String> setIds, {
  required Map<String, EquipmentSet> setsById,
  required Map<String, WeightPreset> presetsById,
}) => [
  for (final id in setIds)
    if (setsById[id] case final set?)
      ...SetBundleResolver.resolve(
        set,
        setsById: setsById,
        presetsById: presetsById,
        configsById: const {},
      ).weights,
];

/// The lead From your gear starts with: one row per weight the rig's sets
/// bring ([presetEntries]), placed by type and side; with none, one row of
/// the [suggestedKg] less the lead built into the gear ([builtInKg],
/// counted once), rounded to [stepKg] and never below 0, split between the
/// hip pockets.
List<TrimLeadRow> seedPlanLeadRows({
  required List<WeightEntryDraft> presetEntries,
  required double suggestedKg,
  required double builtInKg,
  required double stepKg,
}) {
  if (presetEntries.isNotEmpty) {
    return [
      // By position: one preset reached through two sets is two weights.
      for (final (i, e) in presetEntries.indexed)
        _row(
          id: 'weight:preset-$i',
          label: e.label,
          type: e.weightType,
          kg: e.amountKg,
          side: e.side,
        ),
    ];
  }
  final wanted = suggestedKg - builtInKg;
  final kg = wanted <= 0 ? 0.0 : (wanted / stepKg).round() * stepKg;
  return [
    _row(
      id: 'weight:plan',
      label: '',
      type: WeightType.integrated,
      kg: kg,
      side: null,
    ),
  ];
}

TrimLeadRow _row({
  required String id,
  required String label,
  required WeightType type,
  required double kg,
  required WeightSide? side,
}) {
  final at = trimPlacementForWeight(type, side);
  return TrimLeadRow(
    id: id,
    label: label,
    weightType: type,
    kg: kg,
    spot: at.spot,
    lateral: at.spot.sided ? at.lateral : TrimLateral.centre,
    pieceIds: at.pieceIds,
  );
}
