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
   request while its route is settled on top, the mechanism the media
   viewer's fullscreen mode (#1087) already uses. The shell then lays the
   page out edge to edge with no rail, bottom bar, banner or GPS strip.
2. **System bars.** The page enters `SystemUiMode.immersiveSticky` on open, as
   the dive log's full-screen profile does (#811), and lets go of the bars
   while another page covers it. It holds them through the shared helper the
   media viewers and the full-screen profile use (#5992), so letting go
   brings them back only when no other page holds them: a second chart
   pushed by a double tap keeps them hidden. The last page to let go shows
   both overlays in `SystemUiMode.manual` and then hands back
   `SystemUiMode.edgeToEdge`: Android ignores `edgeToEdge` below Android 10
   (API 29), and without the first call Android 8 and 9 would stay in sticky
   immersive mode for the rest of the app.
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
- **Shell chrome hidden only while the route is settled.** The request is
  taken when the push completes and given back as soon as the pop (or a back
  swipe) starts, not for the whole life of the page. Held across the
  transitions, it would lay the canvas beneath out at the chromeless size
  while it is still on screen: its bottom bar gone under the incoming chart,
  back only after the pop had finished, and on a landscape phone with a rail
  the canvas flipped into its wide layout and back, losing the phone deck's
  state. Settled, the chart covers the canvas and the canvas is not laid out
  at all, so it never sees the wider size. The request also waits while a
  page pushed above the planner on an outer navigator covers the chart (the
  import wizard a shared file opens): the chart's own route stays settled
  then, so the page reads `TickerMode`, which an overlay turns off for a
  covered route, and that page gets the shell's navigation and insets. The
  system bars follow the same signal: covered, the page shows them again,
  and goes immersive once more when it is uncovered.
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
- **The phone deck keeps its scroll offset.** Anything that widens the
  canvas past its 760 px breakpoint and back (rotating, resizing a window)
  tears the phone layout down for the wide one and builds it again. The page
  now owns the phone layout's scroll controller, which starts a rebuilt
  scroll view where the last one stopped. A `PageStorageKey` was tried and
  dropped: every unkeyed scrollable and expansion tile in the deck would share
  its storage slot (a `TextField` read back an expansion tile's `bool`).
  The page provides that controller as its `PrimaryScrollController`, above
  its `Scaffold`, and the deck claims it, as the deck used to claim the
  route's: the Scaffold's iOS status-bar tap still scrolls the deck to the
  top, keyboard scrolling from the planner's page-level focus (Page Up, Page
  Down) still reaches it, and lists nested in the deck do not attach to it. The wide layout
  opts out with `PrimaryScrollController.none`, so its nested lists cannot
  write their offsets into the deck's.
- **The series strip scrolls only itself.** `PlanSeriesNavigator` revealed its
  selected chip with `Scrollable.ensureVisible`, which scrolls every enclosing
  scroll view too, so each rebuild of the strip pulled the phone planner back
  to the top. It now calls `ensureVisible` on its own scroll position.

## Tests

- The page asks the shell to hide its chrome once the push has landed and
  releases it as soon as the pop starts, and while a page covers it.
- Immersive mode on open; on close, and while a page covers the chart, both
  overlays in `manual` mode, then `edgeToEdge`.
- Landscape: no `AppBar`, a back button that pops the page; the chart is
  taller than in the old layout; right to left, the back button keeps its
  inset from the screen edge.
- Portrait: the `AppBar` stays.
- The phone deck keeps its offset across the wide layout, and Page Down from
  the planner and an iOS status-bar tap both scroll it.
