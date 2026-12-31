import 'dart:async';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_result.dart'
    show DivePlanState;
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/planner/domain/entities/overhead/route_entry.dart';
import 'package:submersion/features/planner/domain/services/dive_plan_state_mapper.dart';
import 'package:submersion/features/planner/domain/services/max_segment_duration.dart';
import 'package:submersion/features/planner/domain/services/plan_state_outcome.dart';
import 'package:submersion/features/planner/presentation/providers/plan_background_results.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';

/// A segment as the editor's fields describe it, and whether it is new (to
/// be appended) or replaces the segment with its id; on an overhead plan
/// also what it carries of the route (issue #6156).
typedef MaxDurationRequest = ({
  PlanSegment segment,
  bool isNew,
  SegmentRoute? route,
});

/// [state] with [request]'s segment in place: replacing its namesake, or
/// appended after the last segment for a new one.
DivePlanState stateWithCandidate(
  DivePlanState state,
  MaxDurationRequest request,
) {
  final segment = request.segment;
  if ((state.overhead, request.route) case (final overhead?, final route?)) {
    state = state.copyWith(
      overhead: overhead.copyWith(
        entry: overhead.route.withSegment(segment.id, route),
      ),
    );
  }
  if (request.isNew) {
    final order = state.segments.isEmpty
        ? 0
        : state.segments.map((s) => s.order).reduce((a, b) => a > b ? a : b) +
              1;
    return state.copyWith(
      segments: [
        ...state.segments,
        segment.copyWith(order: order),
      ],
    );
  }
  return state.copyWith(
    segments: [
      for (final existing in state.segments)
        existing.id == segment.id
            ? segment.copyWith(order: existing.order)
            : existing,
    ],
  );
}

/// The solver as a background computation for one segment. Built here, at
/// the top level, so the closure carries nothing but [segmentId] to the
/// isolate.
PlanComputation<MaxSegmentDuration> maxSegmentDurationComputation(
  String segmentId,
) =>
    (plan, startState, config) => MaxSegmentDurationSolver(
      config: config,
    ).solve(plan, segmentId: segmentId, startState: startState);

/// The longest duration the editor's segment can take before a gas limit is
/// reached (#5426), for the plan as it stands with that segment in place.
/// Worked out off the UI isolate once the fields have settled; disposed with
/// the editor.
final maxSegmentDurationProvider = FutureProvider.autoDispose
    .family<MaxSegmentDuration, MaxDurationRequest>((ref, request) async {
      final state = ref.watch(divePlanNotifierProvider);
      final config = ref.watch(planEngineConfigProvider);
      final runner = ref.watch(planResultRunnerProvider);
      final settle = ref.watch(planResultsSettleDelayProvider);
      if (settle > Duration.zero) {
        final settled = Completer<void>();
        ref.onDispose(Timer(settle, settled.complete).cancel);
        await settled.future;
      }
      final candidate = stateWithCandidate(state, request);
      return runner.run(
        maxSegmentDurationComputation(request.segment.id),
        planForEngine(candidate),
        startStateForPlan(candidate, config: config),
        config,
      );
    }, retry: (_, _) => null);
