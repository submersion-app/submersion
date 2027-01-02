import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'package:submersion/core/constants/sort_options.dart';
import 'package:submersion/core/constants/sort_options_display.dart';
import 'package:submersion/core/icons/submersion_icons.dart';
import 'package:submersion/core/models/sort_state.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/utils/unit_formatter.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart';
import 'package:submersion/features/planner/domain/utils/plan_mode_grouping.dart';
import 'package:submersion/features/planner/domain/utils/plan_summary_sort.dart';
import 'package:submersion/features/planner/domain/utils/saved_plan_rows.dart';
import 'package:submersion/core/view_only/view_only_mode.dart';
import 'package:submersion/features/planner/presentation/plan_link_actions.dart';
import 'package:submersion/features/planner/presentation/plan_import_action.dart';
import 'package:submersion/features/planner/presentation/providers/plan_repository_providers.dart';
import 'package:submersion/features/planner/presentation/start_new_plan.dart';
import 'package:submersion/features/planner/presentation/widgets/saved_series_dive_lines.dart';
import 'package:submersion/features/settings/presentation/providers/settings_providers.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/selection/selectable_list_scope.dart';
import 'package:submersion/shared/selection/selection_controller.dart';
import 'package:submersion/shared/selection/selection_leading.dart';
import 'package:submersion/shared/selection/selection_state.dart';
import 'package:submersion/shared/widgets/sort_bottom_sheet.dart';
import 'package:submersion/features/settings/presentation/providers/list_arrangement_writes.dart';

/// The saved-plans list: every plan, grouped by [PlanMode] and sorted per
/// [divePlanSortProvider]. A saved series is one row, placed where its first
/// dive sorts, with a line for each dive (issue #3565).
///
/// Shared by the desktop detail pane (`PlanningSummaryWidget`'s "Saved
/// plans" section) and the phone-only full page reached from the hub's own
/// "Saved plans" row (issue #3551) — the row exists only because a phone has
/// no detail pane to show this content in; both surfaces are this same
/// widget, so they behave identically and share one sort state rather than
/// drifting apart.
///
/// With a [selection] its rows can be selected like the app's other lists
/// (issue #5874): a tap toggles a row while selecting, and on desktop a
/// Ctrl/Cmd-click starts a selection and a Shift-click extends it. The host
/// owns the controller, since it also renders the selection bar. A row's id
/// is its plan's, or its series' first dive's (see [savedPlanRowIds]).
class SavedPlansList extends ConsumerWidget {
  const SavedPlansList({super.key, this.selection});

  final SelectionController? selection;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Watched here, not in [_build]: that also runs from the selection's
    // ValueListenableBuilder, where this widget's ref may not watch.
    final plansAsync = ref.watch(divePlanSummariesProvider);
    final units = ref.watch(unitFormatterProvider);
    final sort = ref.watch(divePlanSortProvider);
    Widget list(SelectionState state) =>
        _build(context, ref, state, plansAsync, units, sort);

    final selection = this.selection;
    if (selection == null) return list(SelectionState.inactive);
    // After the frame: pruning changes the controller, which rebuilds the
    // host's bar, and that must not happen during this build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // The host disposes the controller with itself, which can happen in
      // the same frame.
      if (!context.mounted) return;
      selection.pruneToSettled(
        plansAsync,
        (plans) => collapseSeries(plans).map((row) => row.plan.id),
      );
    });
    return ValueListenableBuilder<SelectionState>(
      valueListenable: selection,
      builder: (context, state, _) => list(state),
    );
  }

  Widget _build(
    BuildContext context,
    WidgetRef ref,
    SelectionState state,
    AsyncValue<List<DivePlanSummary>> plansAsync,
    UnitFormatter units,
    SortState<DivePlanSortField> sort,
  ) {
    // "No saved plans yet" is a claim about the data, so it may only be made
    // once the query has actually answered; retained values win over a
    // reload, so a refresh keeps showing the plans instead of flickering
    // back through the placeholder.
    if (!plansAsync.hasValue) {
      return Card(
        child: ListTile(
          leading: Icon(
            plansAsync.hasError ? Icons.error_outline : Icons.hourglass_empty,
          ),
          title: Text(
            plansAsync.hasError
                ? context.l10n.common_label_error
                : context.l10n.common_label_loading,
          ),
        ),
      );
    }

    final plans = plansAsync.requireValue;
    if (plans.isEmpty) {
      return Card(
        child: Column(
          children: [
            ListTile(
              leading: const Icon(SubmersionIcons.divePlanner),
              title: Text(context.l10n.planning_summary_noPlans),
              subtitle: Text(context.l10n.planning_card_divePlanner_subtitle),
              // No saved plans yet: a fresh start, like the hub's Dive Planner
              // row (#5872).
              onTap: () => openNewDivePlan(context),
            ),
            if (offersLogbookChanges)
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: TextButton.icon(
                    icon: const Icon(Icons.file_open),
                    label: Text(context.l10n.plannerCanvas_share_import),
                    onPressed: () => pickAndImportSubplan(context, ref),
                  ),
                ),
              ),
          ],
        ),
      );
    }

    final rows = {
      for (final row in collapseSeries(sortPlanSummaries(plans, sort)))
        row.plan.id: row,
    };
    final groups = groupPlansByMode([for (final row in rows.values) row.plan]);

    void open(String id) => context.push('/planning/dive-planner/$id');
    final orderedIds = [
      for (final group in groups)
        for (final plan in group.plans) plan.id,
    ];

    /// A selection gesture on the row [id]; false when the tap was none.
    bool select(String id) {
      final selection = this.selection;
      if (selection == null) return false;
      if (SelectableListScope.isShiftPressed()) {
        selection.extendTo(id, orderedIds);
      } else if (SelectableListScope.isModifierPressed()) {
        selection.enterImplicit(id);
      } else if (state.isActive) {
        selection.toggle(id);
      } else {
        return false;
      }
      return true;
    }

    // Every tap target of a row selects that row before doing its own thing:
    // a series' dive line opens its dive, a link badge its logged dive.
    void tap(String id, {String? openId}) {
      if (!select(id)) open(openId ?? id);
    }

    // Pushed, so Back returns to the saved plans.
    void openInLog(String id, String diveId) {
      if (!select(id)) context.push('/dives/$diveId');
    }

    return Card(
      child: Column(
        children: [
          if (offersLogbookChanges)
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
                child: TextButton.icon(
                  icon: const Icon(Icons.file_open),
                  label: Text(context.l10n.plannerCanvas_share_import),
                  onPressed: () => pickAndImportSubplan(context, ref),
                ),
              ),
            ),
          for (final group in groups) ...[
            _ModeHeader(group.mode),
            for (final plan in group.plans) ...[
              SavedPlanTile(
                plan: plan,
                dives: rows[plan.id]!.dives,
                units: units,
                onTap: () => tap(plan.id),
                onOpenInLog: (diveId) => openInLog(plan.id, diveId),
                isSelectionMode: state.isActive,
                isChecked: state.checkedIds.contains(plan.id),
                onCheckChanged: (_) => selection?.toggle(plan.id),
              ),
              if (rows[plan.id]!.showsDives)
                SavedSeriesDiveLines(
                  row: rows[plan.id]!,
                  units: units,
                  // A dive line stands for its series' row when selecting.
                  onOpen: (diveId) => tap(plan.id, openId: diveId),
                  onOpenInLog: (diveId) => openInLog(plan.id, diveId),
                ),
            ],
          ],
        ],
      ),
    );
  }
}

/// The ids of the saved plans list's rows, in the order it shows them: a
/// plan's id, or for a series its first dive's. What select-all and the
/// selection bar of [SavedPlansList]'s host act on.
List<String> savedPlanRowIds(
  List<DivePlanSummary> plans,
  SortState<DivePlanSortField> sort,
) => [
  for (final group in groupPlansByMode([
    for (final row in collapseSeries(sortPlanSummaries(plans, sort))) row.plan,
  ]))
    for (final plan in group.plans) plan.id,
];

/// Opens the sort sheet [SavedPlansList] reads, from either of its callers'
/// own sort buttons (the desktop pane's label row and the phone page's app
/// bar action).
void openSavedPlansSortSheet(BuildContext context, WidgetRef ref) {
  final l10n = context.l10n;
  final sort = ref.read(divePlanSortProvider);
  showSortBottomSheet<DivePlanSortField>(
    context: context,
    title: l10n.planning_summary_savedPlans,
    currentField: sort.field,
    currentDirection: sort.direction,
    fields: DivePlanSortField.values,
    getFieldDisplayName: (field) => field.localizedName(l10n),
    getFieldIcon: (field) => field.icon,
    onSortChanged: (field, direction) {
      ref
          .read(settingsProvider.notifier)
          .setDivePlanSort(SortState(field: field, direction: direction));
    },
  );
}

/// Group header matching the hub's own section-label style.
class _ModeHeader extends StatelessWidget {
  const _ModeHeader(this.mode);

  final PlanMode mode;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Text(
        mode.name.toUpperCase(),
        style: theme.textTheme.labelSmall?.copyWith(
          color: theme.colorScheme.outline,
          letterSpacing: 0.6,
        ),
      ),
    );
  }
}

/// A saved plan's row: its name, depth, runtime and the dive it is linked to.
///
/// For a saved series (issue #3565) it is the whole series' row, given every
/// dive in [dives]: the dive count, the deepest dive and the total runtime.
/// Each dive's link is shown on its own line then, not here.
///
/// With [onOpenInLog], a plan's link badge opens its dive in the log, as the
/// series' dive lines and the saved plans sheet do.
class SavedPlanTile extends StatelessWidget {
  const SavedPlanTile({
    super.key,
    required this.plan,
    required this.units,
    required this.onTap,
    this.dives,
    this.onOpenInLog,
    this.isSelectionMode = false,
    this.isChecked = false,
    this.onCheckChanged,
  });

  final DivePlanSummary plan;

  /// The series' dives in order, when this row stands for a series.
  final List<DivePlanSummary>? dives;
  final UnitFormatter units;
  final VoidCallback onTap;
  final ValueChanged<String>? onOpenInLog;

  /// While selecting, the row carries a checkbox ahead of its icon.
  final bool isSelectionMode;
  final bool isChecked;
  final ValueChanged<bool>? onCheckChanged;

  @override
  Widget build(BuildContext context) {
    final row = SavedPlanRow(plan: plan, dives: dives ?? [plan]);
    final summary = savedPlanRowSubtitle(context, row, units);
    // A series shows each dive's link on that dive's line.
    final badge = row.showsDives
        ? null
        : planLinkBadge(context.l10n, plan, units);
    final open = onOpenInLog;
    final linkedDiveId = plan.linkedDiveId;
    final leading = SelectionLeading(
      isSelectionMode: isSelectionMode,
      isChecked: isChecked,
      onChanged: onCheckChanged,
      child: const Icon(SubmersionIcons.divePlan),
    );
    if (badge == null || open == null || linkedDiveId == null) {
      return ListTile(
        leading: leading,
        selected: isSelectionMode && isChecked,
        title: Text(plan.name),
        subtitle: Text(
          [summary, ?badge].where((part) => part.isNotEmpty).join(' · '),
        ),
        onTap: onTap,
      );
    }
    return ListTile(
      leading: leading,
      selected: isSelectionMode && isChecked,
      title: Text(plan.name),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (summary.isNotEmpty) Text(summary),
          PlanLinkBadge(label: badge, onOpen: () => open(linkedDiveId)),
        ],
      ),
      onTap: onTap,
    );
  }
}
