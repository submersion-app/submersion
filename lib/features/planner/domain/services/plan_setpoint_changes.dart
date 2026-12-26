import 'dart:math' as math;

import 'package:submersion/core/deco/ascent/ascent_gas_plan.dart';
import 'package:submersion/core/deco/ascent/ccr_loop_ascent_gas.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/services/diluent_switch_time.dart';
import 'package:submersion/features/planner/domain/services/plan_engine.dart';
import 'package:submersion/features/planner/domain/services/segment_chain.dart';

/// One stretch of a dive for [setpointChangesAlong]: from [startSeconds] at
/// [startDepth] to [endSeconds] at [endDepth], depth linear in time.
/// [setpointAt] gives the loop's setpoint at a depth on it, null off the
/// loop. [leg] is the index of the authored leg it is, null on the computed
/// ascent.
typedef SetpointPiece = ({
  double startSeconds,
  double endSeconds,
  double startDepth,
  double endDepth,
  double? Function(double depth) setpointAt,
  int? leg,
});

/// Every change of setpoint along [pieces], in dive order.
///
/// The setpoint can change only between pieces or where a piece crosses one
/// of [cutDepths] (the switch depth and the ascent setpoint stages). The loop's first setpoint is where the
/// dive starts, not a change. A stretch off the loop has none and does not
/// end the one in force, so coming back to the loop on another setpoint is a
/// change.
List<PlanSetpointChange> setpointChangesAlong(
  Iterable<SetpointPiece> pieces, {
  Iterable<double> cutDepths = const [],
}) {
  final changes = <PlanSetpointChange>[];
  double? current;
  for (final piece in pieces) {
    final shallow = math.min(piece.startDepth, piece.endDepth);
    final deep = math.max(piece.startDepth, piece.endDepth);
    final cuts =
        [
          for (final depth in cutDepths)
            if (depth > shallow && depth < deep) depth,
        ]..sort(
          (a, b) => (a - piece.startDepth).abs().compareTo(
            (b - piece.startDepth).abs(),
          ),
        );
    final depths = [piece.startDepth, ...cuts, piece.endDepth];
    for (var i = 0; i + 1 < depths.length; i++) {
      final from = depths[i];
      // Read between the cuts, never on one, where either side could answer.
      final setpoint = piece.setpointAt((from + depths[i + 1]) / 2);
      if (setpoint == null) continue;
      final last = current;
      current = setpoint;
      if (last == null || (setpoint - last).abs() <= _epsilon) continue;
      changes.add((
        seconds: _timeAt(piece, from),
        depthMeters: from,
        setpointBar: setpoint,
        leg: piece.leg,
      ));
    }
  }
  return changes;
}

double _timeAt(SetpointPiece piece, double depth) {
  final span = piece.endDepth - piece.startDepth;
  if (span == 0) return piece.startSeconds;
  return piece.startSeconds +
      (depth - piece.startDepth) /
          span *
          (piece.endSeconds - piece.startSeconds);
}

/// [legs] as [SetpointPiece]s: a leg on the CCR loop at [plan]'s setpoint
/// there, its own when it sets one. [config] is resolved for [plan].
List<SetpointPiece> legSetpointPieces(
  domain.DivePlan plan,
  Iterable<ResolvedLeg> legs,
  PlanEngineConfig config,
) => [
  for (final (i, leg) in legs.indexed)
    (
      startSeconds: leg.startRuntimeSeconds.toDouble(),
      endSeconds: leg.runtimeSeconds.toDouble(),
      startDepth: leg.startDepth,
      endDepth: leg.endDepth,
      setpointAt: modeFor(plan, leg.segment) == domain.PlanMode.ccr
          ? (depth) => setpointAt(
              plan,
              depth,
              config: config,
              segment: leg.segment,
              onFinalAscent: leg.onFinalAscent,
            )
          : (_) => null,
      leg: i,
    ),
];

/// The computed ascent from [fromDepth] at [startSeconds] to the surface at
/// [endSeconds], through [stops], as [SetpointPiece]s: on [ascentPlan]'s
/// setpoint when it is a CCR loop, off the loop otherwise. None when the
/// authored legs already end at the surface.
List<SetpointPiece> ascentSetpointPieces(
  AscentGasPlan ascentPlan,
  List<PlanStop> stops, {
  required double fromDepth,
  required int startSeconds,
  required int endSeconds,
}) {
  if (fromDepth <= 0) return const [];
  final double? Function(double) at = ascentPlan is CcrLoopAscentGas
      ? ascentPlan.setpointAt
      : (_) => null;
  final pieces = <SetpointPiece>[];
  var seconds = startSeconds.toDouble();
  var depth = fromDepth;
  void to(double nextSeconds, double nextDepth) {
    pieces.add((
      startSeconds: seconds,
      endSeconds: nextSeconds,
      startDepth: depth,
      endDepth: nextDepth,
      setpointAt: at,
      leg: null,
    ));
    seconds = nextSeconds;
    depth = nextDepth;
  }

  for (final stop in stops) {
    to(stop.arrivalRuntimeSeconds.toDouble(), stop.depthMeters);
    to(
      (stop.arrivalRuntimeSeconds + stop.durationSeconds).toDouble(),
      stop.depthMeters,
    );
  }
  to(endSeconds.toDouble(), 0);
  return pieces;
}

/// The setpoint each line of [rows] changes to, by line index, the last one
/// when several changes of [changes] fall on one line. [rows] open with a
/// line per authored leg, so a change on a leg goes to that leg's line; one
/// on the computed ascent goes to the line whose stretch of run time it
/// falls in. A travel line that ends at the change's own depth is split
/// there, so the change is the next line's, whatever whole second the split
/// was rounded to (#5923).
///
/// A computed ascent line reads its ppO2 at its deeper end, before a change
/// on the way up, so the table names the new setpoint on such a line rather
/// than marking the line after it: a no-stop ascent has no line after it,
/// and an authored ascent already reads the new setpoint (#6021 review).
Map<int, double> setpointChangesByRow(
  List<PlanScheduleRow> rows,
  List<PlanSetpointChange> changes,
) {
  final byRow = <int, double>{};
  var row = 0;
  for (final change in changes) {
    if (change.leg case final leg?) {
      if (leg < rows.length) byRow[leg] = change.setpointBar;
      continue;
    }
    while (row < rows.length &&
        (change.seconds >= rows[row].runtimeSeconds ||
            _endsAtChange(rows[row], change))) {
      row++;
    }
    if (row == rows.length) break;
    byRow[row] = change.setpointBar;
  }
  return byRow;
}

/// [rows] with [PlanScheduleRow.setpointChange] set on each line one of
/// [changes] falls on, as [setpointChangesByRow] places them.
List<PlanScheduleRow> withSetpointChanges(
  List<PlanScheduleRow> rows,
  List<PlanSetpointChange> changes,
) {
  final marked = setpointChangesByRow(rows, changes);
  return [
    for (final (i, row) in rows.indexed)
      marked.containsKey(i) ? _marked(row) : row,
  ];
}

PlanScheduleRow _marked(PlanScheduleRow row) => PlanScheduleRow(
  kind: row.kind,
  depthMeters: row.depthMeters,
  durationSeconds: row.durationSeconds,
  runtimeSeconds: row.runtimeSeconds,
  gasFO2: row.gasFO2,
  gasFHe: row.gasFHe,
  tankId: row.tankId,
  gasSwitch: row.gasSwitch,
  setpointChange: true,
  airBreakSeconds: row.airBreakSeconds,
  airBreakTankId: row.airBreakTankId,
  ppO2: row.ppO2,
  peakPpO2: row.peakPpO2,
  endMeters: row.endMeters,
  foldedTravel: row.foldedTravel,
);

bool _endsAtChange(PlanScheduleRow row, PlanSetpointChange change) =>
    row.kind == PlanScheduleRowKind.ascent &&
    (row.depthMeters - change.depthMeters).abs() < 1e-6;

/// Whether a line whose ppO2 reads [ppO2Bar] already shows the setpoint
/// [setpointBar] it changes to, to the table's two decimals.
bool ppO2ShowsSetpoint(double ppO2Bar, double setpointBar) =>
    (ppO2Bar - setpointBar).abs() < 0.005;

/// Setpoints closer than this are one setpoint.
const double _epsilon = 0.0005;
