import 'dart:math' as math;

import 'package:submersion/core/constants/gas_model.dart';
import 'package:submersion/core/utils/gas_compressibility.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';

/// Whether a worst-case bailout cylinder breaks the plan's reserve (#5425):
/// it was breathed and ends below [reservePressure] or at 0 bar, which the
/// main plan also calls empty, or its use exceeds its own fill (#3190). A
/// cylinder with no start pressure has nothing to read.
bool bailoutBreaksReserve({
  required double litersUsed,
  required double? totalLiters,
  required double? remainingPressure,
  required double reservePressure,
}) {
  if (totalLiters != null && litersUsed > totalLiters) return true;
  return litersUsed > 0 &&
      remainingPressure != null &&
      (remainingPressure <= 0 || remainingPressure < reservePressure);
}

/// Whether a worst-case bailout cylinder runs dry: breathed down to 0 bar
/// or beyond its fill, the main plan's gas-out rule.
bool _bailoutRunsDry(PlanTankUsage usage) =>
    usage.litersUsed > 0 &&
    ((usage.totalLiters != null && usage.litersUsed > usage.totalLiters!) ||
        (usage.remainingPressure != null && usage.remainingPressure! <= 0));

/// The bailout gas usable before the reserve (#5425), summed per cylinder:
/// what each of [tanks] still holds after [spentByTank] (keyed by tank id),
/// less what [reservePressure] holds in it, floored at 0 so a cylinder
/// already breathed below its reserve takes nothing from the others. A
/// cylinder filled below the reserve holds only its fill; one with no fill
/// holds nothing.
double bailoutUsableLiters({
  required List<DiveTank> tanks,
  required Map<String, double> spentByTank,
  required double reservePressure,
  required GasModel model,
}) {
  var usable = 0.0;
  for (final tank in tanks) {
    final start = tank.startPressure;
    if (start == null || start <= 0) continue;
    double liters(double bar) => gasVolume(
      tankSizeLiters: tank.volume ?? 11.0,
      pressureBar: bar,
      o2Percent: tank.gasMix.o2,
      hePercent: tank.gasMix.he,
      model: model,
    );
    final left = liters(start) - (spentByTank[tank.id] ?? 0.0);
    usable += math.max(0.0, left - liters(math.min(reservePressure, start)));
  }
  return usable;
}

/// One issue per worst-case bailout cylinder that runs dry, down to 0 bar or
/// past its fill (critical), or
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
        if (_bailoutRunsDry(usage))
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
