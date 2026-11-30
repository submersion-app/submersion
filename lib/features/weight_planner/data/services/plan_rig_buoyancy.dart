import 'package:submersion/core/buoyancy/buoyancy_physics.dart';
import 'package:submersion/core/buoyancy/buoyancy_twin.dart';
import 'package:submersion/core/buoyancy/twin_analyzer.dart';
import 'package:submersion/core/buoyancy/weight_prediction_engine.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/features/dive_log/data/services/buoyancy_twin_assembler.dart';
import 'package:submersion/features/equipment/domain/services/gear_feature_mapper.dart';
import 'package:submersion/features/equipment/domain/services/gear_tree.dart';
import 'package:submersion/features/weight_planner/domain/plan_rig.dart';

/// The diver's body for a prediction: kilograms, centimetres and percent,
/// null where the diver gave none (the profile's values then apply).
typedef PlanRigBody = ({
  double? weightKg,
  double? heightCm,
  double? bodyFatPercent,
});

/// The id of the rig's cylinder at [index], in the model's tank inputs and
/// in the planned dive the Trim Calculator builds (issue #5028).
String planTankId(int index) => 'plan-tank-$index';

/// The lead the diver's history predicts for [rig]; null without a model.
WeightPrediction? predictPlanRig(
  FittedWeightModel? model,
  PlanRig rig,
  PlanRigBody body,
) {
  if (model == null) return null;
  return model.predict(
    RigSpec(
      gear: [for (final item in rig.gear) ?gearFeatureFromEquipment(item)],
      tanks: [
        for (final preset in rig.tanks)
          TankSpec(
            presetName: preset.name,
            volumeL: preset.volumeLiters,
            workingPressureBar: preset.workingPressureBar,
            material: preset.material,
          ),
      ],
      waterType: rig.water,
      bodyWeightKg: body.weightKg,
      heightCm: body.heightCm,
      bodyFatPercent: body.bodyFatPercent,
    ),
  );
}

/// The buoyancy model through [rig]'s planned dive (the square profile of
/// its depth and bottom time, cylinders full to the default reserve),
/// carrying [leadKg] of lead; null without a cylinder.
BuoyancyTwinOutcome? planRigOutcome(
  FittedWeightModel model,
  PlanRig rig,
  PlanRigBody body, {
  required double leadKg,
  Map<String, double>? placement,
}) {
  if (rig.tanks.isEmpty) return null;
  final tanks = <TwinTankInput>[
    for (var i = 0; i < rig.tanks.length; i++)
      TwinTankInput(
        id: planTankId(i),
        label: rig.tanks[i].name,
        presetName: rig.tanks[i].name,
        volumeL: rig.tanks[i].volumeLiters,
        workingPressureBar: rig.tanks[i].workingPressureBar,
        material: rig.tanks[i].material,
        o2Percent: 21,
        startPressureBar: rig.tanks[i].workingPressureBar,
        endPressureBar: BuoyancyPhysics.defaultReserveBar,
      ),
  ];
  final terms = BuoyancyTwinAssembler.composeRigTerms(
    items: rig.gear,
    tanks: tanks,
    model: model,
    waterType: rig.water,
    bodyWeightKg: body.weightKg,
    heightCm: body.heightCm,
    bodyFatPercent: body.bodyFatPercent,
    rolledUpIds: GearTree.rolledUpIds(rig.provenance),
  );
  final input = TwinInput(
    profile: squareDiveProfile(
      maxDepthM: rig.maxDepthM,
      bottomMinutes: rig.bottomMinutes,
    ),
    tanks: tanks,
    suit: terms.suit,
    staticTerms: terms.staticTerms,
    leadKg: leadKg,
    // Only belt and integrated lead is ditchable; fixed placements
    // (backplate, trim) must not inflate the droppable figure, which would
    // suppress the min-ditchable warning.
    droppableLeadKg: placement != null
        ? BuoyancyTwinAssembler.droppableLeadFromPlacement(placement)
        : leadKg,
    environment: DiveEnvironment.forConditions(waterType: rig.water),
    totalMassKg: terms.totalMassKg,
  );
  final wing = rig.gear
      .where((e) => e.type == EquipmentType.bcd && e.liftCapacityKg != null)
      .map((e) => e.liftCapacityKg)
      .firstOrNull;
  final result = runBuoyancyTwin(input);
  return BuoyancyTwinOutcome(
    result: result,
    outputs: TwinAnalyzer.analyze(result),
    wingLiftCapacityKg: wing,
  );
}

/// Square synthetic dive profile for planning: descent at 18 m/min,
/// [bottomMinutes] at [maxDepthM], ascent at 9 m/min, a 3 min stop at 5 m,
/// then the surface.
///
/// Timestamps are strictly increasing. When [maxDepthM] is at (or below) the
/// 5 m stop the ascent leg has zero duration, so its transition sample is
/// skipped: emitting it would duplicate the previous sample's timestamp and
/// hand the simulator a zero-`dt` step.
List<TwinProfileSample> squareDiveProfile({
  required double maxDepthM,
  required int bottomMinutes,
}) {
  final samples = <TwinProfileSample>[
    const TwinProfileSample(timestamp: 0, depthM: 0),
  ];
  var t = (maxDepthM / 18.0 * 60).round();
  samples.add(TwinProfileSample(timestamp: t, depthM: maxDepthM));
  final bottomS = bottomMinutes * 60;
  for (var s = 30; s < bottomS; s += 30) {
    samples.add(TwinProfileSample(timestamp: t + s, depthM: maxDepthM));
  }
  t += bottomS;
  samples.add(TwinProfileSample(timestamp: t, depthM: maxDepthM));
  final ascentS = ((maxDepthM - 5).clamp(0, 100) / 9.0 * 60).round();
  if (ascentS > 0) {
    t += ascentS;
    samples.add(TwinProfileSample(timestamp: t, depthM: 5));
  }
  for (var s = 30; s < 180; s += 30) {
    samples.add(TwinProfileSample(timestamp: t + s, depthM: 5));
  }
  t += 180;
  samples.add(TwinProfileSample(timestamp: t, depthM: 5));
  samples.add(TwinProfileSample(timestamp: t + 33, depthM: 0));
  return samples;
}
