import 'dart:math' as math;

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/features/dive_lab/domain/entities/branch_state.dart';
import 'package:submersion/features/dive_lab/domain/entities/scenario_intervention.dart';
import 'package:submersion/features/dive_lab/domain/entities/scenario_request.dart';
import 'package:submersion/features/dive_lab/domain/entities/scenario_settings.dart';
import 'package:submersion/features/dive_lab/domain/services/replay_schedule_rewriter.dart';
import 'package:submersion/features/dive_lab/domain/services/tank_schedule.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;

/// The planner input the re-plan pipeline feeds to PlanEngine.
class CompiledScenario {
  const CompiledScenario({
    required this.plan,
    required this.forcedTankId,
    required this.extraLastStopSeconds,
  });

  final domain.DivePlan plan;

  /// The tank the remaining bottom breathes when an intervention switches
  /// gas at the branch (switchGas, bailOut); null = the recorded schedule.
  final String? forcedTankId;

  /// Seconds the synthesizer appends to the final stop (ascentPolicy).
  final int extraLastStopSeconds;
}

/// The tank the remaining bottom must breathe for [interventions], resolved
/// before compiling segments: the switchGas tank, or the best bailout tank
/// at the branch depth. Null when the recorded schedule stands.
String? forcedTankIdFor({
  required List<ScenarioIntervention> interventions,
  required List<DiveTank> tanks,
  required double branchDepth,
  required double maxPpO2,
}) {
  tanks = availableScenarioTanks(tanks, interventions);
  for (final i in interventions) {
    if (i is SwitchGasIntervention &&
        (i.tank is HypotheticalTankRef ||
            tanks.any((t) => t.id == i.tank.tankId))) {
      return i.tank.tankId;
    }
  }
  for (final i in interventions) {
    if (i is BailOutIntervention) {
      final pool = bailoutPool(i, tanks);
      return bestTankForDepth(pool, branchDepth, maxPpO2: maxPpO2)?.id;
    }
  }
  return null;
}

CompiledScenario compileScenarioPlan({
  required ScenarioRequest request,
  required BranchState branch,
  required ScenarioSettings settings,
  required List<ScenarioIntervention> interventions,
  required List<PlanSegment> remainingBottom,
}) {
  final scenario = request.scenario;

  DiveTank atBranch(DiveTank t) {
    final p = branch.pressureFor(t.id);
    return p != null ? t.copyWith(startPressure: p) : t;
  }

  var tanks = <DiveTank>[
    for (final t in availableScenarioTanks(request.tanks, interventions))
      atBranch(t),
  ];
  var mode = switch (request.diveMode) {
    DiveMode.ccr => domain.PlanMode.ccr,
    DiveMode.scr => domain.PlanMode.scr,
    DiveMode.oc ||
    DiveMode.gauge ||
    DiveMode.freedive ||
    DiveMode.snorkeling ||
    DiveMode.unspecified => domain.PlanMode.oc,
  };
  var sacBottom = branch.sacLitersPerMin;
  double? sacDeco;
  String? forcedTankId;
  var ascentRate = settings.ascentRate;
  var lastStopDepth = settings.lastStopDepth;
  var gasSwitchStopSeconds = settings.gasSwitchStopSeconds;
  var extraLastStopSeconds = 0;

  for (final i in interventions) {
    switch (i) {
      case SwitchGasIntervention(:final tank):
        switch (tank) {
          case ExistingTankRef(:final tankId):
            tanks = [
              for (final t in tanks)
                t.id == tankId
                    ? t.copyWith(decoSwitchDepth: branch.depthMeters)
                    : t,
            ];
            forcedTankId = tankId;
          case HypotheticalTankRef():
            tanks = [
              ...tanks,
              hypotheticalTank(
                tank,
              ).copyWith(decoSwitchDepth: branch.depthMeters),
            ];
            forcedTankId = tank.tankId;
        }
      case ShareGasIntervention(:final buddyFactor):
        final stressed =
            branch.sacLitersPerMin *
            2.5 *
            (buddyFactor ?? settings.buddyFactor);
        sacBottom = stressed;
        sacDeco = stressed;
      case BailOutIntervention():
        tanks = [
          for (final t in bailoutPool(
            i,
            availableScenarioTanks(request.tanks, interventions),
          ))
            atBranch(t),
        ];
        mode = domain.PlanMode.oc;
        final stressed = branch.sacLitersPerMin * 2.5;
        sacBottom = stressed;
        sacDeco = stressed;
        forcedTankId = bestTankForDepth(
          tanks,
          branch.depthMeters,
          maxPpO2: settings.ppO2Deco,
        )?.id;
      case AscentPolicyIntervention(
        ascentRate: final rate,
        lastStopDepth: final lastStop,
        extraLastStopSeconds: final extra,
        gasSwitchStopSeconds: final switchStop,
      ):
        if (rate != null && rate > 0) ascentRate = rate;
        if (lastStop != null && lastStop > 0) lastStopDepth = lastStop;
        if (switchStop != null && switchStop >= 0) {
          gasSwitchStopSeconds = switchStop;
        }
        if (extra != null && extra > 0) extraLastStopSeconds = extra;
      case LoseTankIntervention() ||
          ShiftAscentIntervention() ||
          AscendNowIntervention() ||
          ChangeGfIntervention():
        // Applied elsewhere: a lost tank is already out of the tank list
        // (availableScenarioTanks above), the rest shape segments/settings.
        break;
    }
  }

  final plan = domain.DivePlan(
    id: 'lab-${scenario.id}',
    name: scenario.name,
    createdAt: scenario.createdAt,
    updatedAt: scenario.createdAt,
    mode: mode,
    altitude: settings.altitudeMeters,
    waterType: settings.waterType,
    gfLow: settings.gfLowPercent,
    gfHigh: settings.gfHighPercent,
    descentRate: settings.descentRate,
    ascentRate: ascentRate,
    lastStopDepth: lastStopDepth,
    gasSwitchStopSeconds: gasSwitchStopSeconds,
    airBreaks: settings.airBreaks,
    sacBottom: sacBottom,
    sacDeco: sacDeco,
    reservePressure: settings.reservePressureBar,
    sourceDiveId: request.diveId,
    setpointLow: request.setpointLow,
    setpointHigh: request.setpointHigh,
    segments: anchoredAtDepth(remainingBottom, branch.depthMeters),
    tanks: tanks,
  );
  // A slower ascent rate slows every tier of the ascent (the engine ascends
  // at a rate per phase since #1479); a faster one never speeds up a tier
  // that is already slower than it. The plan leaves its tiers unset, so the
  // rates to compare are the ones the engine will resolve them to.
  final rates = settings.engineConfig.resolvedFor(plan);
  final tiered = ascentRate == settings.ascentRate
      ? plan
      : plan.copyWith(
          intermediateAscentRate: math.min(
            rates.intermediateAscentRate,
            ascentRate,
          ),
          shallowAscentRate: math.min(rates.shallowAscentRate, ascentRate),
          finalAscentRate: math.min(rates.finalAscentRate, ascentRate),
        );
  return CompiledScenario(
    plan: tiered,
    forcedTankId: forcedTankId,
    extraLastStopSeconds: extraLastStopSeconds,
  );
}

/// [segments] with a zero-duration waypoint at [branchDepth] in front. A
/// waypoint plan resolves from the surface (`SegmentChain.resolve` starts
/// every chain at 0 m), so a remainder that begins at depth would otherwise
/// read as a descent from the surface lasting its whole first segment. The
/// anchor takes no time and no gas; the engine arrives at the branch depth
/// instantly, which is where the branch state already puts it. It sits at
/// the branch depth, not the first segment's target: a remainder that opens
/// with a transition (the branch was the last sample of a level) must start
/// where the diver is, not where the transition ends. A remainder that
/// already opens with a zero-duration hold (the ascend-now anchor) needs
/// nothing.
List<PlanSegment> anchoredAtDepth(
  List<PlanSegment> segments,
  double branchDepth,
) {
  if (segments.isEmpty || segments.first.durationSeconds == 0) return segments;
  final first = segments.first;
  return [
    first.copyWith(
      id: '${first.id}-anchor',
      targetDepth: branchDepth,
      durationSeconds: 0,
      order: 0,
    ),
    for (var k = 0; k < segments.length; k++)
      segments[k].copyWith(order: k + 1),
  ];
}
