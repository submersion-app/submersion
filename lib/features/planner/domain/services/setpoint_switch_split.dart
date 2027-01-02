import 'dart:math' as math;

import 'package:submersion/core/deco/ascent/ccr_loop_ascent_gas.dart';
import 'package:submersion/core/deco/deco_model.dart';
import 'package:submersion/core/deco/entities/setpoint_stage.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/services/diluent_switch_time.dart';

/// [stretch] of the leg [segment] describes, cut wherever the loop changes
/// setpoint: at [switchDepth], the plan's resolved setpoint switch depth
/// (`PlanEngineConfig.setpointSwitchDepthFor`; infinity when the switch is
/// off, so nothing is cut there), and at each of [ascentStages], the stages
/// in force on this leg (empty off the final ascent, #5923). Breathing the
/// whole stretch on one setpoint would load the tissues and the O2 clocks
/// with the wrong one for part of it (#4009).
///
/// Only what is breathed is cut. A ramp stays one leg to the rest of the
/// engine: nearly every CCR descent crosses the switch, and none of them gains
/// a line in the table for it.
///
/// Each cut lands on the whole second nearest the crossing, because a
/// [DecoSegment] counts whole seconds, and the depth there is the change
/// itself, so each piece's mean depth is on its own side of it. A crossing
/// that rounds onto a cut already made leaves no time to cut off.
///
/// A leg off the loop or on a fixed per-segment setpoint has no setpoint to
/// change, so it comes back as it went in, as does a stretch that only
/// reaches a change without passing it.
List<DecoSegment> splitAtSetpointSwitch(
  domain.DivePlan plan,
  PlanSegment segment,
  DecoSegment stretch, {
  required double switchDepth,
  List<SetpointStage> ascentStages = const [],
  bool onFinalAscent = false,
}) {
  if (modeFor(plan, segment) != domain.PlanMode.ccr ||
      segment.setpointBar != null) {
    return [stretch];
  }
  final start = stretch.startDepth;
  final end = stretch.endDepth;
  final deeper = math.max(start, end);
  final shallower = math.min(start, end);
  bool crossed(double depth) => CcrLoopAscentGas.crossesSwitch(
    depth,
    deeperDepth: deeper,
    shallowerDepth: shallower,
  );
  final stages = SetpointStage.normalize(ascentStages);
  final firstStage = stages.isEmpty ? null : stages.first.depthMeters;
  final cuts = <double>{
    // In Bottom mode the depth is a return trigger only. A split before
    // arrival would introduce a fictitious exposure boundary on descent.
    if ((!plan.setpointSwitchAtBottom || onFinalAscent) &&
        (firstStage == null || switchDepth > firstStage) &&
        crossed(switchDepth))
      switchDepth,
    for (final stage in stages)
      if (crossed(stage.depthMeters)) stage.depthMeters,
  }.toList()..sort((a, b) => ((a - start).abs()).compareTo((b - start).abs()));
  if (cuts.isEmpty) return [stretch];

  final seconds = stretch.durationSeconds;
  final pieces = <DecoSegment>[];
  var pieceStart = start;
  var pieceStartSecond = 0;
  for (final cut in cuts) {
    final atSecond = (seconds * (cut - start) / (end - start)).round();
    if (atSecond <= pieceStartSecond || atSecond >= seconds) continue;
    pieces.add(
      DecoSegment(
        startDepth: pieceStart,
        endDepth: cut,
        durationSeconds: atSecond - pieceStartSecond,
      ),
    );
    pieceStart = cut;
    pieceStartSecond = atSecond;
  }
  if (pieces.isEmpty) return [stretch];
  pieces.add(
    DecoSegment(
      startDepth: pieceStart,
      endDepth: end,
      durationSeconds: seconds - pieceStartSecond,
    ),
  );
  return pieces;
}
