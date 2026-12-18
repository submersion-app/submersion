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

Fresh-start entry points: the Planning hub's **Dive Planner** row (tap and
Enter), the **Dive Planner** nav shortcut, the dashboard's **Dive Planner**
quick action, and the "no saved plans yet" row of the saved plans list.

## Design

- `startNewPlanUnlessUnsaved(read)` in
  `lib/features/planner/presentation/start_new_plan.dart` holds the rule:
  unless `planSeriesDirtyProvider` is true, call `DivePlanNotifier.newPlan()`.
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
2. **Where the rule runs.** At the fresh-start entry points, not in
   `PlanCanvasPage` for every route without a plan id. Rejected: resetting on
   every `/planning/dive-planner` build, because the deco calculator, the dive
   lab, replanning a logged dive and the series flows load a plan first and
   then open that same route.
3. **Nav shortcut.** Same rule as the hub row, as agreed in the issue. Its page
   is recreated whenever the diver comes back to it from another section, so
   returning to an unchanged saved plan through the shortcut also starts
   blank. Accepted: the plan is saved and one tap away in the recent plans.
4. **Dashboard quick action and the empty-list row.** Included. Both carry the
   **Dive Planner** label or mean "start planning", so they behave like the hub
   row. Rejected: leaving them on the old behaviour, which would give the same
   label two meanings.
5. **No prompt.** Unsaved work simply stays open; no dialog asks to discard
   it. Rejected: a save/discard prompt, which the issue lists as out of scope
   and which **Reset Plan** already covers.
6. **Restart.** Remembering the last plan across restarts stays out of scope.

## Tests

- `test/features/planner/start_new_plan_test.dart`: the rule, and the page with
  `startFresh` for a saved and an unsaved plan.
- `test/features/planning/presentation/widgets/planning_list_content_new_plan_test.dart`:
  the hub row for both cases.
- `test/core/router/nav_shortcut_pages_test.dart`: the shortcut builds the
  planner with `startFresh`.
