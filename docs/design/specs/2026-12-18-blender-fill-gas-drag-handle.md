# Trimix blender: reorder fill gases with a drag handle (issue #5880)

## Problem

The **Fill gases** card of the Trimix blender settings set the fill order with
up/down arrow buttons on each row. Other reorderable lists in the app, such as
**Settings > Dive types**, use a drag handle. The blender should match.

## Design

- `BlenderFillGasesCard` renders its three role rows in a `ReorderableListView`
  (`shrinkWrap`, no own scrolling, `buildDefaultDragHandles: false`), the same
  shape as the cylinder configuration editor.
- Each row header carries a `ReorderableDragStartListener` with
  `Icons.drag_handle` where the two arrows were, so the drag starts at once on
  the handle. Haptics via `AppHaptics.reorderLifted` / `reorderDropped`, as on
  the Dive types page.
- `onReorderItem` (already index-adjusted) moves the role in
  `blenderFillOrderProvider` and saves the preferences, the path the arrows
  used.
- Rows are keyed by role, so their text fields keep their controllers and
  focus while moving; prices and purge volumes stay role-indexed as before.

## Decisions

1. **Handle position.** On the right of the row header, where the arrows were,
   as asked in the issue. Rejected: the left edge used on the Dive types page,
   which would push the role name in.
2. **Only the handle drags.** The rows hold text fields; a drag from anywhere
   in the row would compete with them. `buildDefaultDragHandles: false`.
3. **Screen readers keep a non-drag path.** The arrows were the only way to
   reorder without a pointer. The handle carries custom semantics actions
   "Move {gas} up/down", reusing the arrows' existing translations, so no new
   strings are needed. The first row offers no up, the last no down.
4. **Earlier "no drag" choice.** PR #1359 introduced the arrows with "no drag"
   and gave no reason in the commit or PR. The maintainer of this change asked
   for the handle explicitly; the screen reader actions cover what the arrows
   offered beyond a pointer.

## Tests

`test/features/gas_calculators/blender_fill_gases_card_test.dart`: dragging the
handle reorders and saves, the arrows are gone and three handles show, a drag
outside the handle does nothing, and the screen reader actions move rows and
save (first row without up, last without down). The existing price and purge
volume tests still check that both stay with their role after a reorder.
