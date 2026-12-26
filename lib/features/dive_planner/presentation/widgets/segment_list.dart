import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:submersion/core/constants/gas_mix_display.dart';
import 'package:submersion/core/constants/enums.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_log/domain/entities/dive.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_result.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_segment.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/dive_planner/presentation/widgets/segment_editor.dart';
import 'package:submersion/features/dive_planner/presentation/widgets/simple_plan_dialog.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    show PlanMode;
import 'package:submersion/features/planner/domain/entities/segment_phase.dart';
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
import 'package:submersion/features/planner/presentation/overhead/overhead_marker_chips.dart';
import 'package:submersion/features/planner/presentation/providers/plan_hover.dart';
import 'package:submersion/features/planner/presentation/widgets/setpoint_label.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart'
    show
        planEngineConfigProvider,
        planOutcomeProvider,
        resolvedPlanEngineConfigProvider;
import 'package:submersion/l10n/arb/app_localizations.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/haptics/app_haptics.dart';

/// Room the segment title leaves on its right for the edit and delete
/// buttons that float over the tile.
const double _titleInset = 64;

/// The same room with the overhead plan's add-marker button beside them.
const double _titleInsetWithMarker = 92;

/// Whether a long press anywhere on a segment starts a reorder: on the
/// platforms where Flutter's own reorderable list does so.
bool get _reorderOnLongPress => switch (defaultTargetPlatform) {
  TargetPlatform.android ||
  TargetPlatform.iOS ||
  TargetPlatform.fuchsia => true,
  _ => false,
};

/// The plan's legs by segment id, chained with the side-passage returns an
/// overhead plan swims between the diver's segments, so a segment after a
/// "back to" starts at that junction's depth rather than where the segment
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
    // A segment after a "back to" starts at that junction's depth: its start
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
    // Each "back to" marker's return, from its first generated leg to its
    // last, so its chip joins the shared hover too.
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
                    (hovered) => _SegmentTile(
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
            else if (planState.segments.isEmpty)
              _EmptyState(
                onAddSimplePlan: () => _showSimplePlanDialog(context, ref),
              )
            else
              ReorderableListView.builder(
                onReorderStart: AppHaptics.of(context).reorderLifted,
                onReorderEnd: AppHaptics.of(context).reorderDropped,

                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: planState.segments.length,
                // The list's own handles sit at the middle of each item, which
                // is off the tile's handle once marker chips sit under it.
                buildDefaultDragHandles: false,
                // A junction moved past a "back to" that leads to it is
                // asked about first, as removing it is (issue #5534).
                onReorderItem: (oldIndex, newIndex) =>
                    reorderOverheadSegment(context, ref, oldIndex, newIndex),
                itemBuilder: (context, index) {
                  final leg = legs[index];
                  final segment = leg.segment;
                  // Overhead plans carry route markers between segments
                  // (issue #5534): at most one after each.
                  final overhead = overheadEditing(planState);
                  final canAddMarker =
                      overhead &&
                      !planState.overhead!.markers.any(
                        (m) => m.afterSegmentId == segment.id,
                      );
                  final tile = hoverable(
                    segment.id,
                    (hovered) => _SegmentTile(
                      hovered: hovered,
                      leg: leg,
                      runtimeMinutes: runtimeMinutesFor(segment.id),
                      flownSeconds: flownSecondsFor(segment),
                      bottomWithDescent: holdsAtDepth(leg),
                      // A gas switch is not a segment: it is this leg
                      // breathing a different tank than the one before it.
                      switchedGas:
                          index > 0 && legs[index - 1].tankId != leg.tankId,
                      setpointChange: setpointChanges[segment.id],
                      units: units,
                      index: index,
                      selected:
                          ref.watch(selectedSegmentIdProvider) == segment.id,
                      onSelect: () =>
                          ref.read(selectedSegmentIdProvider.notifier).state =
                              segment.id,
                      onEdit: () =>
                          _showEditSegmentDialog(context, ref, segment),
                      // A junction on it may strand "back to" markers:
                      // asked first, as its chip asks (issue #5534).
                      onDelete: () =>
                          removeOverheadSegment(context, ref, segment.id),
                      onAddMarker: canAddMarker
                          ? () => addOverheadMarker(context, ref, segment.id)
                          : null,
                    ),
                  );
                  final item = Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      tile,
                      if (overhead)
                        OverheadMarkerChips(
                          segmentId: segment.id,
                          returnSpans: returnSpans,
                          passageSpans: passageSpans,
                        ),
                    ],
                  );
                  // The tile's own handle drags on every platform; a phone
                  // also drags on a long press, as the list's default did.
                  return _reorderOnLongPress
                      ? ReorderableDelayedDragStartListener(
                          key: ValueKey(segment.id),
                          index: index,
                          child: item,
                        )
                      : KeyedSubtree(key: ValueKey(segment.id), child: item);
                },
              ),
          ],
        ),
      ),
    );
  }

  void _showAddSegmentDialog(BuildContext context, WidgetRef ref) {
    final planState = ref.read(divePlanNotifierProvider);
    // The rates the list's own durations and the profile fly a rate-split
    // leg at, so the editor names the same ones (#5424).
    final config = ref.read(resolvedPlanEngineConfigProvider);
    // A new segment follows whatever the planner generated after the last
    // one: after a "back to" it starts at that junction (issue #5534).
    final last = planState.segments.lastOrNull;
    final returns = last == null
        ? null
        : overheadRouteFor(
            divePlanFromState(planState),
            descentRate: config.descentRate,
            ascentRate: config.ascentRate,
          )?.generatedAfter[last.id];
    final startDepth =
        returns?.lastOrNull?.targetDepth ?? last?.targetDepth ?? 0.0;

    final tanks = _breathableTanks(planState);
    showDialog(
      context: context,
      builder: (context) => SegmentEditor(
        startDepth: startDepth,
        descentRate: config.descentRate,
        ascentRate: config.ascentRate,
        availableTanks: tanks,
        tankLocked: _tankLocked(planState, tanks),
        onSave: (segment) {
          ref.read(divePlanNotifierProvider.notifier).addSegment(segment);
        },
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
    // overhead plan that follows the returns as well: a segment after a
    // "back to" starts at its junction (issue #5534).
    final index = planState.segments.indexWhere((s) => s.id == segment.id);
    final startDepth =
        _legsWithReturns(
          withOverheadSegments(
            divePlanFromState(planState),
            descentRate: config.descentRate,
            ascentRate: config.ascentRate,
          ).segments,
        )[segment.id]?.startDepth ??
        (index > 0 ? planState.segments[index - 1].targetDepth : 0.0);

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
        onSave: (updated) {
          ref
              .read(divePlanNotifierProvider.notifier)
              .updateSegment(segment.id, updated);
        },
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

class _SegmentTile extends StatelessWidget {
  final ResolvedLeg leg;

  /// Elapsed dive time at the end of this leg in the whole minutes the
  /// runtime table prints, taken from a second chain that also carries the
  /// configured gas-switch stop time (#3263), so this matches the computed
  /// deco schedule's RT column even when [leg]'s own runtimeSeconds, resolved
  /// from the plain authored segments, does not.
  final int runtimeMinutes;

  /// How long the segment is flown: its own time, or the travel when a
  /// rate-split leg's travel outlasts it (#5183).
  final int flownSeconds;

  /// Whether [leg] is a descent that holds at its target for the rest of
  /// its time, read as the bottom with the descent included (#5183).
  final bool bottomWithDescent;
  final bool switchedGas;

  /// The setpoints the loop changes to on this leg, in order (#6017), null
  /// when it keeps the one before.
  final List<double>? setpointChange;
  final UnitFormatter units;
  final int index;
  final bool selected;

  /// Whether another view points at this segment's run time (#5540).
  final bool hovered;

  /// All three null show the segment read-only: no selecting, editing,
  /// deleting or dragging.
  final VoidCallback? onSelect;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  /// Adds a route marker after this segment on an overhead plan; null hides
  /// the action.
  final VoidCallback? onAddMarker;

  const _SegmentTile({
    required this.leg,
    required this.runtimeMinutes,
    required this.flownSeconds,
    this.bottomWithDescent = false,
    required this.switchedGas,
    this.setpointChange,
    required this.units,
    required this.index,
    required this.selected,
    this.hovered = false,
    this.onSelect,
    this.onEdit,
    this.onDelete,
    this.onAddMarker,
  });

  bool get _readOnly => onEdit == null;

  PlanSegment get segment => leg.segment;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    // Edit/delete are pinned to the tile's top-right corner with a Positioned
    // overlay rather than laid out inside ListTile's title: ListTile centers
    // a custom title widget as one block, so a Row placed there drifted away
    // from the corner instead of landing flush against it. The overlay's
    // right inset matches contentPadding's, so the buttons align with the
    // trailing drag handle below them. The description reserves the same
    // width so it wraps around the buttons instead of under them.
    const compactButton = BoxConstraints.tightFor(width: 28, height: 28);
    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (onAddMarker != null)
          IconButton(
            key: Key('overheadAddMarker-${segment.id}'),
            icon: const Icon(Icons.add_location_alt_outlined, size: 16),
            padding: EdgeInsets.zero,
            constraints: compactButton,
            visualDensity: VisualDensity.compact,
            tooltip: context.l10n.plannerOverhead_marker_add,
            onPressed: onAddMarker,
          ),
        IconButton(
          icon: const Icon(Icons.edit, size: 16),
          padding: EdgeInsets.zero,
          constraints: compactButton,
          visualDensity: VisualDensity.compact,
          tooltip: context.l10n.divePlanner_segmentList_editSegment,
          onPressed: onEdit,
        ),
        IconButton(
          icon: const Icon(Icons.delete, size: 16),
          padding: EdgeInsets.zero,
          constraints: compactButton,
          visualDensity: VisualDensity.compact,
          tooltip: context.l10n.divePlanner_segmentList_deleteSegment,
          onPressed: onDelete,
        ),
      ],
    );

    return Stack(
      children: [
        ListTile(
          contentPadding: const EdgeInsets.only(left: 12, right: 8),
          horizontalTitleGap: 10,
          selected: selected,
          selectedTileColor: theme.colorScheme.primaryContainer.withValues(
            alpha: 0.35,
          ),
          tileColor: hovered ? planHoverFill(theme) : null,
          onTap: onSelect,
          leading: _SegmentIcon(
            phase: bottomWithDescent ? SegmentPhase.level : leg.phase,
          ),
          trailing: _readOnly
              ? null
              : ReorderableDragStartListener(
                  index: index,
                  child: const Icon(Icons.drag_handle, size: 18),
                ),
          title: Padding(
            padding: EdgeInsets.only(
              right: _readOnly
                  ? 0
                  : (onAddMarker != null ? _titleInsetWithMarker : _titleInset),
            ),
            child: Text(
              _formatDescription(context.l10n),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          subtitle: Text(
            _formatSubtitle(context.l10n),
            style: theme.textTheme.bodySmall,
          ),
        ),
        if (!_readOnly) Positioned(top: 6, right: 8, child: actions),
      ],
    );
  }

  /// Duration, runtime and gas.
  ///
  /// Runtime is the slate's RT column: elapsed dive time at the end of this
  /// leg, so the diver can read off when they leave each depth without adding
  /// the durations up in their head, printed as the runtime table prints it
  /// (#5038).
  String _formatSubtitle(AppLocalizations l10n) {
    final rt = '${l10n.plannerCanvas_table_runtime} $runtimeMinutes\u2032';
    final gas = switchedGas
        ? l10n.divePlanner_segmentList_gasSwitch(
            segment.gasMix.localizedName(l10n),
          )
        : segment.gasMix.localizedName(l10n);
    final duration = segment
        .copyWith(durationSeconds: flownSeconds)
        .durationFormatted;
    final setpoint = [
      for (final bar in setpointChange ?? const <double>[])
        ' • ${l10n.divePlanner_segmentList_setpointChange(formatSetpoint(bar))}',
    ].join();
    return '$duration • $rt • $gas$setpoint';
  }

  /// Format the leg description with proper unit settings.
  ///
  /// Four cases, from the derived phase, where there used to be six from a
  /// declared type. A flat leg reads as the bottom or as a stop depending on
  /// where it sits in the profile, which is the chain's call.
  String _formatDescription(AppLocalizations l10n) {
    final startDepth = units.formatDepth(leg.startDepth);
    final endDepth = units.formatDepth(leg.endDepth);
    final durationMin = leg.durationSeconds ~/ 60;

    if (bottomWithDescent) {
      return l10n.divePlanner_segmentList_bottomWithDescent(
        endDepth,
        durationMin,
      );
    }
    return switch (leg.phase) {
      SegmentPhase.descent => l10n.divePlanner_segmentList_descent(
        startDepth,
        endDepth,
      ),
      SegmentPhase.level => l10n.divePlanner_segmentList_bottom(
        endDepth,
        durationMin,
      ),
      SegmentPhase.ascent => l10n.divePlanner_segmentList_ascent(
        startDepth,
        endDepth,
      ),
      SegmentPhase.stop => l10n.divePlanner_segmentList_deco(
        endDepth,
        durationMin,
      ),
    };
  }
}

class _SegmentIcon extends StatelessWidget {
  final SegmentPhase phase;

  const _SegmentIcon({required this.phase});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final (IconData icon, Color color) = switch (phase) {
      SegmentPhase.descent => (Icons.arrow_downward, Colors.blue),
      SegmentPhase.level => (Icons.horizontal_rule, theme.colorScheme.primary),
      SegmentPhase.ascent => (Icons.arrow_upward, Colors.green),
      SegmentPhase.stop => (Icons.stop_circle, Colors.orange),
    };

    return CircleAvatar(
      backgroundColor: color.withValues(alpha: 0.2),
      child: Icon(icon, color: color, size: 20),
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
