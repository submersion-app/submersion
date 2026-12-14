import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'package:submersion/core/deco/entities/dive_environment.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_calculator.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_plan_segments.dart';

/// Issues the rock-bottom minimum gas raises. It assumes a direct ascent,
/// which an overhead does not have, so an overhead plan leaves them out
/// (D5): the team check replaces them.
const _directAscentIssues = {
  PlanIssueType.minGasViolation,
  PlanIssueType.minGasAscentViolation,
  PlanIssueType.noUsableGas,
};

/// [outcome] for [plan] with the overhead calculation applied when [plan]
/// is an overhead plan (issue #5534); otherwise [outcome] unchanged.
///
/// The back-gas cylinders show the team turn pressure instead of the
/// single-diver one (D12) and no minimum gas (D5), and the team check, the
/// turn and current add their issues.
PlanOutcome applyOverhead({
  required domain.DivePlan plan,
  required PlanOutcome outcome,
  required DiveEnvironment environment,
  required domain.TurnPressureRule? rule,
  required double? customFraction,
  required double reserveBar,
  required int problemSolvingMinutes,
  required double sacLitersPerMinute,
  required double stressedSacLitersPerMinute,
  double? descentRate,
  double? ascentRate,
  List<int>? flownExitEnds,
  double climbFloorMeters = 0,
}) {
  final route = overheadRouteFor(
    plan,
    descentRate: descentRate,
    ascentRate: ascentRate,
  )?.withFlownExit(flownExitEnds);
  if (route == null) return outcome;
  final stress = OverheadCalculator.stressFactorOf(
    sacLitersPerMinute: sacLitersPerMinute,
    stressedSacLitersPerMinute: stressedSacLitersPerMinute,
  );
  final active = OverheadCalculator.activeDiver(
    plan: plan,
    name: '',
    reserveBar: reserveBar,
    sacLitersPerMinute: sacLitersPerMinute,
    stressFactor: stress,
  );
  // With no diver whose gas can be checked the route is still flown: the
  // outcome keeps it, its turn and its climb floor, for the profile to
  // match the schedule, and "no usable gas" says what is wrong.
  final divers = [
    ?active,
    for (final buddy in plan.overhead!.team)
      OverheadCalculator.buddyDiver(buddy, stress),
  ];
  final overhead = const OverheadCalculator().compute(
    route: route,
    divers: divers,
    environment: environment,
    fraction: OverheadCalculator.ruleFraction(rule, customFraction),
    problemSolvingMinutes: problemSolvingMinutes.toDouble(),
    stressFactor: stress,
    reserveBar: reserveBar,
    climbFloorMeters: climbFloorMeters,
  );

  final usages = [
    for (final usage in outcome.tankUsages)
      if (active?.cylinders.containsKey(usage.tankId) ?? false)
        usage.withOverheadTurn(overhead.turnByCylinder[usage.tankId])
      else
        usage,
  ];

  // The team check stands in for the direct-ascent issues only when it
  // checks the diver's own gas: without a usable cylinder of theirs, "no
  // usable gas" stays, whatever the buddies carry.
  final issues = [
    for (final issue in outcome.issues)
      if (active == null || !_directAscentIssues.contains(issue.type)) issue,
    ..._overheadIssues(overhead, outcome, environment),
  ]..sort((a, b) => b.severity.index.compareTo(a.severity.index));

  return outcome.copyWith(
    tankUsages: usages,
    issues: issues,
    overhead: overhead,
  );
}

List<PlanIssue> _overheadIssues(
  OverheadOutcome overhead,
  PlanOutcome outcome,
  DiveEnvironment environment,
) {
  final issues = <PlanIssue>[];
  if (overhead.blockedByCurrent) {
    issues.add(
      const PlanIssue(
        type: PlanIssueType.overheadBlockedByCurrent,
        severity: PlanIssueSeverity.critical,
        message: 'A current is as fast as the team pace or faster',
      ),
    );
  }
  final shortfall = overhead.shortfall;
  if (shortfall != null) {
    issues.add(
      PlanIssue(
        type: PlanIssueType.overheadShortfall,
        severity: PlanIssueSeverity.critical,
        message: 'Not enough gas for the worst case',
        atRuntime: shortfall.atSeconds,
        atDepth: shortfall.atDepth,
        value: shortfall.haveLiters,
        threshold: shortfall.needLiters,
        // On a team, which donor and partner fall short.
        people: [
          if (shortfall.receiver case final receiver?) ...[
            _person(overhead, shortfall.donor),
            _person(overhead, receiver),
          ],
        ],
      ),
    );
  }
  if (overhead.pastTurn) {
    issues.add(
      PlanIssue(
        type: PlanIssueType.overheadPastTurn,
        severity: PlanIssueSeverity.critical,
        message: 'The plan goes past the turn point',
        atRuntime: overhead.turnSeconds,
        value: overhead.wayInSeconds / 60,
        threshold: overhead.turnSeconds / 60,
      ),
    );
  }
  final ascent = overheadAscentLitersShared(overhead, outcome, environment);
  if (ascent != null) {
    // The diver's own margin, whatever a buddy's: a buddy falling short
    // does not make the diver's ascent covered. Where current cuts the team
    // off the need is endless, and where the diver is short already the
    // shortfall says so: neither is an ascent warning.
    final margins = [
      for (final d in overhead.divers)
        if (d.diver.isActive &&
            d.needLiters.isFinite &&
            d.haveLiters >= d.needLiters)
          d.haveLiters - d.needLiters,
    ];
    if (margins.isNotEmpty && margins.first < ascent) {
      issues.add(
        PlanIssue(
          type: PlanIssueType.overheadAscentNotCovered,
          severity: PlanIssueSeverity.warning,
          message: 'The worst case leaves too little for the ascent',
          value: margins.first,
          threshold: ascent,
        ),
      );
    }
  }
  return issues;
}

/// [diver] of [overhead]'s team as an issue names them: an unnamed buddy
/// by their place among the buddies, as the result card and the slate
/// number them.
PlanIssuePerson _person(OverheadOutcome overhead, OverheadDiver diver) {
  if (diver.isActive) return const PlanIssuePerson.planDiver();
  final buddies = [
    for (final d in overhead.divers)
      if (!d.diver.isActive) d.diver,
  ];
  return PlanIssuePerson.buddy(
    name: diver.name.trim(),
    number: buddies.indexWhere((b) => identical(b, diver)) + 1,
  );
}

/// What the ascent after the exit draws from the active diver's back gas
/// when the active diver shares it with their neediest partner, each at
/// their own stressed rate, litres (D10); null when
/// the plan breathes no back gas on the ascent.
///
/// The schedule folds the travel between stops into the line it leads to
/// ([PlanScheduleRow.foldedTravel]) and leaves it out of the line's own
/// time, so that travel is charged here as well, on the cylinder it is
/// breathed from.
@visibleForTesting
double? overheadAscentLitersShared(
  OverheadOutcome overhead,
  PlanOutcome outcome,
  DiveEnvironment environment,
) {
  final ascentStart = outcome.ascentStartSeconds;
  final active = overhead.divers.where((d) => d.diver.isActive).firstOrNull;
  if (ascentStart == null || active == null) return null;
  // The ascent starts where the segments end: the exit, its final climb
  // included, is the team check's. The profile's own ascent start can lie
  // at the turn or early in the exit, where the cave is deepest.
  final start = math.max(
    ascentStart,
    outcome.runtimeSeconds - outcome.ttsAtBottom,
  );
  final cylinders = active.diver.cylinders.keys.toSet();
  // The active diver and, on a team, the partner who breathes the most, each
  // at their own stressed rate: the receiver's RMV is theirs, not the
  // donor's.
  final partnerSac = overhead.divers
      .where((d) => !d.diver.isActive)
      .map((d) => d.diver.stressedSacLitersPerMinute)
      .fold(0.0, math.max);
  final sac = active.diver.stressedSacLitersPerMinute + partnerSac;
  double litersAt(double depth, int seconds) =>
      sac * environment.pressureAtDepth(depth) * seconds / 60;
  var liters = 0.0;
  var any = false;
  var depth = outcome.schedule.isEmpty ? 0.0 : null;
  for (final row in outcome.schedule) {
    final from = depth ?? row.depthMeters;
    depth = row.depthMeters;
    if (row.startRuntimeSeconds < start) continue;
    for (final travel in row.foldedTravel) {
      if (!cylinders.contains(travel.tankId)) continue;
      any = true;
      liters += litersAt(
        (travel.fromDepthMeters + travel.toDepthMeters) / 2,
        travel.seconds,
      );
    }
    // With its travel folded out, the line is spent at its own depth. Its
    // air break is breathed from a cylinder of its own: each part of the
    // line counts only where it draws on back gas.
    final avg = row.foldedTravel.isEmpty
        ? (from + row.depthMeters) / 2
        : row.depthMeters;
    final onBreak = row.airBreakTankId == null
        ? 0
        : row.airBreakSeconds.clamp(0, row.durationSeconds);
    if (cylinders.contains(row.tankId)) {
      any = true;
      liters += litersAt(avg, row.durationSeconds - onBreak);
    }
    if (onBreak > 0 && cylinders.contains(row.airBreakTankId)) {
      any = true;
      liters += litersAt(avg, onBreak);
    }
  }
  return any ? liters : null;
}
