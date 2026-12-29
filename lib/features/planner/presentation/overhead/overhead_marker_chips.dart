import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';
import 'package:submersion/core/theme/status_colors.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/dive_planner/domain/entities/plan_result.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart'
    show PlanMode;
import 'package:submersion/features/planner/domain/entities/overhead/plan_overhead.dart';
import 'package:submersion/features/planner/presentation/overhead/overhead_marker_editor.dart';
import 'package:submersion/features/planner/presentation/overhead/overhead_units.dart';
import 'package:submersion/features/planner/presentation/providers/plan_canvas_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_hover.dart';
import 'package:submersion/l10n/l10n_extension.dart';

/// Whether [state] plans an overhead dive the editor shows markers for.
bool overheadEditing(DivePlanState state) =>
    (state.overhead?.enabled ?? false) &&
    state.mission == null &&
    state.mode == PlanMode.oc;

/// The junction names used up to and including [segmentId], in order, for
/// "back to" and for joining a junction already passed. [except] is the
/// marker being edited: on its segment, only the junctions listed before it
/// count.
List<String> knownJunctionLabels(
  DivePlanState state,
  String segmentId, {
  String? except,
}) {
  final overhead = state.overhead;
  if (overhead == null) return const [];
  final labels = <String>[];
  for (final segment in state.segments) {
    for (final m in overhead.markers) {
      if (m.afterSegmentId != segment.id) continue;
      // The route reads one segment's markers in list order: on the
      // marker's own segment, a junction listed after it is not reached
      // yet. A new marker goes last, so it reaches them all.
      if (m.id == except) {
        if (segment.id == segmentId) break;
        continue;
      }
      if (m.kind == RouteMarkerKind.junction && !labels.contains(m.label)) {
        labels.add(m.label);
      }
    }
    if (segment.id == segmentId) break;
  }
  return labels;
}

/// Adds a marker after [segmentId] through the marker editor.
Future<void> addOverheadMarker(
  BuildContext context,
  WidgetRef ref,
  String segmentId,
) async {
  final state = ref.read(divePlanNotifierProvider);
  final known = knownJunctionLabels(state, segmentId);
  final edit = await showOverheadMarkerEditor(
    context,
    marker: RouteMarker(
      id: const Uuid().v4(),
      afterSegmentId: segmentId,
      kind: RouteMarkerKind.junction,
      label: '',
    ),
    knownLabels: known,
    units: OverheadUnits(ref.read(unitFormatterProvider)),
    isNew: true,
  );
  if (edit is MarkerSaved) {
    ref
        .read(divePlanNotifierProvider.notifier)
        .editOverhead((o) => o.copyWith(markers: [...o.markers, edit.marker]));
  }
}

/// Removes the diver's segment [segmentId]. A marker after it goes with it;
/// when that is a junction "back to" markers lead to, asks first, as
/// removing the junction from its chip does (issue #5534).
Future<void> removeOverheadSegment(
  BuildContext context,
  WidgetRef ref,
  String segmentId,
) async {
  final notifier = ref.read(divePlanNotifierProvider.notifier);
  final state = ref.read(divePlanNotifierProvider);
  final overhead = state.overhead;
  if (overhead == null || !overheadEditing(state)) {
    notifier.removeSegment(segmentId);
    return;
  }
  final segmentOrder = [for (final s in state.segments) s.id];
  final cut = overhead.markersCutOff([
    for (final m in overhead.markers)
      if (m.afterSegmentId != segmentId) m,
  ], segmentOrder: segmentOrder);
  if (cut.isEmpty) {
    notifier.removeSegment(segmentId);
    return;
  }
  // Named by the junction the returns lead to: the segment can hold more
  // than one, as a plan file can (issue #5534).
  final choice = await _askAboutCutOff(context, cut.first.label, cut.length);
  if (choice == null) return;
  notifier.removeSegment(
    segmentId,
    alsoRemoveMarkerIds: choice ? {for (final m in cut) m.id} : const {},
  );
}

/// Moves the diver's segment at [oldIndex] to [newIndex], as the list's
/// drag does. A marker moves with its segment; when that takes a junction
/// past a "back to" that leads to it, or a "back to" ahead of its junction,
/// asks first, as removing the junction does (issue #5534).
Future<void> reorderOverheadSegment(
  BuildContext context,
  WidgetRef ref,
  int oldIndex,
  int newIndex,
) async {
  final notifier = ref.read(divePlanNotifierProvider.notifier);
  final state = ref.read(divePlanNotifierProvider);
  final overhead = state.overhead;
  if (overhead == null || !overheadEditing(state)) {
    notifier.reorderSegments(oldIndex, newIndex);
    return;
  }
  final before = [for (final s in state.segments) s.id];
  final moved = [...before];
  final id = moved.removeAt(oldIndex);
  moved.insert(newIndex.clamp(0, moved.length), id);
  final cut = overhead.markersCutOff(
    overhead.markers,
    segmentOrder: before,
    afterSegmentOrder: moved,
  );
  if (cut.isEmpty) {
    notifier.reorderSegments(oldIndex, newIndex);
    return;
  }
  final choice = await _askAboutCutOff(context, cut.first.label, cut.length);
  if (choice == null || !context.mounted) return;
  // The answer was about the list as it stood: one that changed while the
  // question was open moves nothing, as the indices name other segments.
  final now = [
    for (final s in ref.read(divePlanNotifierProvider).segments) s.id,
  ];
  if (!listEquals(now, before)) return;
  notifier.reorderSegments(oldIndex, newIndex);
  if (choice) {
    final cutIds = {for (final m in cut) m.id};
    notifier.editOverhead(
      (o) => o.copyWith(
        markers: [
          for (final m in o.markers)
            if (!cutIds.contains(m.id)) m,
        ],
      ),
    );
  }
}

/// The markers after one of the diver's segments, as chips under it: "at
/// T1" or "back to T1". A marker the route cannot use is flagged. A "back
/// to" chip with a stretch in [returnSpans] (by marker id) stands for its
/// return in the shared hover (#5540), together with every other time the
/// team is in the passages it swims back through ([passageSpans]).
class OverheadMarkerChips extends ConsumerWidget {
  const OverheadMarkerChips({
    super.key,
    required this.segmentId,
    this.returnSpans = const {},
    this.passageSpans = const {},
  });

  final String segmentId;
  final Map<String, PlanHoverRange> returnSpans;
  final Map<int, List<PlanHoverRange>> passageSpans;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(divePlanNotifierProvider);
    if (!overheadEditing(state)) return const SizedBox.shrink();
    final markers = [
      for (final m in state.overhead!.markers)
        if (m.afterSegmentId == segmentId) m,
    ];
    if (markers.isEmpty) return const SizedBox.shrink();
    final ignored = {
      for (final m
          in ref.watch(planOutcomeProvider).overhead?.route.ignoredMarkers ??
              const <RouteMarker>[])
        m.id,
    };
    final l10n = context.l10n;
    final alert = StatusColors.of(context).alert;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Spacing.s48,
        0,
        Spacing.s8,
        Spacing.s4,
      ),
      child: Wrap(
        spacing: Spacing.s8,
        runSpacing: Spacing.s4,
        children: [
          for (final m in markers)
            _hoverable(
              returnSpans[m.id],
              (hovered) => Tooltip(
                message: ignored.contains(m.id)
                    ? l10n.plannerOverhead_marker_ignored
                    : '',
                child: ActionChip(
                  key: ValueKey('overheadMarker-${m.id}'),
                  backgroundColor: hovered
                      ? Theme.of(context).colorScheme.primaryContainer
                      : null,
                  avatar: Icon(
                    ignored.contains(m.id)
                        ? Icons.error_outline
                        : switch (m.kind) {
                            RouteMarkerKind.junction => Icons.call_split,
                            RouteMarkerKind.turnBack => Icons.u_turn_left,
                            RouteMarkerKind.bend => Icons.turn_right,
                          },
                    size: Spacing.s16,
                    color: ignored.contains(m.id) ? alert.accent : null,
                  ),
                  label: Text(switch (m.kind) {
                    RouteMarkerKind.junction =>
                      l10n.plannerOverhead_marker_junctionChip(m.label),
                    RouteMarkerKind.turnBack =>
                      l10n.plannerOverhead_marker_turnBackChip(m.label),
                    RouteMarkerKind.bend => switch (m.next.headingDeg) {
                      final heading? => l10n.plannerOverhead_marker_bendChip(
                        heading.round().toString(),
                      ),
                      null => l10n.plannerOverhead_marker_bend,
                    },
                  }),
                  onPressed: () => _edit(context, ref, m),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// [chip] in the shared hover for [span], or as it is without one.
  Widget _hoverable(PlanHoverRange? span, Widget Function(bool) chip) {
    if (span == null) return chip(false);
    return PlanHoverTarget(
      start: span.start,
      end: span.end,
      related: planPassageMoments(passageSpans, span.start, span.end),
      builder: (_, hovered) => chip(hovered),
    );
  }

  Future<void> _edit(
    BuildContext context,
    WidgetRef ref,
    RouteMarker marker,
  ) async {
    final state = ref.read(divePlanNotifierProvider);
    final edit = await showOverheadMarkerEditor(
      context,
      marker: marker,
      knownLabels: knownJunctionLabels(state, segmentId, except: marker.id),
      units: OverheadUnits(ref.read(unitFormatterProvider)),
      isNew: false,
    );
    if (edit == null) return;
    final segmentOrder = [for (final s in state.segments) s.id];
    PlanOverhead apply(PlanOverhead o) => switch (edit) {
      // A renamed junction takes its "back to" markers with it.
      MarkerSaved(:final marker) => o.withMarkerEdited(
        marker,
        segmentOrder: segmentOrder,
      ),
      MarkerRemoved() => o.copyWith(
        markers: [
          for (final m in o.markers)
            if (m.id != marker.id) m,
        ],
      ),
    };
    // A junction that goes away strands the "back to" markers that lead to
    // it: ask whether they go too.
    final before = state.overhead!;
    final cut = before.markersCutOff(
      apply(before).markers,
      segmentOrder: segmentOrder,
    );
    var removeCut = false;
    if (cut.isNotEmpty) {
      if (!context.mounted) return;
      final choice = await _askAboutCutOff(context, marker.label, cut.length);
      if (choice == null) return;
      removeCut = choice;
    }
    if (!context.mounted) return;
    // The plan as it is now: another edit may have landed meanwhile.
    ref.read(divePlanNotifierProvider.notifier).editOverhead((o) {
      final next = apply(o);
      if (!removeCut) return next;
      final cutIds = {
        for (final m in o.markersCutOff(
          next.markers,
          segmentOrder: segmentOrder,
        ))
          m.id,
      };
      return next.copyWith(
        markers: [
          for (final m in next.markers)
            if (!cutIds.contains(m.id)) m,
        ],
      );
    });
  }
}

/// Whether the [count] "back to" markers that lead to [label] go with
/// it (true) or stay, flagged as ignored (false); null cancels the edit.
Future<bool?> _askAboutCutOff(BuildContext context, String label, int count) {
  final l10n = context.l10n;
  return showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      key: const Key('overheadCutOffDialog'),
      title: Text(l10n.plannerOverhead_marker_dependentsTitle(label)),
      content: Text(l10n.plannerOverhead_marker_dependentsBody(count, label)),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: Text(
            MaterialLocalizations.of(dialogContext).cancelButtonLabel,
          ),
        ),
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(l10n.plannerOverhead_marker_dependentsKeep),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(l10n.plannerOverhead_marker_dependentsRemove),
        ),
      ],
    ),
  );
}
