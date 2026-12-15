import 'dart:math' as math;

import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
import 'package:submersion/features/planner/domain/entities/plan_outcome.dart';
import 'package:submersion/features/planner/domain/services/diluent_switch_time.dart';
import 'package:submersion/features/planner/domain/services/segment_chain.dart';
import 'package:submersion/features/planner/domain/services/segment_rate_split.dart';

/// The run time, seconds from the start of the dive, at which each of
/// [plan]'s segments ends as the engine flies it, by segment id: rate-split
/// segments flown at [descentRate] and [ascentRate] (#5183), and a diluent
/// switch stop of [gasSwitchStopSeconds] before the segment it leads into
/// (#3263). Sums of the segments' own durations miss both.
Map<String, int> flownSegmentEnds(
  domain.DivePlan plan, {
  required double descentRate,
  required double ascentRate,
  required int gasSwitchStopSeconds,
}) {
  final segments = withDiluentSwitchTime(
    expandRateSplitSegments(
      List<PlanSegment>.from(plan.segments)
        ..sort((a, b) => a.order.compareTo(b.order)),
      plan,
      descentRate: descentRate,
      ascentRate: ascentRate,
    ),
    plan,
    gasSwitchStopSeconds: gasSwitchStopSeconds,
  );
  final ends = <String, int>{};
  for (final leg in const SegmentChain().resolve(segments)) {
    final id = leg.segment.id;
    if (id.endsWith(diluentSwitchStopIdSuffix)) continue;
    final own = id.endsWith(rateSplitHoldIdSuffix)
        ? id.substring(0, id.length - rateSplitHoldIdSuffix.length)
        : id;
    ends[own] = leg.runtimeSeconds;
  }
  return ends;
}

/// The deepest stop [outcome] makes after [plan]'s segments end, metres;
/// null when its ascent holds no stop (issue #5534). The segments end as
/// the engine flies them, at [descentRate] and [ascentRate] with diluent
/// switch stops of [gasSwitchStopSeconds]: a stop the segments themselves
/// hold is no ascent stop.
double? firstAscentStopMeters(
  PlanOutcome outcome,
  domain.DivePlan plan, {
  required double descentRate,
  required double ascentRate,
  required int gasSwitchStopSeconds,
}) {
  final segmentsEnd = flownSegmentEnds(
    plan,
    descentRate: descentRate,
    ascentRate: ascentRate,
    gasSwitchStopSeconds: gasSwitchStopSeconds,
  ).values.fold(0, math.max);
  double? deepest;
  for (final row in outcome.schedule) {
    if (row.kind != PlanScheduleRowKind.stop) continue;
    if (row.runtimeSeconds <= segmentsEnd) continue;
    if (deepest == null || row.depthMeters > deepest) {
      deepest = row.depthMeters;
    }
  }
  return deepest;
}
