import 'dart:math' as math;

import 'package:submersion/core/constants/gas_model.dart';
import 'package:submersion/core/utils/gas_compressibility.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';

/// Whether a worst-case bailout cylinder breaks the plan's reserve (#5425):
/// it was breathed and ends below [reservePressure], or its use exceeds its
/// own fill (#3190). A cylinder with no start pressure has nothing to read.
bool bailoutBreaksReserve({
  required double litersUsed,
  required double? totalLiters,
  required double? remainingPressure,
  required double reservePressure,
}) {
  if (totalLiters != null && litersUsed > totalLiters) return true;
  return litersUsed > 0 &&
      remainingPressure != null &&
      remainingPressure < reservePressure;
}

/// The bailout gas usable before the reserve (#5425): [availableLiters] less
/// what [reservePressure] holds in each of [tanks] with a size and a fill,
/// floored at 0. A cylinder filled below the reserve holds only its fill.
double bailoutUsableLiters({
  required double availableLiters,
  required List<DiveTank> tanks,
  required double reservePressure,
  required GasModel model,
}) {
  var held = 0.0;
  for (final tank in tanks) {
    final start = tank.startPressure;
    if (start == null || start <= 0) continue;
    held += gasVolume(
      tankSizeLiters: tank.volume ?? 11.0,
      pressureBar: math.min(reservePressure, start),
      o2Percent: tank.gasMix.o2,
      hePercent: tank.gasMix.he,
      model: model,
    );
  }
  return math.max(0.0, availableLiters - held);
}

/// One issue per worst-case bailout cylinder that runs dry (critical) or
/// ends below [reservePressure] (alert), timed at [worstCaseRuntimeSeconds],
/// the instant the loop is assumed to fail (#5425).
List<PlanIssue> bailoutGasIssues({
  required List<PlanTankUsage> usages,
  required double reservePressure,
  required int worstCaseRuntimeSeconds,
}) {
  return [
    for (final usage in usages)
      if (usage.remainingPressure case final remaining?)
        if (usage.totalLiters != null && usage.litersUsed > usage.totalLiters!)
          PlanIssue(
            type: PlanIssueType.bailoutGasOut,
            severity: PlanIssueSeverity.critical,
            message: 'Bailout cylinder runs out of gas',
            atRuntime: worstCaseRuntimeSeconds,
            tankId: usage.tankId,
            value: remaining,
            threshold: 0,
          )
        else if (usage.reserveViolation)
          PlanIssue(
            type: PlanIssueType.bailoutReserveViolation,
            severity: PlanIssueSeverity.alert,
            message:
                'Bailout cylinder ends below the '
                '${reservePressure.toStringAsFixed(0)} bar reserve',
            atRuntime: worstCaseRuntimeSeconds,
            tankId: usage.tankId,
            value: remaining,
            threshold: reservePressure,
          ),
  ];
}
