import 'dart:math' as math;

import 'package:submersion/core/deco/ascent/ccr_loop_ascent_gas.dart';
import 'package:submersion/core/deco/constants/buhlmann_coefficients.dart';
import 'package:submersion/core/deco/entities/setpoint_stage.dart';
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_exit_times.dart';
import 'package:submersion/features/planner/domain/services/segment_chain.dart';

/// The issues [loop]'s ascent setpoint stages raise (#5923) on a plan whose
/// resolved legs are [legs]: the final ascent is the legs on it, then the
/// computed ascent from where the last leg ends. [staged] says whether the
/// stages apply on a leg: one off the loop, or holding a setpoint of its
/// own, breathes something else. [schedule] is the whole dive's table.
Iterable<PlanIssue> ascentSetpointStageIssues(
  CcrLoopAscentGas loop,
  List<ResolvedLeg> legs, {
  required bool Function(ResolvedLeg leg) staged,
  required double ppO2Deco,
  required double lastStopDepth,
  required List<PlanScheduleRow> schedule,
}) {
  final computedFrom = legs.isEmpty ? 0.0 : legs.last.endDepth;
  return setpointStageIssues(
    loop,
    authored: [
      for (final leg in legs)
        if (leg.onFinalAscent && staged(leg))
          (
            deepest: leg.deeperEnd,
            shallowest: math.min(leg.startDepth, leg.endDepth),
            diluentFO2: leg.gasMix.o2 / 100,
            startSeconds: leg.startRuntimeSeconds,
          ),
    ],
    computedFrom: computedFrom,
    computedStartSeconds: legs.isEmpty ? 0 : legs.last.runtimeSeconds,
    ppO2Deco: ppO2Deco,
    lastStopDepth: lastStopDepth,
    schedule: schedule,
  );
}

/// A stretch of the final ascent the stages apply on, the diluent it
/// breathes there, and the run time it starts at.
typedef StagedStretch = ({
  double deepest,
  double shallowest,
  double diluentFO2,
  int startSeconds,
});

/// The issues [loop]'s ascent setpoint stages raise (#5923).
///
/// The final ascent is the [authored] stretches the stages apply on, each
/// with its own diluent, then the computed ascent from [computedFrom] to the
/// surface on [loop]'s.
///
/// A [PlanIssueType.setpointStageUnreachable] warning when the loop cannot
/// hold a stage at the deepest point it is in force on: above pure O2 less
/// water vapour, where the engine caps the setpoint too, or below what the
/// diluent there alone gives. A later stretch warns of its diluent as well,
/// which can be a richer one. The same issue as a note when the stage is held
/// at its deepest but not at the shallowest point it is still breathed, which
/// is the next stage's depth or the last stop at [lastStopDepth]: the loop
/// then gives less than the stage on the stops above, whether the diver
/// entered those stops or the engine found them.
///
/// A [PlanIssueType.ppO2Critical] issue when the ppO2 a stage gives on the
/// computed ascent exceeds [ppO2Deco]: the limit the computed ascent is held
/// to. Authored legs get their own check.
///
/// Each issue is timed from when [schedule], the whole dive's table, reaches
/// its depth.
Iterable<PlanIssue> setpointStageIssues(
  CcrLoopAscentGas loop, {
  List<StagedStretch> authored = const [],
  required double computedFrom,
  required int computedStartSeconds,
  required double ppO2Deco,
  required double lastStopDepth,
  required List<PlanScheduleRow> schedule,
}) sync* {
  // A stage's depth is kept to the millimeter, a stop's in feet is exact, so
  // one set at a stop can sit a hair above it and still applies there.
  int? arrival(double depth, {required int after}) => scheduleArrival(
    schedule,
    after: after,
    depth: depth + SetpointStage.depthSlackMeters,
  );
  final stretches = [
    ...authored,
    if (computedFrom > 0)
      (
        deepest: computedFrom,
        shallowest: 0.0,
        diluentFO2: loop.diluentFO2,
        startSeconds: computedStartSeconds,
      ),
  ];
  final stages = loop.ascentStages;
  for (var i = 0; i < stages.length; i++) {
    final stage = stages[i];
    // In force from its own depth up to the next shallower stage.
    final until = i + 1 < stages.length ? stages[i + 1].depthMeters : 0.0;
    // Where on each stretch the stage is breathed, in ascent order.
    final inForce = [
      for (final stretch in stretches)
        if (_breathes(stretch, from: stage.depthMeters, until: until))
          (
            deepest: math.min(stage.depthMeters, stretch.deepest),
            shallowest: math.max(until, stretch.shallowest),
            diluentFO2: stretch.diluentFO2,
            startSeconds: stretch.startSeconds,
          ),
    ];
    PlanIssue? deep;
    for (final (nth, stretch) in inForce.indexed) {
      final issue = _reachIssue(
        loop,
        stage,
        stretch.deepest,
        stretch.diluentFO2,
        atRuntime: arrival(stretch.deepest, after: stretch.startSeconds),
      );
      // Out of reach only further up than the loop has held it: the note
      // below. The diluent's bound falls going up, so breaking that one on
      // the way is a richer diluent's doing.
      if (issue == null || (nth > 0 && _isAboveReach(issue))) continue;
      deep = issue;
      break;
    }
    if (deep != null) {
      yield deep;
    } else if (inForce.isNotEmpty) {
      // Only the upper bound tightens going up; the diluent's falls.
      final last = inForce.last;
      final shallowest = math.min(
        math.max(last.shallowest, lastStopDepth),
        last.deepest,
      );
      // Timed from the first stretch to come up to that depth, which an
      // authored stop there holds well before the last one leaves it.
      final reaching = inForce.firstWhere(
        (stretch) =>
            stretch.shallowest <= shallowest + SetpointStage.depthSlackMeters,
      );
      final shallow = _reachIssue(
        loop,
        stage,
        shallowest,
        last.diluentFO2,
        severity: PlanIssueSeverity.info,
        atRuntime: arrival(shallowest, after: reaching.startSeconds),
      );
      if (shallow != null) yield shallow;
    }
    if (until < computedFrom) {
      final depth = math.min(stage.depthMeters, computedFrom);
      final ppO2 = loop.inspiredPpO2At(depth);
      if (ppO2 > ppO2Deco + _slack) {
        yield PlanIssue(
          type: PlanIssueType.ppO2Critical,
          severity: PlanIssueSeverity.critical,
          message:
              'ppO2 ${ppO2.toStringAsFixed(2)} bar of the ascent setpoint '
              'from ${depth.toStringAsFixed(1)} m exceeds the deco limit',
          atRuntime: arrival(depth, after: computedStartSeconds),
          atDepth: depth,
          value: ppO2,
          threshold: ppO2Deco,
        );
      }
    }
  }
}

/// Whether [stretch] breathes a stage in force [from] its depth up to
/// [until]. A stretch the diver travels takes the stage where it passes
/// [from], so one that only ends there does not breathe it; one held at that
/// depth does.
bool _breathes(
  StagedStretch stretch, {
  required double from,
  required double until,
}) {
  const slack = SetpointStage.depthSlackMeters;
  if (stretch.deepest <= until + slack) return false;
  final held = stretch.deepest - stretch.shallowest <= slack;
  return held
      ? stretch.shallowest <= from + slack
      : stretch.shallowest < from - slack;
}

/// Whether [issue] is a stage above what the loop can give, rather than below
/// what the diluent alone does.
bool _isAboveReach(PlanIssue issue) => issue.value! > issue.threshold!;

/// The issue [stage] raises at [depth], reached at [atRuntime], when the loop
/// cannot hold it there on a diluent of [diluentFO2].
PlanIssue? _reachIssue(
  CcrLoopAscentGas loop,
  SetpointStage stage,
  double depth,
  double diluentFO2, {
  PlanIssueSeverity severity = PlanIssueSeverity.warning,
  required int? atRuntime,
}) {
  final ambient = loop.environment.pressureAtDepth(depth);
  final reachable = ambient - waterVaporPressure;
  // As the loop breathes such a stage (ClosedCircuit.atLeastDiluent).
  final diluentFloor = reachable * diluentFO2;
  final setpoint = stage.setpointBar;
  final atDepth = '${depth.toStringAsFixed(1)} m';
  final String message;
  final double bound;
  if (setpoint > reachable + _slack) {
    bound = reachable;
    message =
        'Setpoint ${setpoint.toStringAsFixed(2)} bar is out of reach at '
        '$atDepth: the loop gives at most ${bound.toStringAsFixed(2)} bar '
        'there';
  } else if (setpoint < diluentFloor - _slack) {
    bound = diluentFloor;
    message =
        'Setpoint ${setpoint.toStringAsFixed(2)} bar is below the '
        '${bound.toStringAsFixed(2)} bar the diluent alone gives at $atDepth';
  } else {
    return null;
  }
  return PlanIssue(
    type: PlanIssueType.setpointStageUnreachable,
    severity: severity,
    // The engine's own wording; the planner shows the localized text from
    // plan_issue_text.dart.
    message: message,
    atRuntime: atRuntime,
    atDepth: depth,
    value: setpoint,
    threshold: bound,
  );
}

/// Where the loop's ppO2 peaks on [leg] and how high: at its deeper end, or,
/// on a final ascent whose [stages] raise the setpoint, at a stage's depth
/// further up the leg. A stage at the leg's shallower end is the next leg's:
/// the diver arrives there on the setpoint before it. [stages] is empty off
/// a CCR loop.
({double ppO2, double depth}) loopLegPeak(
  ResolvedLeg leg, {
  required List<SetpointStage> stages,
  required double Function(double depth) ppO2At,
}) {
  var peak = (ppO2: ppO2At(leg.deeperEnd), depth: leg.deeperEnd);
  if (!leg.onFinalAscent) return peak;
  final shallowerEnd = math.min(leg.startDepth, leg.endDepth);
  for (final stage in stages) {
    final depth = stage.depthMeters;
    if (depth >= leg.deeperEnd ||
        depth <= shallowerEnd + SetpointStage.depthSlackMeters) {
      continue;
    }
    final ppO2 = ppO2At(depth);
    if (ppO2 > peak.ppO2) peak = (ppO2: ppO2, depth: depth);
  }
  return peak;
}

/// Rounding slack, in bar, so a setpoint typed to the tenth is not flagged
/// for a difference no diver could act on.
const double _slack = 0.005;
