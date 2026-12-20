import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/planner/presentation/planner_navigation.dart';
import 'package:submersion/features/planner/presentation/providers/plan_log_state.dart';
import 'package:submersion/features/planner/presentation/providers/plan_log_update.dart';
import 'package:submersion/features/planner/presentation/providers/plan_series_providers.dart';

/// Reads a provider: `ref.read` of a widget or `read` of a container.
typedef ProviderReader = T Function<T>(ProviderListenable<T> provider);

/// Starts a new, blank plan in the planner, unless the plan it holds has
/// unsaved changes, which stays so no work is lost (issue #5872).
///
/// For the entry points that mean "plan a dive" rather than "open this
/// plan": the Planning hub's Dive Planner row, its nav shortcut and the
/// dashboard's Dive Planner button. A saved plan is reopened from the saved
/// plans list instead. Flows that load a plan themselves before opening the
/// planner (the deco calculator, the dive lab, replanning a dive) must not
/// call this.
///
/// Returns whether a new plan was started.
bool startNewPlanUnlessUnsaved(ProviderReader read) {
  if (holdsUnsavedPlan(read)) return false;
  read(divePlanNotifierProvider.notifier).newPlan();
  return true;
}

/// Whether the planner holds work that exists nowhere else, which a fresh
/// start must not throw away (issue #5872):
///
/// - anything in the series changed since it was saved or opened
///   ([planSeriesDirtyProvider]), the same test the Save button and the
///   leave prompt use, so an edited dive of a series keeps the whole series;
/// - or a plan with segments that was never saved, as a plan or as a series.
///   A hand-off (the dive lab, a replan of a logged dive, What if) loads its
///   plan clean, yet it is stored nowhere until the diver saves it;
/// - or log entries of dives removed from the series that "Update planned
///   dives" has not offered to delete yet ([removedLinkedDiveIdsProvider]).
///   They are held only in memory, so a saved, unchanged series can still
///   carry them, and a new plan would drop the offer. Only while an entry
///   is still owed it ([removedEntriesPendingProvider]): one dived or
///   deleted since is never offered, so its id is never forgotten either;
/// - or a planned-dives update still writing
///   ([plannedDivesUpdatesInFlightProvider]), which saves the plan the
///   editor holds once it is done.
///
/// A blank plan holds nothing to lose.
bool holdsUnsavedPlan(ProviderReader read) {
  if (read(planSeriesDirtyProvider)) return true;
  if (read(plannedDivesUpdatesInFlightProvider) > 0) return true;
  if (read(removedLinkedDiveIdsProvider).isNotEmpty &&
      (read(removedEntriesPendingProvider) ?? true)) {
    return true;
  }
  if (read(divePlanNotifierProvider).segments.isEmpty) return false;
  final saved =
      read(divePlanNotifierProvider.notifier).isPersisted ||
      read(planSeriesNotifierProvider).id != null;
  return !saved;
}

/// Pushes the planner as a fresh start: on a blank plan unless the one it
/// holds has unsaved changes (see [startNewPlanUnlessUnsaved]). Pushed, so
/// Back returns to where the diver was (#647).
void openNewDivePlan(BuildContext context) {
  startNewPlanUnlessUnsaved(
    ProviderScope.containerOf(context, listen: false).read,
  );
  context.push(divePlannerLocation);
}
