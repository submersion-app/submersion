import 'package:flutter/material.dart';
import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/theme/spacing.dart';

import 'package:submersion/features/planner/presentation/providers/plan_repository_providers.dart';
import 'package:submersion/features/planner/presentation/widgets/saved_plans_delete.dart';
import 'package:submersion/features/planner/presentation/widgets/saved_plans_list.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/selection/selectable_list_scope.dart';
import 'package:submersion/shared/selection/selection_app_bar.dart';
import 'package:submersion/shared/selection/selection_controller.dart';
import 'package:submersion/shared/selection/selection_state.dart';

/// What the Planning detail pane shows before a tool is picked.
///
/// The entity lists put a summary here rather than leaving the pane blank, and
/// Planning has something genuinely useful to fill it with: the full list of
/// saved plans, which the phone-only hub row of the same name opens as its
/// own page instead (issue #3551), since a phone has no detail pane for it.
///
/// Deliberately no tool shortcuts. In split view the tool list is permanently
/// visible in the master pane a few hundred pixels to the left, so repeating
/// it here would duplicate rather than add.
///
/// The saved plans are selected and deleted as in the app's other lists
/// (issue #5874): Ctrl/Cmd-click or Select items starts a selection, whose bar
/// takes the place of the section's label row and stays pinned at the top of
/// the pane while the list scrolls under it.
class PlanningSummaryWidget extends ConsumerStatefulWidget {
  const PlanningSummaryWidget({super.key});

  @override
  ConsumerState<PlanningSummaryWidget> createState() =>
      _PlanningSummaryWidgetState();
}

class _PlanningSummaryWidgetState extends ConsumerState<PlanningSummaryWidget> {
  final SelectionController _selection = SelectionController();

  @override
  void dispose() {
    _selection.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // `value` keeps the rows through a refresh, so select-all does too.
    final plans = ref.watch(divePlanSummariesProvider).value ?? const [];
    final rowIds = savedPlanRowIds(plans, ref.watch(divePlanSortProvider));

    return SelectableListScope(
      controller: _selection,
      selectableIds: rowIds,
      child: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.all(Spacing.s24),
            sliver: SliverList.list(
              children: [
                Text(
                  context.l10n.planning_appBar_title,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: Spacing.s4),
                Text(
                  context.l10n.planning_summary_prompt,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          ValueListenableBuilder<SelectionState>(
            valueListenable: _selection,
            builder: (context, selection, _) => selection.isActive
                // Pinned, so the count and Delete stay at the top of the
                // pane however far down a long list the diver has scrolled.
                ? PinnedHeaderSliver(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: Spacing.s24,
                      ),
                      child: SelectionAppBar(
                        controller: _selection,
                        selectableIds: rowIds,
                        actions: const [],
                        shell: SelectionBarShell.pane,
                        onDelete: () => confirmAndDeleteSavedPlans(
                          context,
                          _selection.value.checkedIds.toList(),
                        ),
                      ),
                    ),
                  )
                : SliverPadding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: Spacing.s24,
                    ),
                    sliver: SliverToBoxAdapter(
                      child: _labelRow(
                        context,
                        theme,
                        hasPlans: rowIds.isNotEmpty,
                      ),
                    ),
                  ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              Spacing.s24,
              Spacing.s8,
              Spacing.s24,
              Spacing.s24,
            ),
            sliver: SliverToBoxAdapter(
              child: SavedPlansList(selection: _selection),
            ),
          ),
        ],
      ),
    );
  }

  /// The section's label with its sort and Select items buttons.
  Widget _labelRow(
    BuildContext context,
    ThemeData theme, {
    required bool hasPlans,
  }) {
    return Row(
      children: [
        Expanded(
          child: Text(
            context.l10n.planning_summary_savedPlans.toUpperCase(),
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.outline,
              letterSpacing: 0.6,
            ),
          ),
        ),
        IconButton(
          icon: const Icon(Icons.sort, size: 20),
          tooltip: context.l10n.planning_plannedDives_sortTooltip,
          visualDensity: VisualDensity.compact,
          onPressed: () => openSavedPlansSortSheet(context, ref),
        ),
        // Nothing to select in an empty list.
        if (hasPlans)
          IconButton(
            key: const ValueKey('enter_selection'),
            icon: const Icon(Icons.checklist, size: 20),
            tooltip: context.l10n.common_selection_enterTooltip,
            visualDensity: VisualDensity.compact,
            onPressed: _selection.enterExplicit,
          ),
      ],
    );
  }
}
