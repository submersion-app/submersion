import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    as domain;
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
