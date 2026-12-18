import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/planner/domain/utils/saved_plan_rows.dart';
import 'package:submersion/features/planner/presentation/providers/plan_repository_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_series_providers.dart';
import 'package:submersion/features/planner/presentation/providers/plan_series_store.dart';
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
/// Returns [BulkActionOutcome.cancelled] when the diver backs out, which
/// keeps the selection they built.
Future<BulkActionOutcome> confirmAndDeleteSavedPlans(
  BuildContext context,
  WidgetRef ref,
  List<String> rowIds,
) async {
  if (rowIds.isEmpty) return BulkActionOutcome.cancelled;
  // Read before the dialog's await, so no ref is used across the gap.
  final plansRepository = ref.read(divePlanRepositoryProvider);
  final seriesRepository = ref.read(divePlanSeriesRepositoryProvider);
  final rowsById = {
    for (final row in collapseSeries(
      ref.read(divePlanSummariesProvider).valueOrNull ?? const [],
    ))
      row.plan.id: row,
  };
  final messenger = ScaffoldMessenger.of(context);

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(dialogContext.l10n.common_bulkDelete_title(rowIds.length)),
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
  if (confirmed != true || !context.mounted) {
    return BulkActionOutcome.cancelled;
  }
  final snackbarText = context.l10n.common_bulkDelete_snackbar(rowIds.length);

  final deletedPlanIds = <String>{};
  final deletedSeriesIds = <String>{};
  for (final id in rowIds) {
    final row = rowsById[id];
    final seriesId = row?.plan.seriesId;
    if (seriesId != null) {
      await seriesRepository.deleteSeries(seriesId);
      deletedSeriesIds.add(seriesId);
      deletedPlanIds.addAll(row!.dives.map((dive) => dive.id));
    } else {
      await plansRepository.deletePlan(id);
      deletedPlanIds.add(id);
    }
  }

  if (context.mounted) {
    _forgetDeletedPlan(ref, deletedPlanIds, deletedSeriesIds);
  }
  messenger.showSnackBar(SnackBar(content: Text(snackbarText)));
  return BulkActionOutcome.completed;
}

/// Starts the planner over when the plan or series it holds was just
/// deleted, so Save cannot write the deleted plan back.
void _forgetDeletedPlan(
  WidgetRef ref,
  Set<String> planIds,
  Set<String> seriesIds,
) {
  final heldPlanId = ref.read(divePlanNotifierProvider).id;
  final heldSeriesId = ref.read(planSeriesNotifierProvider).id;
  if (planIds.contains(heldPlanId) || seriesIds.contains(heldSeriesId)) {
    ref.read(divePlanNotifierProvider.notifier).newPlan();
  }
}
