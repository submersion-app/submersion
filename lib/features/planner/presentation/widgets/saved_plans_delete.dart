import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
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
/// Returns [BulkActionOutcome.cancelled] when the diver backs out, and
/// [BulkActionOutcome.failed] when a delete fails, after saying so; both
/// keep the selection they built.
Future<BulkActionOutcome> confirmAndDeleteSavedPlans(
  BuildContext context,
  WidgetRef ref,
  List<String> rowIds,
) async {
  if (rowIds.isEmpty) return BulkActionOutcome.cancelled;
  // Everything read before the first await, through the container, which
  // outlives the host: the planner reset must run even if it is gone.
  final container = ProviderScope.containerOf(context, listen: false);
  final plansRepository = container.read(divePlanRepositoryProvider);
  final seriesRepository = container.read(divePlanSeriesRepositoryProvider);
  final rowsById = {
    for (final row in collapseSeries(
      container.read(divePlanSummariesProvider).valueOrNull ?? const [],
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

  final deletedPlanIds = <String>{};
  final deletedSeriesIds = <String>{};
  try {
    for (final row in rows) {
      final seriesId = row.plan.seriesId;
      if (seriesId != null) {
        await seriesRepository.deleteSeries(seriesId);
        deletedSeriesIds.add(seriesId);
        deletedPlanIds.addAll(row.dives.map((dive) => dive.id));
      } else {
        await plansRepository.deletePlan(row.plan.id);
        deletedPlanIds.add(row.plan.id);
      }
    }
  } catch (error, stackTrace) {
    // What was deleted before the failure stays deleted, so the planner
    // must still let go of it.
    _forgetDeletedPlan(container, deletedPlanIds, deletedSeriesIds);
    LoggerService.forClass(SavedPlansList).error(
      'Failed to delete saved plans',
      error: error,
      stackTrace: stackTrace,
    );
    messenger.showSnackBar(SnackBar(content: Text(l10n.common_error_tryAgain)));
    return BulkActionOutcome.failed;
  }

  _forgetDeletedPlan(container, deletedPlanIds, deletedSeriesIds);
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
