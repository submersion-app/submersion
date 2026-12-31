# Select and delete saved plans (issue #5874)

## Problem

**Planning > Saved plans** listed plans but could not delete any. Deleting
meant opening each plan and choosing **Delete plan**, or using the trash button
in the planner's saved plans sheet, one plan at a time.

## Behaviour

The list gets the selection and delete every other list in the app has:

- **Select items** (checklist button) starts a selection on any width; while
  selecting, a tap toggles a row.
- On desktop, Ctrl-click (Cmd on macOS) starts or extends a selection and
  Shift-click selects a range, as in the dive, buddy and site lists.
- The shared selection bar replaces the app bar (phone page) or the section's
  label row (desktop pane): count, select all, deselect all, close, and
  **Delete** at the bottom of its overflow menu. On the pane the bar stays
  pinned at the top while the list scrolls under it, as the other panes keep
  theirs above their lists, so a long list never takes Delete out of reach.
- Delete asks with the number of rows, deletes, and reports how many went.
- A series is one row and is deleted as a whole.
- Escape, Android back and the close button leave the selection.

## Design

- `SavedPlansList` takes an optional `SelectionController`; the host owns it,
  because the host renders the bar. Both hosts, `PlannedDivesPage` (phone) and
  `PlanningSummaryWidget` (desktop pane), wrap the list in
  `SelectableListScope` and swap in `SelectionAppBar` with the matching shell.
- A row's id is its plan's id, or a series' first dive's: the id the list
  already keys rows by. `savedPlanRowIds` gives them in display order for
  select-all, Ctrl-A and range selection.
- `confirmAndDeleteSavedPlans` in `saved_plans_delete.dart` resolves each row
  id back to its row, deletes a series through `deleteSeries` and a plan
  through `deletePlan`, then shows the count. The list refreshes itself, since
  `divePlanSummariesProvider` watches plan changes.
- `SavedPlanTile` wraps its route icon in `SelectionLeading`, so the checkbox
  sits ahead of it while selecting, and marks a checked row as selected.

## Decisions

1. **No long-press.** The issue asked for long-press on phones, and also for
   "the same as other lists". The other lists no longer start a selection on
   long-press (`SelectionController.enterImplicit`: "long-press no longer
   enters selection mode on any surface"); a phone enters through Select
   items. Followed the app. Rejected: a long-press here only, which would make
   this one list behave differently from every other.
2. **The host owns the controller.** Rejected: the list owning it, which
   cannot swap the page's app bar for the selection bar.
3. **Shared baseline bar, no extra actions.** Export and compare from this
   list stay out of scope, as the issue says.
4. **Confirm, no Undo.** The bulk delete confirms first and cannot be undone,
   like the other lists' bulk delete (`common_bulkDelete_*` texts). Rejected:
   Undo for a batch, which none of the other lists offer and which would have
   to restore series and plans together.
5. **A deleted plan the planner holds.** When the planner holds a deleted plan
   or series, it starts over on a blank plan, so Save cannot write the deleted
   plan back.
6. **Series dive lines while selecting.** Tapping a dive line under a series
   toggles the series row, since the series is what gets deleted.
7. **No Select items on an empty list.** Nothing to select.
8. **Failures and stale rows** (found in review). Rows are resolved from the
   list when Delete is chosen; a row no longer in it is skipped, never
   deleted as a single plan, which for a series would delete only its first
   dive. The confirmed rows are deleted in one transaction, tombstones
   included, so a failing delete rolls all of them back, reports "Something
   went wrong" and returns `failed` so the selection stays. Everything is
   read through the provider container before the first await, so the
   planner reset after a delete runs even if the host is gone.
9. **Every tap target selects** (found in review). A series' dive lines and
   the link badges run the row's selection gestures first, like the row:
   Ctrl/Cmd-click starts a selection, Shift-click extends it and a tap while
   selecting toggles the row. Only a plain tap with no selection opens the
   dive or the logged dive.
10. **A failed delete keeps unsaved edits** (found in review). A failure
    leaves every row in place, so the planner keeps the plan it holds and
    its unsaved edits; only a delete that went through clears it.
11. **Membership is checked inside the delete** (found in review). A sync
    can move a plan into a series, or give a series another dive, while the
    dialog is open or while an earlier row is being deleted. Each row is
    checked against the dives the diver confirmed in the same transaction as
    its delete (`DivePlanSeriesRepository.deleteConfirmedRows`); when one
    changed, the whole delete rolls back and the diver is told the plans
    changed, with the selection kept. Rejected: a check before the deletes,
    which leaves a window for a later row to change, and deleting the
    unchanged rows only, which would report a partial delete for a single
    confirmation.

## Tests

`test/features/planner/presentation/widgets/saved_plans_selection_test.dart`:
select and delete two plans on the phone page, cancel keeps plans and
selection, a series is deleted whole, no Select items without plans,
Ctrl-click and Shift-click on the desktop pane, Escape leaves the selection,
the pane's bar stays in reach scrolled down a long list,
deleting the plan the planner holds clears the planner, a failed delete
reports, keeps the selection and deletes nothing, a delete that fails after
or before removing the held plan keeps the planner, a plan that joined a
series, a series that gained a dive and a row that changes part way through
the delete roll it all back, a series whose dives cannot be opened is still
deleted, and Delete works while the list reloads.

`test/features/planner/presentation/widgets/saved_plans_selection_taps_test.dart`:
Ctrl-click and Shift-click on a dive line select its series, a link badge
toggles its row while selecting and starts a selection on Ctrl-click, and
plain taps still open the dive and the logged dive.
