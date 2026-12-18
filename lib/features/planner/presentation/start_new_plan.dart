import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:go_router/go_router.dart';

import 'package:submersion/core/providers/provider.dart';
import 'package:submersion/features/dive_planner/presentation/providers/dive_planner_providers.dart';
import 'package:submersion/features/planner/presentation/planner_navigation.dart';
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
/// Unsaved means anything in the series has changed since it was saved or
/// opened ([planSeriesDirtyProvider]), the same test the Save button and the
/// leave prompt use, so an edited dive of a series keeps the whole series.
///
/// Returns whether a new plan was started.
bool startNewPlanUnlessUnsaved(ProviderReader read) {
  if (read(planSeriesDirtyProvider)) return false;
  read(divePlanNotifierProvider.notifier).newPlan();
  return true;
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
