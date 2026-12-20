# Dive Planner opens on a blank plan (issue #5872)

## Problem

The planner's editor (`divePlanNotifierProvider`) lives for the whole app
session. Every entry point that opens `/planning/dive-planner` without a plan id
showed whatever plan it last held, even one saved long ago. Only a restart gave
a blank plan. On phones, where the OS keeps the app alive for days, tapping
**Dive Planner** kept reopening an old plan.

## Behaviour

| Plan the editor holds | A fresh-start entry point opens |
|---|---|
| Saved plan, unchanged since | a new, blank plan |
| Blank, untouched plan | a new, blank plan |
| Plan or series with unsaved changes | that plan, unchanged |
| Plan handed over and never saved (deco calculator) | that plan, unchanged |
| Saved plan with removed dives' log entries still planned, not yet offered for deletion | that plan, unchanged |
| Saved plan whose planned dives are still being written to the log | that plan, unchanged |

Fresh-start entry points: the Planning hub's **Dive Planner** row (tap and
Enter), the **Dive Planner** nav shortcut, the dashboard's **Dive Planner**
quick action, and the "no saved plans yet" row of the saved plans list.

## Design

- `startNewPlanUnlessUnsaved(read)` in
  `lib/features/planner/presentation/start_new_plan.dart` holds the rule:
  unless `holdsUnsavedPlan` is true, call `DivePlanNotifier.newPlan()`.
  `holdsUnsavedPlan` is true when `planSeriesDirtyProvider` is, or when the
  editor holds segments that are saved neither as a plan
  (`DivePlanNotifier.isPersisted`) nor as a series (the series id).
- `openNewDivePlan(context)` applies it and pushes the planner. Used by the hub
  row, the quick action and the empty-list row.
- The nav shortcut's page is built by its alias route, not pushed by a tap, so
  `PlanCanvasPage(startFresh: true)` applies the rule itself. It defers the
  reset to a microtask (Riverpod 3 forbids provider mutation during widget
  lifecycle callbacks) and renders the blank loading scaffold until then, the
  same way a saved plan opened by id does, so the old plan never flashes.

## Decisions

1. **What counts as unsaved.** `planSeriesDirtyProvider` (any dive of the
   series changed, or the series structure), not `DivePlanState.isDirty` of
   the dive in the editor. Rejected: the editor's own flag, which misses an
   edited second dive of a series while the first is selected. The Save
   button and the leave prompt already use the series flag, so the three
   agree.
2. **Hand-offs count as unsaved too** (found in review). The dive lab, a
   replan of a logged dive and What if load their plan with
   `isDirty: false`, yet it is stored nowhere. A plan with segments that is
   neither persisted nor part of a saved series therefore stays. Rejected:
   marking hand-off plans dirty, which would also light the Save button and
   trigger the leave prompt on a plan the diver has not touched.
   Only the deco calculator's hand-off reaches a fresh start this way. The
   dive lab, a replan and What if set `sourceDiveId`, and
   `PlanCanvasPage.dispose` already discards such a single plan when the
   diver leaves the planner, before any fresh-start entry point can be
   tapped; the user guide says so rather than promising they stay.

   **A pending removed-dives offer counts as unsaved too** (found in
   review). `removedLinkedDiveIdsProvider` holds, in memory only, the log
   entries of dives removed from a series until "Update planned dives"
   offers to delete them. A saved, unchanged series can still carry them,
   and a new plan would drop the offer, so they keep the plan while one of
   their entries is still only planned (`removedEntriesPendingProvider`,
   the log state's own `removedPending`). Rejected: any non-empty set, since
   an entry dived or deleted since is never offered and so its id is never
   cleared; the planner would keep reopening that series.

   **A planned-dives update still writing counts as unsaved too** (found in
   review). `updatePlannedDives` outlives the page and saves the plan the
   editor holds once its entries are written, so a new plan swapped in
   meanwhile would be saved in its place. `plannedDivesUpdatesInFlightProvider`
   counts the updates under way, and a fresh start waits for them.
3. **Where the rule runs.** At the fresh-start entry points, not in
   `PlanCanvasPage` for every route without a plan id. Rejected: resetting on
   every `/planning/dive-planner` build, because the deco calculator, the dive
   lab, replanning a logged dive and the series flows load a plan first and
   then open that same route.
4. **Nav shortcut.** Same rule as the hub row, as agreed in the issue. Its page
   is recreated whenever the diver comes back to it from another section, so
   returning to an unchanged saved plan through the shortcut also starts
   blank. Accepted: the plan is saved and one tap away in the recent plans,
   and returning to the Planning tab lands on the hub, where the row does the
   same. Raised in review; kept, since it is the behaviour asked for.

   A tap can also return to the shortcut's page still mounted under a page
   pushed above it (a saved plan opened from the planner). `go` keeps that
   page's State, so `initState` and its `startFresh` do not run again. The
   shell therefore runs the fresh start on the tap itself, through
   `kNavShortcutTapActions` and `goGuarded`'s `beforeGo`, once the leave
   guard has let the diver go (found in review). Rejected: resetting
   whenever the page becomes current again, which would also fire on Back
   from any page the planner pushes.
5. **Dashboard quick action and the empty-list row.** Included. Both carry the
   **Dive Planner** label or mean "start planning", so they behave like the hub
   row. Rejected: leaving them on the old behaviour, which would give the same
   label two meanings.
6. **No prompt.** Unsaved work simply stays open; no dialog asks to discard
   it. Rejected: a save/discard prompt, which the issue lists as out of scope
   and which **Reset Plan** already covers.
7. **Restart.** Remembering the last plan across restarts stays out of scope.

## Tests

- `test/features/planner/start_new_plan_test.dart`: the rule for a saved, an
  edited, a handed-over and a blank plan, and the page with `startFresh`.
- `test/features/planning/presentation/widgets/planning_list_content_new_plan_test.dart`:
  the hub row for both cases.
- `test/core/router/nav_shortcut_pages_test.dart`: the shortcut builds the
  planner with `startFresh`.
- `test/features/planner/series/start_new_plan_log_test.dart`: a removed
  dive's entry still planned keeps the series, one dived does not, and an
  update still writing keeps the plan.
- `test/shared/widgets/main_scaffold_shortcuts_test.dart`: tapping the
  shortcut back to its page under a pushed page starts a new plan, and keeps
  one with unsaved changes.
