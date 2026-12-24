import 'package:uuid/uuid.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/constants/tank_presets.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_result.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';

/// Namespace for the id of the cylinder a plan with only suit inflation
/// bottles gets in their place (issue #4243). Frozen: the same plan must
/// give the same cylinder on every load and every device.
const String kSuitOnlyPlanTankNamespace =
    'eb31c324-c1a9-4a86-afd2-270a5d95dea2';

/// The cylinder a new plan starts with: an AL80 of air at the plan fill
/// pressure.
DiveTank defaultPlanTank({required String id}) => DiveTank(
  id: id,
  name: 'Primary',
  volume: 11.1, // AL80
  workingPressure: 207.0,
  startPressure: TankPresets.planFillPressureBar,
  gasMix: const GasMix(o2: 21, he: 0),
  role: TankRole.backGas,
  order: 0,
);

/// A plan's tanks and segments holding breathing gas only (issue #4243).
typedef BreathingPlanParts = ({
  List<DiveTank> tanks,
  List<PlanSegment> segments,
});

/// [tanks] and [segments] with every suit inflation bottle stripped, and
/// every surface supply hose (issue #5753), which has no volume to plan on.
///
/// A plan is breathing gas: the engine plans deco, reserves and bailouts on
/// every tank it is given, so a suit inflation bottle must never reach one.
/// Every way into a plan (the What-if conversion, a saved cylinder, a stored
/// or imported plan) strips it. A segment that named a stripped bottle moves
/// to the first remaining tank and takes its gas, since the engine reads a
/// segment's own mix. A plan whose only tanks are bottles gets a new plan's
/// cylinder ([defaultPlanTank]) in their place, since the engine needs one
/// tank to plan on; a bottle's own volume and mix are never planned on. Its
/// id is derived from the first bottle's, so the same plan always gives the
/// same cylinder.
///
/// Returns the same lists when there is no bottle.
BreathingPlanParts breathingPlanParts(
  List<DiveTank> tanks,
  List<PlanSegment> segments,
) {
  if (tanks.every((t) => t.role.isPlannable)) {
    return (tanks: tanks, segments: segments);
  }
  final breathing = [
    for (final tank in tanks)
      if (tank.role.isPlannable) tank,
  ];
  final stripped = {
    for (final tank in tanks)
      if (!tank.role.isPlannable) tank.id,
  };
  // Named from the first bottle's id, so one plan always loads the same.
  final fallback =
      breathing.firstOrNull ??
      defaultPlanTank(
        id: const Uuid().v5(
          kSuitOnlyPlanTankNamespace,
          'submersion:suit-only-plan-tank:${tanks.first.id}',
        ),
      );
  return (
    tanks: breathing.isEmpty ? [fallback] : breathing,
    segments: [
      for (final segment in segments)
        stripped.contains(segment.tankId)
            ? segment.copyWith(tankId: fallback.id, gasMix: fallback.gasMix)
            : segment,
    ],
  );
}

/// [plan] holding breathing gas only; see [breathingPlanParts]. Returns
/// [plan] itself when it holds no bottle.
DivePlanState withoutSuitInflationCylinders(DivePlanState plan) {
  final parts = breathingPlanParts(plan.tanks, plan.segments);
  if (identical(parts.tanks, plan.tanks)) return plan;
  return plan.copyWith(tanks: parts.tanks, segments: parts.segments);
}
