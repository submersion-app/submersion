# Planner full-screen chart in landscape (#5966)

## Problem

On a phone in landscape, `PlanChartFullscreenPage` (pushed from the expand
button on the phone planner's chart) leaves the chart about 40 % of the
screen height. Three things take the rest:

- the shell's bottom navigation bar, because the `planChart` route sits on the
  shell navigator inside `MainScaffold`;
- a regular `AppBar` that only holds the back arrow;
- the system status and navigation bars.

The deco steps of a technical plan end up in a strip a few millimetres tall
and their stop tags pile up.

## Change

1. **Hide the shell chrome.** The page holds a `ShellChromeController` hide
   request for as long as it is mounted, the mechanism the media viewer's
   fullscreen mode (#1087) already uses. The shell then lays the page out
   edge to edge with no rail, bottom bar, banner or GPS strip.
2. **System bars.** The page enters `SystemUiMode.immersiveSticky` on open and
   hands back `SystemUiMode.edgeToEdge` with all overlays on close, as the dive
   log's full-screen profile does (#811).
3. **Landscape layout.** In landscape the app bar goes. A narrow column on the
   left holds a back button (tonal icon button with the standard back tooltip),
   and the chart takes the rest of the width and the full height. Portrait
   keeps the app bar, where height is plentiful.
4. **Safe area.** The chromeless shell drops its own `SafeArea`, so the page
   keeps the chart and the back button clear of cut-outs and the gesture area
   itself.

## Decisions

- **Shell chrome request vs. moving the route to the root navigator.**
  Chosen: the hide request. Moving the route with
  `parentNavigatorKey: rootNavigatorKey` would also take it out of the
  `ShellRoute` that installs `PlanningDisclaimerGate`, so a deep link to
  `/planning/dive-planner/chart` could skip the planning disclaimer
  (#3120) unless the gate were added again by hand. The hide request keeps
  the route, its gate and its tests as they are, and reuses a mechanism made
  for exactly this.
- **Back button in its own column vs. floating over the chart.** Chosen: a
  column. Floating over the chart's top-left corner would cover the depth
  axis label and the start of the profile; landscape has width to spare,
  height is what is short.
- **Immersive in every orientation vs. only in landscape.** Chosen: every
  orientation, as the dive log's full-screen profile does. Switching modes on
  rotation would make the bars flash in and out, and a full-screen view gains
  from the room in portrait too.
- **Shell chrome hidden in every orientation.** Same reasoning: the page is a
  full-screen view, and showing the bottom bar again on rotation would move
  the chart under the finger.
- **Landscape test.** `MediaQuery.orientationOf`. The page is only reached
  from the phone layout (canvas narrower than 760 px), and a tablet in
  landscape gains from the same layout.
- **Desktop window fullscreen (#3178) not included.** The page is not reached
  from the desktop layout; `setEnabledSystemUIMode` is a no-op there.
- **Stop tag layout unchanged.** The tags' collision handling (#5292) gets
  roughly twice the height to work with; tuning it further is out of scope
  unless testing shows overlaps that remain.

- **One tree shape in both orientations.** Portrait and landscape share
  `Scaffold > SafeArea > Row`, only the app bar and the back column come and
  go, and the chart's cell is keyed. Two different trees would dispose the
  chart's state on every rotation: a pinned worst-case card, a waypoint drag
  under way, focus.
- **The canvas beneath keeps its scroll offset.** Hiding the rail widens a
  landscape phone, which can push the canvas waiting beneath the full-screen
  route past its 760 px breakpoint into the wide layout and back on pop. The
  page now owns the phone layout's scroll controller, which starts a rebuilt
  scroll view where the last one stopped. A `PageStorageKey` was tried and
  dropped: every unkeyed scrollable and expansion tile in the deck would share
  its storage slot (a `TextField` read back an expansion tile's `bool`).
- **The series strip scrolls only itself.** `PlanSeriesNavigator` revealed its
  selected chip with `Scrollable.ensureVisible`, which scrolls every enclosing
  scroll view too, so each rebuild of the strip pulled the phone planner back
  to the top. It now calls `ensureVisible` on its own scroll position.

## Tests

- The page asks the shell to hide its chrome while mounted and releases it on
  pop.
- Immersive mode on open, `edgeToEdge` on close.
- Landscape: no `AppBar`, a back button that pops the page; the chart is
  taller than in the old layout.
- Portrait: the `AppBar` stays.
