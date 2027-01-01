# Trimix blender: reorder fill gases with a drag handle (issue #5880)

## Problem

The **Fill gases** card of the Trimix blender settings set the fill order with
up/down arrow buttons on each row. Other reorderable lists in the app, such as
**Settings > Dive types**, use a drag handle. The blender should match.

## Design

- `BlenderFillGasesCard` renders its three role rows in a
  `SliverReorderableList` inside a `ShrinkWrappingViewport` with a fixed zero
  offset. The viewport never scrolls, so the list's nearest scroll view is the
  settings page: a row dragged toward the screen edge scrolls the page (found
  in review). A shrink-wrapped `ReorderableListView` would auto-scroll its own
  scroll view, which has nothing to scroll. Focus traversal reveals a widget
  through the viewport nearest it, which is now this one, so the viewport
  answers with the page's offset: otherwise a handle tabbed to below the fold
  stayed off screen (found in review).
- Moving off `ReorderableListView` means supplying what it added: a
  `proxyDecorator` that lifts the row on a `Material` (its text fields need
  one), and a global key per row, since the sliver list's own key includes
  the row's position.
- Each row header carries a `ReorderableDragStartListener` with
  `Icons.drag_handle` where the two arrows were, so the drag starts at once on
  the handle. Haptics via `AppHaptics.reorderLifted` / `reorderDropped`, as on
  the Dive types page.
- `onReorderItem` (already index-adjusted) moves the role in
  `blenderFillOrderProvider` and saves the preferences, the path the arrows
  used.
- Rows are keyed by role, so their text fields keep their controllers and
  focus while moving; prices and purge volumes stay role-indexed as before.
- Every row has the same bottom gap, and the card drops its own bottom inset.
  A gap that depended on the row's position changed its height as it moved,
  so the rows jumped by 16 px when a drag into or out of the first slot
  ended (found in review).

## Decisions

1. **Handle position.** On the right of the row header, where the arrows were,
   as asked in the issue. Rejected: the left edge used on the Dive types page,
   which would push the role name in.
2. **Only the handle drags.** The rows hold text fields; a drag from anywhere
   in the row would compete with them. `SliverReorderableList` adds no drag
   listener of its own, so only the handle's starts one.
3. **Keyboard and screen readers keep a non-drag path.** The arrows were
   reachable without a pointer: Tab and Enter, or a screen reader. The handle
   keeps both (found in review for the keyboard): Tab focuses it, with a
   visible ring, and Alt+Up / Alt+Down move the row, keeping focus on the
   handle; a screen reader gets custom actions "Move {gas} up/down", reusing
   the arrows' existing translations, so no new strings are needed. The first
   row offers no up, the last no down. Rejected: keeping the arrows next to
   the handle, which the issue asked to replace.
   Flutter web does not pass custom actions to the browser (found in review),
   so the handle is also a button: a tap, a click, Enter or a screen reader's
   press opens a menu with the same two moves, the unavailable one disabled.
   A drag that moves past the touch slop still wins over the tap. Opened
   from the keyboard, the menu moves focus to its first available move; a
   menu does not take focus on its own, so Tab or an arrow key went on to
   the price field below (found in review).
4. **Earlier "no drag" choice.** PR #1359 introduced the arrows with "no drag"
   and gave no reason in the commit or PR. The maintainer of this change asked
   for the handle explicitly; the screen reader actions cover what the arrows
   offered beyond a pointer.

## Tests

`test/features/gas_calculators/blender_fill_gases_card_test.dart`: dragging the
handle reorders and saves, the arrows are gone and three handles show, a drag
outside the handle does nothing, the screen reader actions move rows and
save (first row without up, last without down), and a focused handle moves its
row with Alt+Up / Alt+Down and keeps focus. A tap on the handle opens the
move menu and its items move rows, Enter on a focused handle opens it with
focus on the first available move (the arrow keys and Enter then pick one),
the handle reads as a button with a tap action, a row keeps its height in any
slot, a drag held at the bottom edge of a short window scrolls the page, and
a handle that Tab reaches below the fold is scrolled into view. The existing
price and purge volume tests still check that both stay with their role after
a reorder.
