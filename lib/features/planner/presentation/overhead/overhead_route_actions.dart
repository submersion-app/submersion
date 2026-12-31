import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_result.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    show PlanMode;
import 'package:submersion/features/planner/domain/entities/overhead/route_entry.dart';
import 'package:submersion/features/planner/domain/services/overhead/route_entry_resolver.dart';
import 'package:submersion/features/planner/presentation/overhead/overhead_junction_editor.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Whether [state] plans an overhead dive the editor shows the route for.
bool overheadEditing(DivePlanState state) =>
    (state.overhead?.enabled ?? false) &&
    state.mission == null &&
    state.mode == PlanMode.oc;

/// The diver's segments of [state] by id, in order.
List<String> overheadSegmentOrder(DivePlanState state) => [
  for (final s in state.segments) s.id,
];

/// How many currents after a T [state] still suggests rather than knows.
int overheadCurrentsToCheck(DivePlanState state) {
  final overhead = state.overhead;
  if (overhead == null) return 0;
  return resolveRouteEntry(
    overhead.route,
    overheadSegmentOrder(state),
  ).values.where((r) => r.needsCurrentCheck).length;
}

void _editRoute(WidgetRef ref, RouteEntry Function(RouteEntry entry) edit) =>
    ref
        .read(divePlanNotifierProvider.notifier)
        .editOverhead((o) => o.copyWith(entry: edit(o.route)));

/// Adds a T at the end of the list, where the team is now.
Future<void> addOverheadJunction(BuildContext context, WidgetRef ref) async {
  final state = ref.read(divePlanNotifierProvider);
  final known = state.overhead!.route.labelsBefore(
    null,
    overheadSegmentOrder(state),
  );
  final label = await showOverheadJunctionEditor(
    context,
    label: nextJunctionLabel(known),
    knownLabels: known,
  );
  if (label == null || !context.mounted) return;
  final last = ref.read(divePlanNotifierProvider).segments.lastOrNull?.id;
  _editRoute(
    ref,
    (entry) => RouteEntry(
      junctions: [
        ...entry.junctions,
        RouteJunction(
          id: const Uuid().v4(),
          afterSegmentId: last ?? RouteJunction.atStart,
          label: label,
        ),
      ],
      segments: entry.segments,
    ),
  );
}

/// Renames the T [junction].
Future<void> editOverheadJunction(
  BuildContext context,
  WidgetRef ref,
  RouteJunction junction,
) async {
  final state = ref.read(divePlanNotifierProvider);
  final known = <String>[];
  for (final row in state.overhead!.route.rows(overheadSegmentOrder(state))) {
    if (row is! JunctionRow) continue;
    if (row.junction.id == junction.id) break;
    if (!known.contains(row.junction.label)) known.add(row.junction.label);
  }
  final label = await showOverheadJunctionEditor(
    context,
    label: junction.label,
    knownLabels: known,
    editing: true,
  );
  if (label == null || !context.mounted) return;
  final order = overheadSegmentOrder(ref.read(divePlanNotifierProvider));
  _editRoute(
    ref,
    (entry) => entry.withJunctionRenamed(junction.id, label, order),
  );
}

/// Removes the T [junction]. When segments start at it, asks first: they
/// carry on from the last point then (issue #6156).
Future<void> removeOverheadJunction(
  BuildContext context,
  WidgetRef ref,
  RouteJunction junction,
) async {
  final state = ref.read(divePlanNotifierProvider);
  final order = overheadSegmentOrder(state);
  final entry = state.overhead!.route;
  List<String> cutOff(RouteEntry entry, List<String> order) {
    final before = entry.strandedSegments(order).toSet();
    return [
      for (final id
          in entry.withoutJunction(junction.id).strandedSegments(order))
        if (!before.contains(id)) id,
    ];
  }

  final cut = cutOff(entry, order);
  if (cut.isNotEmpty) {
    final l10n = context.l10n;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: const Key('overheadJunctionDeleteDialog'),
        title: Text(l10n.plannerOverhead_t_deleteTitle(junction.label)),
        content: Text(
          l10n.plannerOverhead_t_deleteBody(junction.label, cut.length),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(l10n.common_action_cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.plannerOverhead_t_delete),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
  }
  // The plan as it is now: another edit may have landed meanwhile.
  final now = overheadSegmentOrder(ref.read(divePlanNotifierProvider));
  _editRoute(
    ref,
    (entry) => entry
        .withStartsCleared(cutOff(entry, now))
        .withoutJunction(junction.id),
  );
}

/// Moves a row of the list. A move that would put a segment before the T it
/// starts at is refused, and the diver told why.
void moveOverheadRow(
  BuildContext context,
  WidgetRef ref,
  int oldIndex,
  int newIndex,
) {
  final blockedBy = ref
      .read(divePlanNotifierProvider.notifier)
      .moveOverheadRow(oldIndex, newIndex);
  if (blockedBy == null) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(context.l10n.plannerOverhead_move_blocked(blockedBy)),
      ),
    );
}

/// Takes the current suggested for [segmentId] as right.
void confirmOverheadCurrent(WidgetRef ref, String segmentId) {
  final order = overheadSegmentOrder(ref.read(divePlanNotifierProvider));
  _editRoute(ref, (entry) {
    final suggested =
        resolveRouteEntry(entry, order)[segmentId]?.inheritedAgainst ?? 0;
    return entry.withSegment(
      segmentId,
      entry.segment(segmentId).copyWith(againstMetersPerMinute: suggested),
    );
  });
}
