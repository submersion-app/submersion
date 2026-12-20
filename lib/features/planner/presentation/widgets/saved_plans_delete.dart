import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/core/services/logger_service.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/planner/data/repositories/dive_plan_repository.dart';
import 'package:submersion/features/planner/data/repositories/dive_plan_series_repository.dart';
import 'package:submersion/features/planner/domain/entities/dive_plan.dart';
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
/// would otherwise delete only the series' first dive. A row whose series
/// membership changed while the confirmation was open deletes nothing, as
/// the confirmation no longer describes it.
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

  final deletedPlanIds = <String>{};
  final deletedSeriesIds = <String>{};
  try {
    // A sync may have changed a row while the dialog was open. Deleting it
    // then would remove what the diver did not confirm: one dive of the
    // series a plan joined, or a dive a series gained. Nothing is deleted;
    // the list shows the change and the diver can choose again.
    if (await _anyMembershipChanged(plansRepository, rows)) {
      LoggerService.forClass(
        SavedPlansList,
      ).warning('Saved plans changed before their delete; nothing deleted');
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.common_error_tryAgain)),
      );
      return BulkActionOutcome.failed;
    }
    for (final row in rows) {
      // Recorded before the await: both repositories remove the rows first
      // and write sync tombstones after, so a delete that throws may
      // already have removed them.
      final seriesId = row.plan.seriesId;
      if (seriesId != null) {
        deletedSeriesIds.add(seriesId);
        deletedPlanIds.addAll(row.dives.map((dive) => dive.id));
        await seriesRepository.deleteSeries(seriesId);
      } else {
        deletedPlanIds.add(row.plan.id);
        await plansRepository.deletePlan(row.plan.id);
      }
    }
  } catch (error, stackTrace) {
    // What was deleted before the failure stays deleted, and the row that
    // failed may be gone too, so the planner must still let go of them; but
    // only when gone, or its unsaved edits would be lost for nothing.
    await _forgetDeletedPlanIfGone(
      container,
      plansRepository,
      seriesRepository,
      deletedPlanIds,
      deletedSeriesIds,
    );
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

/// Whether any of [rows] no longer has the dives it showed: a single plan
/// now in a series, or a series whose dives are not the ones listed. A row
/// already gone counts as unchanged, since deleting it again does nothing.
///
/// Read as summaries, from the plans' own columns: no plan is decoded, so a
/// dive that cannot be opened does not keep its series from being deleted,
/// and a large selection costs a few reads rather than one per row.
Future<bool> _anyMembershipChanged(
  DivePlanRepository plansRepository,
  List<SavedPlanRow> rows,
) async {
  final shownIds = [
    for (final row in rows)
      for (final dive in row.dives) dive.id,
  ];
  // Each read also returns every plan now in the chunk's series. A chunk
  // binds its ids twice, so it stays well under SQLite's oldest variable
  // limit (999).
  final current = <String, DivePlanSummary>{};
  for (var i = 0; i < shownIds.length; i += _membershipChunk) {
    final end = math.min(i + _membershipChunk, shownIds.length);
    for (final plan in await plansRepository.getAllPlanSummaries(
      ids: shownIds.sublist(i, end),
    )) {
      current[plan.id] = plan;
    }
  }
  final membersOf = <String, Set<String>>{};
  for (final plan in current.values) {
    if (plan.seriesId case final id?) {
      membersOf.putIfAbsent(id, () => {}).add(plan.id);
    }
  }
  for (final row in rows) {
    final seriesId = row.plan.seriesId;
    if (seriesId == null) {
      if (current[row.plan.id]?.seriesId != null) return true;
      continue;
    }
    final shown = {for (final dive in row.dives) dive.id};
    final now = membersOf[seriesId];
    if (now == null) {
      // The series is gone. Its dives must have gone with it: one still
      // saved elsewhere would survive a delete the diver confirmed.
      if (shown.any(current.containsKey)) return true;
      continue;
    }
    if (now.length != shown.length || !now.containsAll(shown)) return true;
  }
  return false;
}

/// Plan ids per membership read; see [_anyMembershipChanged].
const _membershipChunk = 400;

/// [_forgetDeletedPlan] after a failed delete: the planner lets go of the
/// plan or series it holds only once it is really gone. When that cannot be
/// read either, it lets go anyway, as a deleted plan saved back is worse.
Future<void> _forgetDeletedPlanIfGone(
  ProviderContainer container,
  DivePlanRepository plansRepository,
  DivePlanSeriesRepository seriesRepository,
  Set<String> planIds,
  Set<String> seriesIds,
) async {
  final heldPlanId = container.read(divePlanNotifierProvider).id;
  final heldSeriesId = container.read(planSeriesNotifierProvider).id;
  final planTargeted = planIds.contains(heldPlanId);
  final seriesTargeted =
      heldSeriesId != null && seriesIds.contains(heldSeriesId);
  if (!planTargeted && !seriesTargeted) return;
  try {
    final planSaved =
        !planTargeted || await plansRepository.getPlan(heldPlanId) != null;
    final seriesSaved =
        heldSeriesId == null ||
        !seriesTargeted ||
        await seriesRepository.getSeries(heldSeriesId) != null;
    if (planSaved && seriesSaved) return;
  } catch (error, stackTrace) {
    LoggerService.forClass(SavedPlansList).error(
      'Could not tell whether the held plan was deleted',
      error: error,
      stackTrace: stackTrace,
    );
  }
  _forgetDeletedPlan(container, planIds, seriesIds);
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
