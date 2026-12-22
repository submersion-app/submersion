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

/// The full saved-plans list as its own page: the phone-width counterpart of
/// the desktop detail pane's "Saved plans" section (issue #3551). A phone
/// has no detail pane to show that content in, so the hub's own row for it
/// opens this page instead; both render the same [SavedPlansList] and share
/// its sort state.
///
/// Plans are selected and deleted as in the app's other lists (issue #5874):
/// Select items in the app bar, then Delete in the selection bar's menu.
class PlannedDivesPage extends ConsumerStatefulWidget {
  const PlannedDivesPage({super.key});

  @override
  ConsumerState<PlannedDivesPage> createState() => _PlannedDivesPageState();
}

class _PlannedDivesPageState extends ConsumerState<PlannedDivesPage> {
  final SelectionController _selection = SelectionController();

  @override
  void dispose() {
    _selection.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    // `value` keeps the rows through a refresh, so select-all does too.
    final plans = ref.watch(divePlanSummariesProvider).value ?? const [];
    final rowIds = savedPlanRowIds(plans, ref.watch(divePlanSortProvider));

    return SelectableListScope(
      controller: _selection,
      selectableIds: rowIds,
      child: Scaffold(
        // Only the bar follows the selection; the list listens itself, so a
        // check does not rebuild every row from here.
        appBar: PreferredSize(
          preferredSize: const Size.fromHeight(kToolbarHeight),
          child: ValueListenableBuilder<SelectionState>(
            valueListenable: _selection,
            builder: (context, selection, _) => selection.isActive
                ? SelectionAppBar(
                    controller: _selection,
                    selectableIds: rowIds,
                    actions: const [],
                    shell: SelectionBarShell.appBar,
                    onDelete: () => confirmAndDeleteSavedPlans(
                      context,
                      _selection.value.checkedIds.toList(),
                    ),
                  )
                : AppBar(
                    title: Text(l10n.planning_summary_savedPlans),
                    actions: [
                      IconButton(
                        icon: const Icon(Icons.sort),
                        tooltip: l10n.planning_plannedDives_sortTooltip,
                        onPressed: () => openSavedPlansSortSheet(context, ref),
                      ),
                      // Nothing to select in an empty list.
                      if (rowIds.isNotEmpty)
                        IconButton(
                          key: const ValueKey('enter_selection'),
                          icon: const Icon(Icons.checklist),
                          tooltip: l10n.common_selection_enterTooltip,
                          onPressed: _selection.enterExplicit,
                        ),
                    ],
                  ),
          ),
        ),
        body: ListView(
          padding: const EdgeInsets.all(Spacing.s16),
          children: [SavedPlansList(selection: _selection)],
        ),
      ),
    );
  }
}
