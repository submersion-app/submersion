import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/planner/data/repositories/dive_plan_series_repository.dart';
import 'package:submersion/features/planner/domain/utils/saved_plan_rows.dart';
import 'package:submersion/features/planner/presentation/providers/plan_repository_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_series_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_series_store.dart';
import 'package:submersion/features/planner/presentation/widgets/saved_plans_list.dart';
import 'package:submersion/l10n/l10n_extension.dart';
import 'package:submersion/shared/selection/bulk_action.dart';

/// Asks, then deletes the saved-plan rows [rowIds] of the saved plans list
/// (issue #5874).
///
/// A row id is the id of its plan, or of a series' first dive; a series row
/// deletes the whole series, as the trash button of the planner's saved plans
/// sheet does. When the planner holds a plan that is deleted, it starts over
/// on a blank plan, so the deleted plan cannot be saved back by accident.
///
/// Rows are resolved from the list as it is when Delete is chosen. A row no
/// longer in it is skipped rather than guessed at: a series id unknown here
/// would otherwise delete only the series' first dive.
///
/// The confirmed rows are deleted together or not at all, each checked in
/// the same transaction as its delete: when a row's series membership no
/// longer matches what was confirmed, nothing is deleted, as the
/// confirmation no longer describes it.
///
/// Returns [BulkActionOutcome.cancelled] when the diver backs out, and
/// [BulkActionOutcome.failed] when the delete fails, after saying so; both
/// keep the selection they built, and after a failure nothing was deleted.
Future<BulkActionOutcome> confirmAndDeleteSavedPlans(
  BuildContext context,
  List<String> rowIds,
) async {
  if (rowIds.isEmpty) return BulkActionOutcome.cancelled;
  // Everything read before the first await, through the container, which
  // outlives the host: the planner reset must run even if it is gone.
  final container = ProviderScope.containerOf(context, listen: false);
  final seriesRepository = container.read(divePlanSeriesRepositoryProvider);
  final rowsById = {
    for (final row in collapseSeries(
      // `value`, not `valueOrNull`: during a refresh it keeps the rows the
      // list shows, where `valueOrNull` would turn the selection into a
      // silent no-op.
      container.read(divePlanSummariesProvider).value ?? const [],
    ))
      row.plan.id: row,
  };
  final rows = [for (final id in rowIds) ?rowsById[id]];
  if (rows.isEmpty) return BulkActionOutcome.cancelled;
  final messenger = ScaffoldMessenger.of(context);
  final l10n = context.l10n;

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(dialogContext.l10n.common_bulkDelete_title(rows.length)),
      content: Text(dialogContext.l10n.common_bulkDelete_body),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(dialogContext.l10n.common_action_cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(dialogContext).colorScheme.error,
          ),
          child: Text(dialogContext.l10n.common_action_delete),
        ),
      ],
    ),
  );
  if (confirmed != true) return BulkActionOutcome.cancelled;

  final series = <String, Set<String>>{
    for (final row in rows)
      ?row.plan.seriesId: {for (final dive in row.dives) dive.id},
  };
  final plans = {
    for (final row in rows)
      if (row.plan.seriesId == null) row.plan.id,
  };
  try {
    await seriesRepository.deleteConfirmedRows(series: series, plans: plans);
  } on SavedPlansChangedException {
    // A sync changed a row after it was shown: a plan joined a series, or a
    // series gained or lost a dive. Deleting it would remove what the diver
    // did not confirm, so nothing is; the list shows the change.
    LoggerService.forClass(
      SavedPlansList,
    ).warning('Saved plans changed before their delete; nothing deleted');
    messenger.showSnackBar(
      SnackBar(content: Text(l10n.planning_summary_deleteChanged)),
    );
    return BulkActionOutcome.failed;
  } catch (error, stackTrace) {
    // The delete is one transaction, so a failure rolled all of it back:
    // the planner keeps what it holds, unsaved edits included.
    LoggerService.forClass(SavedPlansList).error(
      'Failed to delete saved plans',
      error: error,
      stackTrace: stackTrace,
    );
    messenger.showSnackBar(SnackBar(content: Text(l10n.common_error_tryAgain)));
    return BulkActionOutcome.failed;
  }

  _forgetDeletedPlan(container, {
    for (final row in rows)
      for (final dive in row.dives) dive.id,
  }, series.keys.toSet());
  messenger.showSnackBar(
    SnackBar(content: Text(l10n.common_bulkDelete_snackbar(rows.length))),
  );
  return BulkActionOutcome.completed;
}

/// Starts the planner over when the plan or series it holds was just
/// deleted, so Save cannot write the deleted plan back.
void _forgetDeletedPlan(
  ProviderContainer container,
  Set<String> planIds,
  Set<String> seriesIds,
) {
  final heldPlanId = container.read(divePlanNotifierProvider).id;
  final heldSeriesId = container.read(planSeriesNotifierProvider).id;
  if (planIds.contains(heldPlanId) || seriesIds.contains(heldSeriesId)) {
    container.read(divePlanNotifierProvider.notifier).newPlan();
  }
}
