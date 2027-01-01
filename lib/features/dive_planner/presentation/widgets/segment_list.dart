import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_result.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/dive_planner/presentation/widgets/segment_editor.dart';
import 'package:submersion/features/dive_planner/presentation/widgets/segment_tile.dart';
import 'package:submersion/features/dive_planner/presentation/widgets/simple_plan_dialog.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    show PlanMode;
import 'package:submersion/features/planner/domain/services/diluent_switch_time.dart';
import 'package:submersion/features/planner/domain/services/dive_plan_state_mapper.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_plan_segments.dart';
import 'package:submersion/features/planner/domain/services/overhead/overhead_route.dart'
    show OverheadRouteTimes, overheadReturnMarkerId;
import 'package:submersion/features/planner/domain/services/plan_engine.dart'
    show setpointChangeDepthsFor;
import 'package:submersion/features/planner/domain/services/plan_setpoint_changes.dart';
import 'package:submersion/features/planner/domain/services/schedule_lines.dart';
import 'package:submersion/features/planner/domain/services/segment_chain.dart';
import 'package:submersion/features/planner/domain/services/segment_rate_split.dart';
import 'package:submersion/features/planner/domain/services/tank_role_resolver.dart';
import 'package:submersion/features/planner/domain/entities/overhead/route_entry.dart';
import 'package:submersion/features/planner/domain/services/overhead/route_entry_resolver.dart';
import 'package:submersion/features/planner/presentation/overhead/overhead_route_actions.dart';
import 'package:submersion/features/planner/presentation/overhead/overhead_route_rows.dart';
import 'package:submersion/features/planner/presentation/overhead/overhead_segment_fields.dart';
import 'package:submersion/features/planner/presentation/providers/plan_hover.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart'
    show
        planEngineConfigProvider,
        planOutcomeProvider,
        resolvedPlanEngineConfigProvider;
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/haptics/app_haptics.dart';

/// The id the segment being added is worked out under before it has its own:
/// an empty one would stand for the entrance ([RouteJunction.atStart]).
const _newSegmentId = 'new-segment';

/// Whether a long press anywhere on a segment starts a reorder: on the
/// platforms where Flutter's own reorderable list does so.
bool get _reorderOnLongPress => switch (defaultTargetPlatform) {
  TargetPlatform.android ||
  TargetPlatform.iOS ||
  TargetPlatform.fuchsia => true,
  _ => false,
};

/// The plan's legs by segment id, chained with the side-passage returns an
/// overhead plan swims between the diver's segments, so a segment that starts
/// at a T starts at that T's depth rather than where the segment
/// before it ended (#5540). [segments] are a plan's, returns included.
Map<String, ResolvedLeg> _legsWithReturns(List<PlanSegment> segments) => {
  for (final leg in const SegmentChain().resolve(
    List<PlanSegment>.from(segments)
      ..sort((a, b) => a.order.compareTo(b.order)),
  ))
    leg.segment.id: leg,
};

/// Widget for displaying and managing plan segments.
///
/// Given a [plan], it shows that plan's segments read-only instead of the
/// editor's: a logged dive's plan, as it was (issue #3565).
class SegmentList extends ConsumerWidget {
  const SegmentList({super.key, this.plan});

  final DivePlanState? plan;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final readOnly = plan != null;
    final DivePlanState planState = plan ?? ref.watch(divePlanNotifierProvider);
    final theme = Theme.of(context);
    final units = ref.watch(unitFormatterProvider);
    // Resolved once per build, not once per row. The state's list order is
    // the authoring order (stateFromDivePlan sorts, and the notifier keeps
    // `order` in step with the list), which is what SegmentChain chains.
    final authoredLegs = const SegmentChain().resolve(planState.segments);

    // The configured gas-switch stop time (#3263) inserts a flat stop leg
    // of its own wherever the dive switches diluent, and
    // PlanEngine.compute/buildCanvasSeries add it before computing the RT
    // this list's subtitle claims to match -- so this list must add it too,
    // or its own RT silently falls behind the computed schedule it promises
    // to agree with (confirmed: a 5-minute configured gas-switch time never
    // showed up here at all). A second, separately-resolved chain supplies
    // just the adjusted runtimeSeconds, looked up by the original segment's
    // own id below -- withDiluentSwitchTime's inserted stop leg means this
    // chain is no longer the same length as [legs] and must not be indexed
    // the same way. expandRateSplitSegments (#3264) is left out here on
    // purpose: it can ALSO add a leg of its own, which [legs] above must
    // never see -- this list shows exactly one row per authored segment,
    // with the diver's own typed duration unless a rate-split leg's travel
    // outlasts it (below), since edit/delete/reorder key off
    // that same one-row-per-segment correspondence to [planState.segments].
    final statePlan = const TankRoleResolver().apply(
      divePlanFromState(planState),
    );
    // A plan shown read-only resolves its own settings, not the editor's.
    final config = readOnly
        ? ref.watch(planEngineConfigProvider).resolvedFor(statePlan)
        : ref.watch(resolvedPlanEngineConfigProvider);
    // An overhead plan's returns and exit at the rates the engine flies, so
    // the times below match the computed schedule (issue #5534).
    final resolvedPlan = withOverheadSegments(
      statePlan,
      descentRate: config.descentRate,
      ascentRate: config.ascentRate,
    );
    // A segment that starts at a T starts at that T's depth: its start
    // and phase come from the chain with the returns, everything else stays
    // the diver's own. The exit counts too: a flat leg the way in ends on,
    // shallower than its deepest point, is the team swimming on, which the
    // chain without the exit would call a stop.
    final withReturns = _legsWithReturns(resolvedPlan.segments);
    final legs = [
      for (final leg in authoredLegs)
        if (withReturns[leg.segment.id] case final placed?
            when placed.startDepth != leg.startDepth ||
                placed.phase != leg.phase)
          ResolvedLeg(
            segment: leg.segment,
            startDepth: placed.startDepth,
            phase: placed.phase,
            runtimeSeconds: leg.runtimeSeconds,
          )
        else
          leg,
    ];
    final flownPieces = expandRateSplitSegments(
      List<PlanSegment>.from(resolvedPlan.segments)
        ..sort((a, b) => a.order.compareTo(b.order)),
      resolvedPlan,
      descentRate: config.descentRate,
      ascentRate: config.ascentRate,
    );
    // How long each authored segment is flown: a rate-split leg whose
    // travel outlasts its time is stretched to the travel (#5183).
    final flownSeconds = <String, int>{};
    for (final piece in flownPieces) {
      final id = rateSplitSegmentId(piece.id);
      flownSeconds[id] = (flownSeconds[id] ?? 0) + piece.durationSeconds;
    }
    final adjustedLegs = const SegmentChain().resolve(
      withDiluentSwitchTime(
        [
          for (final segment in resolvedPlan.segments)
            segment.copyWith(
              durationSeconds:
                  flownSeconds[segment.id] ?? segment.durationSeconds,
            ),
        ],
        resolvedPlan,
        gasSwitchStopSeconds: config.gasSwitchStopSeconds,
      ),
    );
    // Each leg's RT as the runtime table prints it (#5038), found by where
    // the leg ends: a short stop after it can lower its minute (#5929), which
    // the authored legs alone do not show. The table is the edited plan's; a
    // leg it has no line for moves the runtime on by at least a minute, as a
    // line does.
    final tableMinutes =
        plan == null || identical(plan, ref.watch(divePlanNotifierProvider))
        ? {
            for (final line in scheduleLines(
              ref.watch(planOutcomeProvider).schedule,
            ))
              line.row.runtimeSeconds: line.runtimeMinutes,
          }
        : const <int, int>{};
    final printedMinutes = <String, int>{};
    var previousMinutes = 0;
    for (final leg in adjustedLegs) {
      previousMinutes =
          tableMinutes[leg.runtimeSeconds] ??
          printedRuntimeMinutes(
            previousMinutes: previousMinutes,
            runtimeSeconds: leg.runtimeSeconds,
            durationSeconds: leg.durationSeconds,
          );
      printedMinutes[leg.segment.id] = previousMinutes;
    }
    int runtimeMinutesFor(String segmentId) => printedMinutes[segmentId]!;
    // The setpoints each segment changes the loop to, in order (#6017):
    // where it crosses the switch depth, or sets its own. One leg can hold
    // two, as a descent leaving an override for the low setpoint and then
    // crossing the switch (#6021 review). A change on a diluent switch stop,
    // which has no row here, is named on the segment the stop leads into. The
    // walk is over the legs the engine flies, so a rate-split segment that
    // arrives at an ascent stage and holds there names it (#5923).
    final flownLegs = const SegmentChain().resolve(
      withDiluentSwitchTime(
        flownPieces,
        resolvedPlan,
        gasSwitchStopSeconds: config.gasSwitchStopSeconds,
      ),
    );
    final setpointChanges = <String, List<double>>{};
    for (final change in setpointChangesAlong(
      legSetpointPieces(resolvedPlan, flownLegs, config),
      cutDepths: setpointChangeDepthsFor(resolvedPlan, config),
    )) {
      final leg = change.leg;
      if (leg == null) continue;
      final id = rateSplitSegmentId(
        diluentSwitchSegmentId(flownLegs[leg].segment.id),
      );
      setpointChanges[id] = [...?setpointChanges[id], change.setpointBar];
    }
    // Each segment's stretch of run time, for the shared hover (#5540).
    final spans = <String, (int, int)>{
      for (final leg in adjustedLegs)
        leg.segment.id: (leg.startRuntimeSeconds, leg.runtimeSeconds),
    };
    // The way back before each segment that starts at a T, by that
    // segment's id, from its first generated leg to its last.
    final returnSpans = <String, PlanHoverRange>{};
    for (final leg in adjustedLegs) {
      final markerId = overheadReturnMarkerId(leg.segment, resolvedPlan.id);
      if (markerId == null) continue;
      final before = returnSpans[markerId];
      returnSpans[markerId] = (
        start: before?.start ?? leg.startRuntimeSeconds,
        end: leg.runtimeSeconds,
      );
    }
    // Every time the team is in each passage of an overhead plan, so a
    // segment also lights the way back and the exit through its passage.
    final passageSpans = !readOnly && overheadEditing(planState)
        ? ref.watch(planOutcomeProvider).overhead?.route.passageSpans ??
              const <int, List<PlanHoverRange>>{}
        : const <int, List<PlanHoverRange>>{};
    Widget hoverable(String segmentId, Widget Function(bool) tile) {
      final span = spans[segmentId];
      if (span == null) return tile(false);
      return PlanHoverTarget(
        start: span.$1,
        end: span.$2,
        related: planPassageMoments(passageSpans, span.$1, span.$2),
        builder: (_, hovered) => tile(hovered),
      );
    }

    final overhead = !readOnly && overheadEditing(planState);
    final entry = overhead ? planState.overhead!.route : RouteEntry.empty;
    final order = overheadSegmentOrder(planState);
    // The rows as dived: on an overhead plan the Ts reached lie between the
    // segments (issue #6156).
    final rows = entry.rows(order);
    final route = overhead
        ? resolveRouteEntry(entry, order)
        : const <String, ResolvedSegmentRoute>{};
    final stranded = entry.strandedSegments(order).toSet();
    // A way back carries the id of the segment it leads to.
    final blocked = {
      if (overhead)
        ...?ref
            .watch(planOutcomeProvider)
            .overhead
            ?.route
            .ignoredMarkers
            .map((marker) => marker.id),
    };
    final legIndex = {for (final (i, id) in order.indexed) id: i};

    int flownSecondsFor(PlanSegment segment) =>
        flownSeconds[segment.id] ?? segment.durationSeconds;
    // A rate-split descent from the surface that still holds at its target
    // is the quick plan's bottom: its time counts from the surface, descent
    // included (#5183), so it reads as the bottom rather than as a descent.
    bool holdsAtDepth(ResolvedLeg leg) =>
        leg.startDepth == 0 &&
        SegmentChain.holdsAfterDescent(leg, descentRate: config.descentRate);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header
            Row(
              children: [
                Icon(Icons.timeline, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    context.l10n.divePlanner_segmentList_title,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ),
                if (!readOnly)
                  IconButton(
                    icon: const Icon(Icons.add),
                    tooltip: context.l10n.divePlanner_segmentList_addSegment,
                    onPressed: () => _showAddSegmentDialog(context, ref),
                  ),
              ],
            ),
            const SizedBox(height: 8),

            if (readOnly)
              for (final (index, leg) in legs.indexed)
                KeyedSubtree(
                  key: ValueKey(leg.segment.id),
                  child: hoverable(
                    leg.segment.id,
                    (hovered) => SegmentTile(
                      leg: leg,
                      runtimeMinutes: runtimeMinutesFor(leg.segment.id),
                      flownSeconds: flownSecondsFor(leg.segment),
                      bottomWithDescent: holdsAtDepth(leg),
                      switchedGas:
                          index > 0 && legs[index - 1].tankId != leg.tankId,
                      setpointChange: setpointChanges[leg.segment.id],
                      units: units,
                      index: index,
                      selected: false,
                      hovered: hovered,
                    ),
                  ),
                )
            // A T can be left without a segment, and is edited here all the
            // same.
            else if (rows.isNotEmpty)
              ReorderableListView.builder(
                onReorderStart: AppHaptics.of(context).reorderLifted,
                onReorderEnd: AppHaptics.of(context).reorderDropped,

                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: rows.length,
                // The list's own handles sit at the middle of each item, which
                // is off the tile's handle once a way back sits over it.
                buildDefaultDragHandles: false,
                onReorderItem: (oldIndex, newIndex) => overhead
                    ? moveOverheadRow(context, ref, oldIndex, newIndex)
                    : ref
                          .read(divePlanNotifierProvider.notifier)
                          .reorderSegments(oldIndex, newIndex),
                itemBuilder: (context, index) {
                  final row = rows[index];
                  final (Key key, Widget item) = switch (row) {
                    JunctionRow(:final junction) => (
                      ValueKey('junction-${junction.id}'),
                      OverheadJunctionTile(
                        junction: junction,
                        closesLoop: rows
                            .take(index)
                            .any(
                              (r) =>
                                  r is JunctionRow &&
                                  r.junction.label == junction.label,
                            ),
                        index: index,
                      ),
                    ),
                    SegmentRow(:final segmentId) => (
                      ValueKey(segmentId),
                      _segmentRow(
                        context,
                        ref,
                        leg: legs[legIndex[segmentId]!],
                        // A gas switch is not a segment: it is this leg
                        // breathing a different tank than the one before it.
                        switchedGas:
                            legIndex[segmentId]! > 0 &&
                            legs[legIndex[segmentId]! - 1].tankId !=
                                legs[legIndex[segmentId]!].tankId,
                        setpointChange: setpointChanges[segmentId],
                        index: index,
                        units: units,
                        runtimeMinutes: runtimeMinutesFor(segmentId),
                        flownSeconds: flownSecondsFor(
                          legs[legIndex[segmentId]!].segment,
                        ),
                        bottomWithDescent: holdsAtDepth(
                          legs[legIndex[segmentId]!],
                        ),
                        hoverable: hoverable,
                        wayBack: switch ((
                          returnSpans[segmentId],
                          entry.segment(segmentId).startsAt,
                        )) {
                          (final span?, final label?) => OverheadReturnRow(
                            label: label,
                            span: span,
                            passageSpans: passageSpans,
                          ),
                          _ => null,
                        },
                        details: switch (route[segmentId]) {
                          final resolved? => OverheadSegmentDetails(
                            segmentId: segmentId,
                            route: entry.segment(segmentId),
                            resolved: resolved,
                            stranded: stranded.contains(segmentId),
                            blocked: blocked.contains(segmentId),
                          ),
                          null => null,
                        },
                      ),
                    ),
                  };
                  // The tile's own handle drags on every platform; a phone
                  // also drags on a long press, as the list's default did.
                  return _reorderOnLongPress
                      ? ReorderableDelayedDragStartListener(
                          key: key,
                          index: index,
                          child: item,
                        )
                      : KeyedSubtree(key: key, child: item);
                },
              ),
            if (!readOnly && planState.segments.isEmpty)
              _EmptyState(
                onAddSimplePlan: () => _showSimplePlanDialog(context, ref),
              ),
            // Where the next row goes: at the end, as the dive goes on.
            if (overhead && planState.segments.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: Spacing.s8),
                child: Wrap(
                  spacing: Spacing.s8,
                  runSpacing: Spacing.s4,
                  children: [
                    OutlinedButton.icon(
                      key: const Key('overheadAddSegment'),
                      onPressed: () => _showAddSegmentDialog(context, ref),
                      icon: const Icon(Icons.add),
                      label: Text(
                        context.l10n.divePlanner_segmentList_addSegment,
                      ),
                    ),
                    OutlinedButton.icon(
                      key: const Key('overheadAddJunction'),
                      onPressed: () => addOverheadJunction(context, ref),
                      icon: const Icon(Icons.call_split),
                      label: Text(context.l10n.plannerOverhead_t_add),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// A segment of the editor's list: its tile, on an overhead plan with the
  /// way back to where it starts over it.
  Widget _segmentRow(
    BuildContext context,
    WidgetRef ref, {
    required ResolvedLeg leg,
    required bool switchedGas,
    required List<double>? setpointChange,
    required int index,
    required UnitFormatter units,
    required int runtimeMinutes,
    required int flownSeconds,
    required bool bottomWithDescent,
    required Widget Function(String, Widget Function(bool)) hoverable,
    required Widget? wayBack,
    required Widget? details,
  }) {
    final segment = leg.segment;
    final tile = hoverable(
      segment.id,
      (hovered) => SegmentTile(
        hovered: hovered,
        leg: leg,
        runtimeMinutes: runtimeMinutes,
        flownSeconds: flownSeconds,
        bottomWithDescent: bottomWithDescent,
        switchedGas: switchedGas,
        setpointChange: setpointChange,
        units: units,
        index: index,
        details: details,
        selected: ref.watch(selectedSegmentIdProvider) == segment.id,
        onSelect: () =>
            ref.read(selectedSegmentIdProvider.notifier).state = segment.id,
        onEdit: () => _showEditSegmentDialog(context, ref, segment),
        onDelete: () => ref
            .read(divePlanNotifierProvider.notifier)
            .removeSegment(segment.id),
      ),
    );
    if (wayBack == null) return tile;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [wayBack, tile],
    );
  }

  /// The route around [segment], or around a new one at the end of the list,
  /// for the editor; null when [state] is no overhead plan.
  SegmentRouteContext? _routeContext(
    DivePlanState state,
    PlanSegment? segment, {
    required double descentRate,
    required double ascentRate,
  }) {
    if (!overheadEditing(state)) return null;
    final overhead = state.overhead!;
    // A new segment is worked out in place, as a level minute at the end.
    final candidate =
        segment ??
        PlanSegment(
          id: _newSegmentId,
          targetDepth: state.segments.lastOrNull?.targetDepth ?? 0,
          durationSeconds: 60,
          tankId: state.tanks.first.id,
          gasMix: state.tanks.first.gasMix,
          order: (state.segments.lastOrNull?.order ?? 0) + 1,
        );
    final segments = [...state.segments, if (segment == null) candidate];
    final order = [for (final s in segments) s.id];
    // Asked again on every key typed, and the same two or three times over.
    final known =
        <String?, ({double startDepth, ResolvedSegmentRoute resolved})>{};
    return SegmentRouteContext(
      route: overhead.route.segment(candidate.id),
      knownLabels: overhead.route.labelsBefore(segment?.id, order),
      at: (startsAt) => known.putIfAbsent(startsAt, () {
        final entry = overhead.route.withSegment(
          candidate.id,
          SegmentRoute(startsAt: startsAt),
        );
        final legs = _legsWithReturns(
          withOverheadSegments(
            divePlanFromState(
              state.copyWith(
                segments: segments,
                overhead: overhead.copyWith(entry: entry),
              ),
            ),
            descentRate: descentRate,
            ascentRate: ascentRate,
          ).segments,
        );
        return (
          startDepth: legs[candidate.id]?.startDepth ?? 0,
          resolved: resolveRouteEntry(entry, order)[candidate.id]!,
        );
      }),
    );
  }

  void _showAddSegmentDialog(BuildContext context, WidgetRef ref) {
    final planState = ref.read(divePlanNotifierProvider);
    // The rates the list's own durations and the profile fly a rate-split
    // leg at, so the editor names the same ones (#5424).
    final config = ref.read(resolvedPlanEngineConfigProvider);
    final startDepth = planState.segments.lastOrNull?.targetDepth ?? 0.0;

    final tanks = _breathableTanks(planState);
    showDialog(
      context: context,
      builder: (context) => SegmentEditor(
        startDepth: startDepth,
        descentRate: config.descentRate,
        ascentRate: config.ascentRate,
        availableTanks: tanks,
        tankLocked: _tankLocked(planState, tanks),
        routeContext: _routeContext(
          planState,
          null,
          descentRate: config.descentRate,
          ascentRate: config.ascentRate,
        ),
        onSave: (segment, route) => ref
            .read(divePlanNotifierProvider.notifier)
            .addSegment(segment, route: route),
      ),
    );
  }

  /// The tanks a segment may breathe: on a CCR plan the diluents only --
  /// bailout is never planned on, and the oxygen slot is never breathed as
  /// such -- every tank otherwise (#3220). A [segment] already overridden off
  /// the loop is the exception: it breathes a cylinder directly, so the
  /// editor offers them all rather than moving it onto a diluent on save
  /// (#3898). Falls back to the whole list should a CCR plan somehow hold no
  /// diluent, so the editor always has something to open on.
  static List<DiveTank> _breathableTanks(
    DivePlanState planState, {
    PlanSegment? segment,
  }) {
    if (planState.mode != PlanMode.ccr || (segment?.leavesCcrLoop ?? false)) {
      return planState.tanks;
    }
    final diluents = planState.tanks
        .where((t) => t.role == TankRole.diluent)
        .toList();
    return diluents.isEmpty ? planState.tanks : diluents;
  }

  /// With exactly one diluent on a CCR plan there is nothing to choose.
  static bool _tankLocked(DivePlanState planState, List<DiveTank> tanks) =>
      planState.mode == PlanMode.ccr && tanks.length == 1;

  void _showEditSegmentDialog(
    BuildContext context,
    WidgetRef ref,
    PlanSegment segment,
  ) {
    final planState = ref.read(divePlanNotifierProvider);
    final config = ref.read(resolvedPlanEngineConfigProvider);
    // The edit dialog needs the same resolved start depth the profile gives
    // this segment; the old code passed none, so editing showed 0 m. On an
    // overhead plan the route context says where it starts.
    final index = planState.segments.indexWhere((s) => s.id == segment.id);
    final startDepth = index > 0
        ? planState.segments[index - 1].targetDepth
        : 0.0;

    final tanks = _breathableTanks(planState, segment: segment);
    showDialog(
      context: context,
      builder: (context) => SegmentEditor(
        segment: segment,
        startDepth: startDepth,
        descentRate: config.descentRate,
        ascentRate: config.ascentRate,
        availableTanks: tanks,
        tankLocked: _tankLocked(planState, tanks),
        routeContext: _routeContext(
          planState,
          segment,
          descentRate: config.descentRate,
          ascentRate: config.ascentRate,
        ),
        onSave: (updated, route) => ref
            .read(divePlanNotifierProvider.notifier)
            .updateSegment(segment.id, updated, route: route),
      ),
    );
  }

  void _showSimplePlanDialog(BuildContext context, WidgetRef ref) {
    showDialog(
      context: context,
      builder: (context) => const SimplePlanDialog(),
    );
  }
}

class _EmptyState extends StatelessWidget {
  final VoidCallback onAddSimplePlan;

  const _EmptyState({required this.onAddSimplePlan});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.scuba_diving,
              size: 48,
              color: Theme.of(context).colorScheme.outline,
            ),
            const SizedBox(height: 16),
            Text(
              context.l10n.divePlanner_segmentList_emptyTitle,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              context.l10n.divePlanner_segmentList_emptyMessage,
              style: Theme.of(context).textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: onAddSimplePlan,
              icon: const Icon(Icons.add_chart),
              label: Text(context.l10n.divePlanner_segmentList_quickPlan),
            ),
          ],
        ),
      ),
    );
  }
}
