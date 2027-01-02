# Insights map, step 6: time and comparison

Date: 2027-01-02. Targets v1.9.0. Step 6 of issue #5870; the program design
is `2026-12-18-insights-map-design.md` and the steps before this one are
the four designs beside it. Where this document and those differ about
something step 6 adds, this document is right; their settled rules stand
everywhere else.

## Intent

Steps 1 to 5 gave the map 24 layers that all draw one thing: the dives
under the Insights filter, as they stand today. The map cannot yet answer
"when" (how did my diving move over the years, what did this coast look
like in 2019) or "against what" (where do I dive reefs and where wrecks),
it has no figure for a stretch of coast that is not one site, and a setup
the diver likes is gone at the next launch.

Step 6 adds five things:

| Item | What it is |
| --- | --- |
| Time slider | A strip under the map with a two-handle range. It narrows the map, and only the map, to a stretch of time, and can play through it |
| Compare two groups | A Color by choice on the Sites layer: each site colored by which of two groups leads there |
| Grid | A new layer: square cells shaded by the dives inside them, with the count written on each |
| Area totals | A new layer: a box on the map totalling the sites in view |
| Saved map views | Named setups, kept per diver and synced, applied from a menu at the top of the layers panel |

## Goals

- A time range that every layer follows exactly as it follows a date range
  in the Insights filter, so the rules steps 3 and 4 settled apply with no
  new ones.
- The Insights filter, the group's name and every other Insights page are
  untouched by anything on the map.
- One comparison of two groups that never hides a site only the second
  group has dived.
- Figures for areas (a cell, what is in view) that add up to the Sites
  layer's own figures.
- A setup the diver can name, keep, and get back on another device.
- Works for 5 dives at 2 sites and for 15,000 dives at 2,000 sites, on a
  360 px phone and on a desktop, at twice the text size and in a
  right-to-left locale.

## Non-goals

- A drawn area (a rectangle or a lasso). Area totals count what is in
  view. Decided with the maintainer.
- Hexagonal cells, or a cell size the diver picks.
- Comparing on any layer but Sites, comparing more than two groups, or
  two maps side by side (step 8).
- Reopening the last view at launch. The map still opens on its default
  setup; a view is applied by hand.
- A view that keeps the Insights filter, the basemap or the chart
  overlays.
- Reordering saved views, or sharing one with another diver.
- Dragging the middle of the range to slide it. Play slides it.
- Any change to the Insights filter bar, the group menu or the other
  Insights pages.

## Anti-goals

- A layer that ignores the slider without saying so, or a later layer
  that can be added without following it.
- A number on the map that disagrees with the number the same dives give
  elsewhere on the map (the readout, the off-map chip, a bubble, a cell,
  the totals box, a card, View dives).
- A comparison that drops the sites where the two groups differ most.
- One diver's views, or one diver's counts, shown to another after a
  diver switch.
- A slider that moves the camera, or an empty-state card that covers the
  map while the slider plays through a gap in the log.
- A view that changes something outside the map when it is applied.

## Decisions made with the maintainer

1. **One slider does both.** Two handles: with the left one at the first
   dive it builds the map up; with both moved it shows a window. Play
   builds up in the first case and slides the window in the second.
2. **The slider is map only.** It narrows a filter of the map's own. The
   Insights filter, a saved group's name and the other Insights pages do
   not change.
3. **Compare colors each site by which group leads.** One bubble per
   site, on the two-sided scale. Not a bubble split in two halves.
4. **Grid cells are squares.**
5. **Area totals count what is in view.** No drawn area.
6. **A saved view may remember where the map is looking.** A switch in
   the save dialog, per view.
7. **Built on one map filter that every map read takes** (see
   Approaches).
8. **Sizes and color classes hold still while the slider is narrowed.**
   They are measured against the whole track, so a site grows as it is
   dived and one stretch of time can be compared with another.
9. **The site totals are tied to their diver in this step** (see The
   site totals and the active diver). An existing gap, fixed here as a
   commit of its own because three of the five new items draw from those
   totals.

Proposed by the designer and not objected to:

- The slider is a strip under the map, opened from a button in the map's
  corner controls, with bars above the track showing where the dives
  fall.
- The readout counts what is shown, and those are the dives the layers,
  the off-map chip and View dives count.
- The track runs within the Insights filter.
- Each layer follows the slider as step 4 settled it follows a filter:
  dive centers and landmarks follow it; chambers, the wish list and sites
  not dived ignore it and say so; "Last 12 months vs the 12 before"
  ignores it as it ignores the filter's date range.
- Compare lives in the Sites layer as a Color by choice with a Group row.
  The second group is a saved group or All dives. Sites from either group
  are drawn. A dive in both groups counts for both and the legend says
  so. The card gives both counts, each with its own View dives. Only the
  Sites layer compares. The slider narrows both groups.
- Grid is a layer of its own, off by default, under the site bubbles.
  Cells follow the zoom. Only cells with dives are drawn. One option,
  Show: Dives, Time underwater or Sites. A tap opens a card.
- Area totals is a layer of its own, off by default. It totals dives,
  sites, time underwater and the deepest dive, with View dives.
- A view keeps which layers are on, each layer's options and the time
  range. The menu names the view the map is on; Manage views renames and
  deletes; views are listed by name; a view-only browser can apply a view
  but not save one.
- Views are stored in a synced table of their own, per diver, as saved
  groups, saved Connections maps and chart presets are.

## Approaches

Three ways of making every layer follow the slider were considered.

1. **One map filter (chosen).** The map gets a filter of its own: the
   Insights filter narrowed by the slider's range. Every map read takes it
   in place of the Insights filter. A layer then follows the slider
   exactly as it follows a date range today, and the chip, the cards and
   View dives count the same dives with no extra rule. A guard test fails
   if a map read takes the Insights filter directly. The cost is that
   moving a handle re-reads each layer that is on.
2. **Months in memory.** Every read returns its figures per month and the
   slider adds months up in memory. Dragging is instant, but all 27 reads
   are rewritten, and figures that are not sums (the deepest dive, species
   seen, the most common direction) do not add up from months, so each
   needs a rule of its own.
3. **Filter loaded dives in memory.** Load every dive's row and hide by
   date. It breaks the program's rule that the map never loads every dive
   and gives two versions of "which dives count" that can drift apart.

The first was chosen because it turns the slider into one more date range,
which the whole map already obeys, and because its one risk (a read that
skips the map filter) can be held by a test.

The other four items have one sensible way each, given what exists:

- **Compare** is one read that returns, for every site either group has
  dived, each group's dive count and the count of dives in both.
- **Grid** and **Area totals** are worked out from the site totals the map
  already holds. Neither adds a query, except the dive list behind View
  dives, which step 5 already has for a set of sites.
- **Saved views** are a synced table on the model of `chart_presets`, and
  the layer contract gains two optional members so a layer can write its
  options out and read them back.

## What exists and is reused

- `InsightsMapLayer`, `kInsightsMapLayers`, `InsightsMapLayerGroup`,
  `MapLegendBlock`, `MapRecordCard`, `MapOptionSwitch`, `framePointsOf`,
  `toggleMapSelection`, `ClearMapSelection`, `InsightsMapFrame`.
- `insightsFilterProvider` and `DiveFilterState` with its `startDate` and
  `endDate`: calendar days, both inclusive, compared through
  `startDateBoundMs` and `endDateBoundMs` against the dives' wall clock
  written as UTC. The Insights filter never has `axesSuspended` set (only
  the dive list's search row sets it), so a date on the filter always
  applies.
- `_diveFilter`, `_viewFilterOnly`, `_siteOnMapSql` in
  `InsightsRepository`.
- `getSiteMapYearChange`, which already drops `startDate` and `endDate`
  from the filter it is given. With the slider carried in those two
  fields, it ignores the slider with no change.
- `siteMapAggregatesProvider`, `siteMapSitesProvider`, `SiteMapValues`
  and its combining rules, `SiteMapColorBy` and the option rows in
  `sites_options.dart` and `sites_option_rows.dart`, the two-sided legend
  in `sites_legend.dart`, `MapDataColors.diverging` and
  `MapDataColors.sequential`.
- `getMapSitesDiveIds` (the dives at a set of sites, from step 5),
  `getSiteMapDiveIds`, `getOffMapDiveIds`, `openChartDives`.
- `savedQueryLoadsProvider(QuerySubject.dives.name)`, `SavedQueryLoad`
  (`isApplicable`, `node`, `saved.name`), `activeSavedGroup`, and the
  group menu's labels for All dives and a custom filter.
- `MapCornerControls.moreButton`, the slot for a button of the map's own.
- `mapLandmarksZoomedInProvider` as the model for a layer's map widget
  reporting the zoom to its legend, which sits outside the map.
- The provider pattern of `insights_map_safety_providers.dart` and step
  5's guard (`mapShownFor`, `map_diver_guard_cases.dart`): follow the
  filter, tick on the read's own tables, stay alive five minutes, wait
  for the filter's caches, and show a result only to the diver it was
  read for.
- `chart_presets` end to end as the template for a synced, per-diver
  table holding a name and a JSON setup: the table, its rung and backstop,
  the repository, sync registration, the change log and conflict labels.
- `offersLogbookChanges` for what a view-only browser may do.

## The map filter

`insightsMapFilterProvider` is the one filter the map reads:

- With the slider at All time it **is** the Insights filter, unchanged, so
  every layer behaves exactly as it does today. In particular a layer's
  "with no filter" rule (step 3: a record with no dive shows only with no
  filter) still sees no filter.
- With the slider narrowed it is the Insights filter with `startDate` set
  to the later of the filter's own and the range's first day, and
  `endDate` to the earlier of the filter's own and the range's last day.

Every read the map makes takes it: the 27 watches across
`insights_map_*_providers.dart` and `site_map_measure_providers.dart`, the
four layers and the legend that read the filter themselves (`undived`,
`chambers`, `wish_list`, `sites_legend`), the page's off-map chip and
empty state, and every tap-through. `watchInsightsChanges(filter:)` is
given the map filter. `awaitInsightsFilterCaches` is left as it is: a
date range reads no cache, so the caches the Insights filter needs are
the ones the map filter needs.

**The Records layer's indirect read.** Seven of its ten records come from
`filteredDiveRecordsProvider`, which reads the Insights filter itself and
is shared with the Records and Overview pages so the flags and those
pages never disagree (step 3). Left alone, those seven flags would ignore
the slider while the three extremes followed it. The map gets a provider
of its own that calls the same `DiveRepository.getRecords` with the map
filter, ticking as `filteredDiveRecordsProvider` does. At All time the
map filter is the Insights filter, so step 3's rule still holds there;
narrowed, the flags are the records of the range.

**Pickers read the whole track.** A pick must not change because time
moved. The lists the pickers offer (buddies, species, gear items, custom
fields, currencies) keep reading the Insights filter without the range,
and a pick is resolved against that list. The values drawn for the pick
read the map filter. So while Play runs through a month the picked buddy
did not dive, their rings are simply absent; the layer does not fall
back to every buddy and snap back a step later. These list providers are
the named exceptions in the guard.

**Tap-throughs.** `openChartDives` reads the Insights filter as its
scope. It gains an optional scope, and the map's tap-throughs go through
one helper that passes the map filter, so View dives opens exactly the
dives the mark counted under the slider.

**The guard.** A test scans the map's code (`presentation/map/`, the map
providers, the map page) and fails on:

- any use of `insightsFilterProvider` or a direct `openChartDives`;
- any use of a provider declared outside the map's files whose own body
  reads the Insights filter, directly or through the Insights keep-alive
  helper. The test finds those by reading the source, so the Records
  case above cannot recur under another name.

A short list names the allowed uses, each with its reason: the file that
builds the map filter, the page's listener that refits the map when the
Insights filter changes, the pickers' lists, and
`awaitInsightsFilterCaches`. A layer added in step 7 cannot skip the
slider without failing it.

**What each layer does under the slider** follows from the rules already
settled, and is restated here only so the legends can be checked:

| Layers | Under a narrowed slider |
| --- | --- |
| Every layer that follows a dive (Sites, Dive density, Journey lines, Seasons, Buddies, Current, Wind, Entry and exit points, Records, Near-misses, Safety findings, Species sightings, Grid, Area totals) | Counts only dives in the range |
| Photos, GPS tracks, Underwater tracks, Underwater coverage, Trips, Photo density | Drawn when one of the record's dives is in the range. A record with no dive is hidden, as under any filter |
| Dive centers | Through its dives and its fills' trips |
| Landmarks | Only features of sites with a dive in the range |
| Planned dives | The range applies, as a date range does: a range in the past hides them |
| Emergency chambers, Wish list, Sites not dived | Unchanged. Their legends already say "Not affected by the filter" while a filter is on, and now say it while the slider is narrowed |
| Sites colored by "Last 12 months vs the 12 before" | Ignores the range; its legend already says it ignores the date range |

## The site totals and the active diver

`siteMapAggregatesProvider` and `offMapDiveIdsProvider` (step 1) are not
stamped with the diver they were read for. A provider keeps its last
value while it re-reads and after a failed read, so after a diver switch
the bubbles, and the chip's count, are the previous diver's until the new
read lands, and stay so if it fails. The Grid, Area totals and the
comparison's first group draw from the same totals and would inherit it.

Step 6 closes this for the shared base, in the way step 5 closed it for
its own reads:

- Both results are stamped with the diver they were read for, and every
  reader takes them through the guard (`mapShownFor`), which yields
  nothing unless that diver is the one now current. The readers are the
  Sites layer and its card, legend and paint, Dive density, Journey
  lines' frame points, step 5's shared helper, the page (framing, the
  chip, the empty state and the error card) and the new Grid, Area totals
  and comparison.
- The reads keep taking `currentDiverIdProvider`, as step 5 settled, so a
  ring's counts stay about the same dives as the bubble it surrounds.
- After a switch the map shows no bubble of the previous diver: it shows
  the loading state, then the new diver's sites, or the error with Retry.
- `map_diver_guard_cases.dart` runs its three cases for both pairs.

This is a fix to existing behavior, so it is a commit of its own in this
pull request and is listed there under Follow-ups.

## Time slider

### The control

- **A button in the corner controls** (`moreButton`, a clock icon) opens
  and closes the strip. It is shown pressed while the strip is open, and
  carries a dot while the range is narrowed and the strip is closed, so a
  narrowed map is never unexplained.
- **The strip** sits under the map, across the map's width: beside the
  docked panel on a wide page, above the bottom edge on a narrow one. On
  a narrow page the strip and the bottom layers panel are not open
  together: opening one closes the other. The legend and an open card
  stay above the strip, as they stay above the bottom panel.
- **Contents**, top to bottom: a row with Play (Pause while playing), the
  readout, and All time; the bars; the range slider; the first and last
  dates of the track. On a map too low for all of it the bars are left
  out.
- **The slider** is the platform's range slider, so it works with a
  keyboard and a screen reader. Each handle is labeled with its date.
- **Closing the strip keeps the range.** All time clears it.

### The track and its steps

- The track runs from the first to the last dive **under the Insights
  filter**, for the active diver, counting the dives statistics count
  (`_diveFilter`), on the map or not.
- It is cut into steps. The step is the finest of a day, a month, a
  quarter or a year that gives at most about 150 steps, so a three-week
  trip steps by days and a thirty-year log by quarters.
- One bar per step, its height the dives in that step. Bars inside the
  range take the primary color; the rest are muted.
- A handle sits on a step boundary. The range is days: from the first day
  of the first step chosen to the last day of the last. Both handles at
  the ends is All time, which puts no date on the map filter at all.
- One step only (every dive in one day): the slider is shown disabled and
  Play is off. No dive under the filter: the strip says so in the
  readout's place.

### Data

One read, `getMapDiveDayCounts`: for the active diver under the Insights
filter, one row per calendar day that has a dive (the dive's own wall
clock day), with the day's dives and how many of them are on the map.
Steps, bars and the readout are worked out from it in pure functions; a
15,000-dive log returns a few thousand rows. It ticks with the Insights
change stream and is stamped with its diver.

### The readout

"2015 to 2019 · 412 of 1,250 dives" while narrowed, "All time · 1,250
dives" otherwise. The first number is the dives in the range; the second
is every dive under the Insights filter. Both include dives that are not
on the map, so:

- dives in the range = the Sites layer's dives + the off-map chip's
  count, and
- a cell, the totals box and a bubble can never add up to more than it.

A test holds the first equality.

### Dragging and Play

- While a handle is dragged the strip shows the pending range at once
  (handles, bars, readout) from the day counts. The map filter changes
  when the drag pauses for a moment or ends, so the layers are not
  re-read on every pixel.
- **Play.** With the left handle at the start, the right handle starts at
  the first step and advances one step at a time to the end. With the left
  handle moved in, both handles advance together, keeping the window's
  length. If the range is already at the end, Play starts over from the
  beginning. Each step waits for the Sites read to finish, with a floor
  of about 700 ms, so the map never falls behind the handles. Play stops
  at the end, on Pause, on a drag, on All time, when the strip closes,
  when the Insights filter or the diver changes, and when the page is
  left.

### The ruler holds still

While the range is narrowed, the data moves and the ruler does not:

- **The Sites layer.** The size scale (the largest site), the classes of
  a measure (its quantile breaks), and which category keys get a color
  are worked out from the sites under the Insights filter **without the
  range**, and applied to the values under the range. A site with 3
  dives by 2014 and 60 by 2024 is drawn small, then large. While
  comparing, the size scale is the largest "dives in either group" over
  the whole track.
- **The Grid.** Its classes are worked out from the cells of the whole
  track at the current level.
- **The legends** of both show the whole track's figures, so they do not
  change while Play runs.

This takes a second read of whatever the current choices read (the site
totals, and the extras or category counts of the chosen Size by and Color
by), under the Insights filter without the range. It is made only while
the range is narrowed, and it does not depend on the range, so moving a
handle or a step of Play still costs one read per layer. At All time
there is one read, as today.

Only these two layers have a ruler that holds. Every other mark that is
sized or shaded against what is shown (the heat maps, journey line
widths, dive center sizes, the month ring's strength) is measured
against the range, as under any filter.

### What the slider does not do

- **It never moves the camera** and never closes an open card. (A card
  whose mark leaves the data closes by the existing rule.) The page keeps
  refitting only when the Insights filter or the diver changes.
- **It never shows the empty-state card.** While the range is narrowed, a
  map with nothing on it is a step with no dives, and the readout already
  says "0 of 1,250 dives".
- **It resets** to All time when the Insights filter or the diver
  changes, since the track's ends change with them.
- When new dives arrive the range is kept by its dates and snapped to the
  new steps.

## Compare two groups

### The choice

Color by gains a third heading, **Compare**, with one entry: **Against
another group**. While it is chosen a **Group** row sits under Color by,
as Item does for Gear used.

- **The first group** is whatever the map filter shows. Its name is the
  group menu's: the saved group's name, "All dives", or "Custom filter".
- **The second group** is picked in the Group row from All dives and the
  diver's saved dive groups that can be applied (`isApplicable`), leaving
  out whichever of them the first group already is. It is read over the
  whole log, not within the first group, and narrowed by the slider's
  range like the first.
- With nothing to pick (no saved group, and the first group is All
  dives), the entry is listed disabled with the reason "Save a group to
  compare with", as step 2's empty pickers are.
- The pick is session state. A picked group that is deleted falls back to
  the first one offered.

### Data

One read, `getSiteMapCompare`: one row per on-map site with a dive in
either group, under the statistics scope and for the active diver, with
the site's name and position and three counts: dives in the first group,
dives in the second, dives in both. It is stamped with its diver and
ticks with the Insights change stream and with saved queries.

A second read, the existing `getOffMapDiveIds` under the second group's
filter, gives the count of the second group's dives that have no place on
the map.

The second group's filter is not the Insights filter, so these two reads
wait for the caches their own filter reads (a `deco` or `gear.serviceDue`
condition) and tick on the tables it touches, through
`awaitQueryCachesIfRead` and `diveFilterTablesTouched`, in the compare
providers. The shared helpers keep their signatures.

### Drawing

- **The sites.** While comparing, the Sites layer's site list
  (`siteMapSitesProvider`) is the union: every site the first group has
  dived, with its usual values, plus every site only the second group has
  dived, with no dives of the first. Step 5's rings and arrows take their
  sites from the same list, so they still merge with the bubbles; a site
  only the second group has dived has no ring, since those layers show
  the first group. Fit-all frames the union while the Sites layer is on.
- **Size** is the dives in either group (first + second - both). The Size
  by row is shown disabled while comparing, reading "Dives in either
  group", and returns to the diver's choice afterwards.
- **Color** is the balance, (second - first) / (first + second), in five
  fixed classes on `MapDataColors.diverging`: mostly the first group,
  more of the first, even, more of the second, mostly the second. The
  breaks are fixed (at -0.6, -0.2, 0.2 and 0.6), not quantiles, because
  "even" must mean even whatever the log looks like.
- **Merged bubbles** add the three counts and work the balance out again.
- **Legend.** The Sites block shows the two-sided strip with the first
  group's name at one end and the second's at the other, "Even" in the
  middle, and "Size: dives in either group". Under it, whichever of these
  apply:
  - "N dives are in both groups", when any is.
  - "N dives of <second group> aren't on the map", when any is.
  - "Only Sites compares. Other layers show <first group>."
- **Card.** A site's card gives each group's dives on its own line and
  two actions, one View dives per group, each opening exactly that
  group's dives at the site. A group with no dive there has no action.
- The off-map chip keeps counting the first group, as the rest of the map
  does.

## Grid

A new layer, id `grid`, titled "Grid", in Your dives after Dive density,
off by default, draw order 16: above the heat maps and the coverage band,
under every line and mark.

- **Cells** are the map's own tile squares, two levels finer than the
  zoom: 64 px across at a whole zoom level, growing to 128 px before the
  next level takes over. A cell therefore stays put while panning, and
  splits into four when the level changes. Sites north or south of the
  tile grid's edge (beyond about 85 degrees) count in the edge row.
- **What a cell holds** is the site totals of the sites inside it,
  combined by `SiteMapValues`' own rules: the same sites, under the map
  filter, that the Sites layer draws. No query. Cells are worked out again
  when the data or the level changes, not while panning. Only cells with
  at least one dive are drawn, and only those in view.
- **Show**, the layer's one option: Dives (default), Time underwater,
  Sites. Shading is up to five quantile classes over the cells at the
  current level on `MapDataColors.sequential`, see-through enough that
  the basemap reads under it, with the white outline every mark carries.
- **The figure** is written in the cell in the short form step 3 settled
  for counts on marks (12K), or as hours for time. It is left out when
  the cell is too small for it at the diver's text size; the card gives
  it.
- **Tap.** The whole cell takes the tap, under any mark drawn above it. It
  opens a `MapRecordCard` titled with the number of sites in the cell (or
  the site's name when there is one), with dives, sites and time
  underwater, and View dives for exactly those dives
  (`getMapSitesDiveIds`). The selected cell is outlined in the theme's
  primary color. When the level changes the cell is gone and its card
  closes.
- **Legend.** "Grid" with the measure, its class boundaries in the
  diver's units, and "Cells follow the zoom". The legend sits outside the
  map, so the layer's map widget reports the level through a provider.
  With no dive on the map: "None in this view", also under the switch.
- **Semantics.** Each drawn cell is a button labeled with its figure in
  full and its number of sites.
- It does not compare, and it gives the Sites layer's frame points.

## Area totals

A new layer, id `areaTotals`, titled "Area totals", in Your dives after
Grid, off by default. It draws no mark on the map's surface; its map
widget is a box.

- **The box** sits at the top left of the map, under the off-map chip's
  row and clear of the corner controls. It does not go in the legend:
  a phone's legend starts closed and an open card replaces it, and a
  totals box nobody can see is no totals box. It shows:
  - "In view"
  - dives and sites
  - time underwater and the deepest dive, in the diver's units
  - View dives, for exactly those dives
  - "N dives aren't on the map", when the chip's count is not zero
- **In view** means the site's position is on screen: in the visible part
  of the map (not under the bottom layers panel or the strip), in any
  copy of the world, with the map's rotation taken into account. A site
  counts by its position, not by whether its bubble's edge shows.
- **The totals** are the site totals of those sites, combined by
  `SiteMapValues`' rules, under the map filter. With every site in view
  they equal the Sites layer's totals; a test holds that.
- **It recounts** when the map comes to rest and a few times a second
  while it moves, not on every frame.
- With no site in view: "No dives in view". While the sites load: a
  progress line. On a failed read: the error with Retry, as legends have.
- **Legend.** One line: "Area totals count the sites in view."
- It counts the first group while comparing, and gives no frame points.

## Saved map views

### What a view is

A name and a setup, kept per diver:

- **the layers that are on**;
- **each layer's options**: the Sites layer's Size by, Color by, and the
  currency, gear item, custom field and comparison group those read; the
  buddy picked in Buddies; the species picked in Species sightings; the
  dive centers' Size by; Distance rings; Include info-level; the Grid's
  Show. Picks are kept as the diver's own choice (which may be "none
  picked"), not as what the choice resolved to;
- **the time range**, when narrowed, as the dates the diver asked for
  (see below);
- **where the map was looking** (center, zoom, rotation), when the view
  was saved with that switch on.

A view does not keep the Insights filter or group, the basemap, the chart
overlays, whether the panel, strip or legend is open, or the selected
mark.

### The menu

A **View** row at the top of the layers panel, above Your dives. It names
the view the map is on, worked out from the setup as the group menu works
out its group, never remembered:

- "Default" when the setup is the one the map opens with;
- the view's name when the setup equals a saved view's (the camera takes
  no part in this);
- "Custom" otherwise.

Its menu lists Default, then the saved views by name, then, where the
diver may change the logbook, "Save current view…" and, with at least one
view, "Manage views…".

### Applying

Picking a view sets the whole setup: its layers go on and every other
layer off, every layer's options are set from the view, and a layer the
view does not mention goes back to its defaults, so a view gives the same
map every time. Then:

- the time range is set. The range is held as the dates asked for, and
  what the map shows is that range cut to the track and snapped to its
  steps; a range wholly outside the track (the Insights filter has
  changed since) shows as All time. Saving writes the dates asked for,
  and the menu compares those, so a view applied under a narrower
  Insights filter still reads as itself;
- a pick that is no longer in the data (a deleted group, a buddy or gear
  item gone from scope) falls back as that option already does;
- a layer id or an option this build does not know is skipped;
- with a saved place, the camera moves there, animated as fit-all is;
- an open card closes.

Picking Default does the same with the opening setup and leaves the
camera alone.

### Saving

"Save current view…" opens a dialog: a name (needed, trimmed, at most 60
characters), a switch "Remember where the map is looking" (on), a line
saying what is kept, Cancel and Save. A name another view already has,
ignoring case, asks before replacing that view. A failed write is said in
the dialog and the dialog stays open.

### Managing

"Manage views…" opens a dialog listing the views by name, each with
Rename and Delete. Delete asks first. Renaming to a name in use is
refused with the reason.

### Storage

A table `insights_map_views`, on the model of `chart_presets`: `id`,
`diver_id` (cascades with the diver), `name`, `config` (one JSON object),
`created_at`, `updated_at`, `hlc`. It is a synced entity of the ordinary
kind, with its own clock, registered wherever `chart_presets` is
(serializer, sync service and repository, the parent-refs and streaming
lists, the clock guard's pinned set, the change log and conflict labels,
the agent record catalog and write coverage, demo data, the diver merge).

`config` holds a version, the layer ids, a map of layer id to that
layer's options, and the optional time range and camera. A rename writes
the name alone, so a view written by a newer build is not damaged by an
older one renaming it. Replacing a view writes the current build's whole
setup.

The schema rung is taken about 20 above main's at the time of the first
push, after checking main and the open pull requests.

### The layer contract

`InsightsMapLayer` gains two optional members: one returns the layer's
options as a JSON-ready map, or null when it has none; the other sets
them from such a map, or to the defaults when given none. The catalogue
rule holds: a new layer with options implements the pair in its own file.
A catalogue test saves the defaults of every layer and reads them back.

### The active diver

The list of views is read for the validated current diver and shown
through step 5's guard, so after a diver switch, or a failed reload after
one, the menu shows no view of the previous diver's.

## Panel, framing and state

- Panel order in Your dives: Sites, Dive density, **Grid, Area totals**,
  Journey lines, then as today.
- New session state: the time range, whether the strip is open, the
  comparison group, the Grid's Show. Nothing but a saved view is written
  anywhere.
- Fit-all is unchanged but for the union of sites while comparing.
- The automatic refit still follows the Insights filter and the diver
  only.

## Data and code layout

- `insights_repository_map_time.dart`: a new part file with
  `getMapDiveDayCounts` and `getSiteMapCompare`. Both go through
  `_diveFilter` and join the stats-scope census.
- `lib/features/insights/domain/map/`: `map_time_range.dart` (the range,
  the steps, the bars, the readout's counts, narrowing a filter),
  `map_compare.dart` (the counts, the balance and its classes, merging),
  `map_grid.dart` (cell keys, binning, which cells are in view),
  `map_area_totals.dart` (which sites are in view, the totals),
  `map_view.dart` (a view, its codec, the equality the menu uses). Pure
  functions, tested without a database or a widget.
- `lib/features/insights/data/repositories/insights_map_view_repository.dart`
  for the table.
- Providers in `insights_map_time_providers.dart` (the range, the map
  filter, the day counts, the compare read) and
  `insights_map_view_providers.dart`.
- `presentation/map/time/` for the strip; `presentation/map/views/` for
  the menu and its dialogs; `layers/grid_layer.dart` and
  `layers/area_totals_layer.dart`, each splitting its card or legend into
  a file beside it past about 400 lines.
- Files stay under 800 lines. `insights_map_page.dart` is at 513 and
  gains the strip's slot and the button; anything more goes in a file of
  its own.

## Strings

About 60 new keys in all 12 locales, with every plural form the language
has. Existing strings are reused where they say the same thing in the
same place: View dives, Open site, All dives, Custom filter, "None in
this view", "Not affected by the filter", the off-map chip's sentence.

## Testing

Tests are written first.

- **Domain:** steps for a one-day, a three-week, a two-year and a
  thirty-year log; a range's first and last day for each step size; a
  filter narrowed by a range, with and without dates of its own; the
  balance classes at each break and with one group empty; merging
  compare counts; cell keys at the date line, at both tile edges and at
  each level; binning equals the sites' totals; which sites are in view
  on a rotated map and across the date line; a view's codec, its
  unknown keys, and the menu's equality with and without a camera.
- **Repository** (in-memory database): day counts under scope, diver and
  filter, with an off-map dive and a dive at midnight; compare with a
  site in one group only, a dive in both groups, a planned dive and an
  excluded one, a bad position; the views table's writes, the rename
  that leaves `config` alone, and the cascade with its diver. A scale
  test holds each new read under a second on a 15,000-dive logbook.
- **Sync:** a view round-trips through `debugApplyPayload`, and the
  repo-wide guards a new synced table answers to.
- **Widget:** the strip opens and closes from its button and with the
  bottom panel; dragging a handle narrows the Sites layer and the chip;
  a bubble's radius and class under a range are the whole track's ruler
  applied to the range's value, and the Sites and Grid legends do not
  change with the range;
  Play in both modes, and everything that stops it; the readout's
  equality with the Sites total and the chip; no empty-state card and no
  camera move while narrowed; the "Not affected" notes; the Compare
  entry, its Group row, its disabled form, the legend's three notes and
  the card's two actions; grid cells at two levels, the option, the
  card, the legend; the totals box against the Sites total, with a site
  under the bottom panel left out; the View menu's three names, save,
  replace, rename, delete, apply with and without a place, and the
  view-only form.
- **Ends of the range:** a diver with 5 dives and one with 15,000 at
  2,000 sites; a 360 px phone and a desktop; twice the text size; a
  right-to-left locale; a long group name and a long view name.
- **Guards:** the map-filter guard, the catalogue test (with the options
  round trip), step 5's diver guard cases for the three new reads and
  for the site totals and the off-map ids, the
  stats-scope census, the palette contrast test, the l10n guards.

## Left to the builder

- Names and the exact file split, within the layout above.
- How long a drag must pause before the map filter changes, and Play's
  pace, within the rules above.
- The strip's height, and the map height under which the bars are left
  out.
- The grid's fill strength, and how cells and their figures are painted
  and made tappable, as long as the whole cell takes the tap and each
  cell is reachable by a screen reader.
- How often the totals box recounts while the map moves.
- How the page learns of a view's camera, and how a layer's map widget
  learns what the bottom panel covers.
- The JSON keys of a view's `config`.
- Whether demo data seeds a view or excludes the table with a reason.
- Screenshots: before and after of the map with the strip, a comparison,
  the grid, the totals box and the View menu, light and dark, phone and
  desktop, rendered headlessly as steps 1 to 5 were.

## The designer's own calls

- The strip and the bottom layers panel are not open together on a narrow
  page.
- The button carries a dot while the range is narrowed and the strip is
  closed.
- The step is the finest of day, month, quarter and year giving at most
  about 150 steps.
- The readout counts dives that are not on the map, so it equals the
  Sites total plus the chip.
- The map filter changes when a drag pauses, not on every pixel.
- Play waits for the Sites read at each step.
- The slider never moves the camera, never shows the empty-state card,
  and resets when the Insights filter or the diver changes.
- The second group is read over the whole log, not within the first.
- Whichever group the first already is, is left out of the Group row.
- While comparing, size is the dives in either group and the Size by row
  is disabled.
- The comparison's classes have fixed breaks.
- The legend counts the second group's dives that are not on the map.
- Cells are two tile levels finer than the zoom, and sites beyond the
  tile grid's edge count in its edge row.
- Grid draws at order 16 and sits after Dive density in the panel.
- The totals box is on the map, not in the legend, and leaves out what
  the bottom panel covers.
- The View menu has a Default entry, and applying a view resets every
  layer it does not mention.
- A view keeps a pick as the diver made it, not as it resolved.
- A view name is at most 60 characters and unique ignoring case.
- The views list is read for the validated diver and guarded like step
  5's reads.
- The Records layer reads its records under the map filter through a
  provider of its own.
- The guard also catches a map read that reaches the Insights filter
  through a provider outside the map's files.
- Pickers list and resolve against the whole track, so a pick holds
  still while the slider moves.
- Only the Sites layer and the Grid hold their ruler; the other layers'
  sizes and shades are measured against the range.
- The time range is held as the dates asked for; the shown range is
  derived from the track.
- The second group's reads wait for their own filter's caches.

## Settled while building

Where this list and the text above differ, this list and the code are
right.

- **Reads are keyed by their diver, not stamped with it.** Each read this
  step adds, and the site totals and off-map ids it ties to their diver, is
  a provider family whose key holds the diver. A new diver is then a
  provider that never held the last one's dives, and a reload for the same
  diver keeps the map drawn. Stamping needs the value unwrapped, which
  drops the held value while it reloads: the map went blank on every
  filter change.
- **A picker's list is the whole track's, and so is what hangs on it.**
  While the range is narrowed, Buddies takes its list of buddies from the
  whole track, so the ring colors and the legend's names hold still too.
- **The strip is laid out under the map,** not over it, so the legend, a
  card and every framing need not know of it. Under a map less than 320 px
  high the corner buttons lie in a row.
- **Opening and refitting frame the whole track's sites,** whatever the
  range, so a map opened on a year without dives is not the whole world.
  Fit-all still frames what is shown.
- **Replacing a view another device has just deleted** saves the setup as a
  new view of that name.
- **The arrow keys** move the focused handle a step; the platform's
  two-handled slider takes focus and no keys of its own.
- **Dates on the strip** are in the diver's own date format. A strip that
  cannot read the dives says so, with a retry.
- **The No data row** is the one part of the Sites legend that can change
  while the range moves: a site drawn grey is always explained.
- **"Only Sites compares"** shows only while another layer is on.
- **The grid's figures** are white with a dark edge, and a cell is 72%
  opaque; the legend's swatches show the shade as it looks on the map.
- **The totals box keeps its place under the chip's row** while the range
  is narrowed, when the chip comes and goes.
- **The view the diver last picked or saved settles a tie.** Two views can
  have one setup and differ only in where they look, and one can be the
  opening setup somewhere else; without it the menu read "Default" right
  after "Red Sea wrecks" was picked.
- **A view is read as this build would have written it:** unknown layers
  and options dropped, missing ones at their start, so a view from any
  build reads as itself once applied. A view that cannot be read at all is
  not listed and never deleted.
- **Strings:** 46 new keys; the rest are the app's own.
