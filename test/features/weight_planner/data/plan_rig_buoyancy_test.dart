import 'package:flutter_test/flutter_test.dart';
import 'package:submersion/core/buoyancy/weight_prediction_engine.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/units.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/features/tank_presets/domain/entities/tank_preset_entity.dart';
import 'package:submersion/features/weight_planner/data/services/plan_rig_buoyancy.dart';
import 'package:submersion/features/weight_planner/presentation/helpers/plan_rig_body.dart';
import 'package:submersion/features/weight_planner/presentation/providers/plan_rig_provider.dart';

/// The Weight Calculator's rig as a value both it and the Trim Calculator
/// read (issue #5028).
void main() {
  const metric = UnitFormatter(AppSettings());
  const imperial = UnitFormatter(AppSettings(weightUnit: WeightUnit.pounds));
  final model = WeightPredictionEngine.fit(
    observations: const [],
    gearById: (_) => null,
    bodyWeightKg: 80,
  );
  const PlanRigBody none = (
    weightKg: null,
    heightCm: null,
    bodyFatPercent: null,
  );
  final now = DateTime.utc(2026);
  TankPresetEntity al80(String id) => TankPresetEntity(
    id: id,
    name: 'al80',
    displayName: 'AL80',
    volumeLiters: 11.1,
    workingPressureBar: 207,
    material: TankMaterial.aluminum,
    createdAt: now,
    updatedAt: now,
  );

  test('body text reads in the diver units', () {
    const rig = PlanRig(bodyWeightText: '176', heightCmText: '180');
    expect(planRigBody(rig, imperial).weightKg, closeTo(79.83, 0.01));
    expect(planRigBody(rig, metric).weightKg, 176);
    expect(planRigBody(rig, metric).heightCm, 180);
    expect(planRigBody(const PlanRig(), metric).weightKg, isNull);
  });

  test('a rig without a cylinder has no outcome', () {
    expect(planRigOutcome(model, const PlanRig(), none, leadKg: 6), isNull);
  });

  test('the outcome weighs the lead it is given, 0 included', () {
    final rig = PlanRig(tanks: [al80('a')]);
    expect(planRigOutcome(model, rig, none, leadKg: 6)!.result.input.leadKg, 6);
    expect(planRigOutcome(model, rig, none, leadKg: 0)!.result.input.leadKg, 0);
  });

  test('cylinders are named plan-tank-0, plan-tank-1', () {
    final rig = PlanRig(tanks: [al80('a'), al80('b')]);
    final ids = planRigOutcome(
      model,
      rig,
      none,
      leadKg: 4,
    )!.result.input.tanks.map((t) => t.id);
    expect(ids, [planTankId(0), planTankId(1)]);
    expect(planTankId(1), 'plan-tank-1');
  });

  test('a prediction needs a model', () {
    expect(predictPlanRig(null, const PlanRig(), none), isNull);
    expect(predictPlanRig(model, const PlanRig(), none), isNotNull);
  });
}
