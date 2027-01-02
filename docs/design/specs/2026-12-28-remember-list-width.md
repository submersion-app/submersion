# Remember the width of the list pane

Closes #6241.

## Goal

The divider between a list and its detail pane can be dragged. The width it
is dragged to survives a restart.

## Design

- `MasterPaneWidthNotifier` holds one width for every split view. The app
  stores it in SharedPreferences (`master_pane_width`), so it stays on the
  device and out of sync. Without storage behind it (most widget tests) it
  starts at the default.
- It is stored when a drag ends, not while the divider moves. A divider that
  goes away mid-drag (the window became too narrow, the page changed) stores
  it as well.
- The notifier holds the width the diver wants, the layout shows as much of it
  as the window has room for. Making the window small and large again brings
  the wanted width back.
- A missing value, a value of another type and a width the divider cannot
  reach all read as the default.

## Decisions

1. **A double click on the divider restores the default.** It removes the
   stored value rather than storing the default. Rejected: a button in the
   settings, which is far from the thing it changes. A screen reader gets the
   same as a named action on the divider.
2. **A drag starts from the width on screen.** With a wanted width of 700 in a
   window that shows 500, a pull to the left moves the divider at once. A pull
   to the right cannot move it and leaves the wanted width alone. The width is
   measured from where the drag began, so a hand that wobbles at the limit, or
   goes back to the start, leaves it alone too. So does a pull to the right
   while the window itself gets smaller.
3. **The divider stays under the pointer.** With a double click to wait for, a
   drag only starts after its slop. `DragStartBehavior.down` adds that
   distance to the first movement.
4. **A mouse drag starts after 4 px.** Flutter's own distance for a mouse is
   1 px, which turned a double click with a slight twitch into a resize. No
   drag starts without its distance, so scrolling on a trackpad with the
   pointer over the divider leaves the width alone.

## Out of scope

A separate width for each list, and other limits or another default.
