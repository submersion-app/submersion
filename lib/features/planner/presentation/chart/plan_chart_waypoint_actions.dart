import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/planner/presentation/chart/plan_chart_edit_controller.dart';
import 'package:submersion/features/planner/presentation/chart/plan_chart_geometry.dart';
import 'package:submersion/features/planner/presentation/chart/plan_profile_chart.dart';
import 'package:submersion/features/planner/presentation/chart/plan_waypoint_menu.dart';
import 'package:submersion/features/planner/presentation/providers/plan_series_providers.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_returns_in_profile.dart';

/// The plan chart's edits to its waypoints that do not follow the pointer:
/// a double-tap adds one, and the waypoint menu removes one or switches gas
/// there. Split from the chart's state to keep that file in size.
mixin PlanChartWaypointActions on ConsumerState<PlanProfileChart> {
  var _idCounter = 0;

  String newSegmentId() =>
      'seg_${DateTime.now().microsecondsSinceEpoch}_${_idCounter++}';

  List<PlanSegment> get orderedSegments {
    final segments = List<PlanSegment>.from(
      ref.read(divePlanNotifierProvider).segments,
    )..sort((a, b) => a.order.compareTo(b.order));
    return segments;
  }

  /// A DPV mission generates the profile from its route, so the chart only
  /// scrubs it: an edit here would disagree with the route and be replaced
  /// by the next mission edit. A plan whose dive has been dived is locked
  /// (issue #3565). An overhead plan with returns from side passages has
  /// time in its profile its segments do not hold (issue #5534).
  bool get chartReadOnly =>
      ref.read(divePlanNotifierProvider).mission != null ||
      ref.read(divePlanNotifierProvider).overheadReturnsInProfile ||
      ref.read(planLockedProvider);

  void doubleTapAt(PlanChartGeometry geometry, Offset local) {
    final split = splitSegmentAt(
      ordered: orderedSegments,
      timeSeconds: geometry.timeAtDx(local.dx),
      depthMeters: geometry.depthAtDy(local.dy),
      depthUnitScale: geometry.depthUnitScale,
      idGen: newSegmentId,
    );
    if (split == null) return;
    final notifier = ref.read(divePlanNotifierProvider.notifier);
    if (split.replaceId.isEmpty) {
      notifier.addSegment(split.replacements.single);
    } else {
      notifier.replaceSegment(split.replaceId, split.replacements);
    }
  }

  /// The menu for the waypoint at the end of [segmentId]. It is keyed by
  /// segment, not index, because the plan can change while the menu is open.
  Future<void> showWaypointMenuFor(
    BuildContext context,
    String segmentId,
    Offset globalPosition,
  ) async {
    final action = await showWaypointMenu(
      context: context,
      globalPosition: globalPosition,
      tanks: ref.read(divePlanNotifierProvider).tanks,
    );
    if (action == null || !mounted || chartReadOnly) return;

    switch (action) {
      case RemoveWaypointAction():
        removeWaypoint(segmentId);
      case SwitchGasAction(:final tank):
        final ordered = orderedSegments;
        final index = ordered.indexWhere((s) => s.id == segmentId);
        if (index < 0) return;
        // A gas switch at vertex i applies to the FOLLOWING segment; fall
        // back to the vertex's own segment when it is the last one.
        final target = index + 1 < ordered.length
            ? ordered[index + 1]
            : ordered[index];
        ref
            .read(divePlanNotifierProvider.notifier)
            .updateSegment(
              target.id,
              target.copyWith(gasMix: tank.gasMix, tankId: tank.id),
            );
    }
  }

  /// Removes the waypoint at the end of [segmentId], leaving every other
  /// waypoint in place (see [removeVertex]).
  void removeWaypoint(String segmentId) {
    final ordered = orderedSegments;
    final index = ordered.indexWhere((s) => s.id == segmentId);
    if (index < 0) return;
    final removal = removeVertex(ordered: ordered, vertexIndex: index);
    final notifier = ref.read(divePlanNotifierProvider.notifier);
    // Update before removing: removal renumbers the orders, and the update
    // carries the next leg's order from before it.
    for (final (id, segment) in removal.updates) {
      notifier.updateSegment(id, segment);
    }
    notifier.removeSegment(
      removal.removeId,
      intoNext: removal.updates.isNotEmpty,
    );
    final selected = ref.read(selectedSegmentIdProvider.notifier);
    if (selected.state == removal.removeId) selected.state = null;
  }
}
