# Insights map, step 5: rings and arrows

Issue: #5870 (step 5 of 9). Builds on step 1
(`2026-12-18-insights-map-design.md`), step 2
(`2026-12-18-insights-map-measures-design.md`), step 3
(`2026-12-23-insights-map-records-design.md`) and step 4
(`2026-12-29-insights-map-places-design.md`). Targets v1.9.0.

## Intent

The Insights map shows where a diver has dived, what they recorded there
and the places around the diving. It does not yet show three things a
diver knows about a site only from going back to it: when in the year they
dive it, who they dive it with, and which way the water and the air move
there. Those are patterns over many dives, and each has a natural shape on
a map: a clock face of months, a ring of shares, an arrow.

Step 5 adds four layers for them. Each is one unit in the layer catalogue
and changes nothing about the page, the panel or the legend structure.

## Goals

- Four new layers, all off by default, in the "Your dives" section:

| Layer | Draws at each site |
| --- | --- |
| Seasons | A ring of twelve segments, one per calendar month, stronger for a busier month |
| Buddies | A ring split by buddy, or filled by the share of dives with one picked buddy |
| Current | Up to two arrows for the directions the current most often flowed toward |
| Wind | Up to two arrows for the directions the wind most often blew toward |

- A hint under the dive editor's Current Direction field that says what
  the direction means.
- Each layer says in its legend what it leaves out and says "None in this
  view" when it has nothing to draw, and says the same under its switch.
- Every speed follows the active diver's unit settings.
- It works for a 5-dive log with one buddy and one site and for a
  15,000-dive log with 2,000 sites and 1,500 buddies, on a phone and on a
  desktop.

## Non-goals

- Buddy groups in the buddy picker.
- Shading the month ring by anything other than dives (water temperature,
  visibility).
- A rose with an arrow for every direction. The card lists them all.
- Swell, tide or any other condition as an arrow.
- Forecast or outside data for current or wind (step 9). The layers draw
  what the diver's dives recorded.
- A time slider (step 6), sharing (step 8).
- Remembering which layers or options are on between launches (step 1's
  call).
- Any schema change or new setting.
- Rewriting current directions already logged.

## Anti-goals

- An arrow that states more than the log knows. Two arrows are a summary;
  the card gives the counts behind them.
- A ring or an arrow that covers another layer's mark or takes its tap.
- A site logged "no current" on every dive looking the same as a site with
  nothing logged.
- A direction read one way on the map and another way in the planner.
- One diver's buddies shown to another after a diver switch.

## Decisions made with the maintainer

1. **Seasons is a month ring**: twelve segments around the site, January
   at the top, clockwise. Not petals whose length varies, and not a colour
   choice on the Sites layer.
2. **Buddies is a split ring with a buddy picker.** By default the ring is
   split by buddy. Picking one buddy turns it into a ring filled by the
   share of the site's dives done with that buddy.
3. **Two arrows at most.** The most common direction, plus a second when
   it holds a quarter or more of the dives that have a direction.
4. **A logged current direction is the way the water flows toward.** The
   dive planner already defines a current that way
   (`planner/domain/entities/mission/current_vector.dart`). The legend
   states it.
5. **Rings and arrows sit around the site**, not as badges in places of
   their own. Rings hug the bubble, arrows start outside the rings.
6. **A site with no heading to draw gets a small round mark**, so it still
   opens its card.
7. **Merged sites combine.** When sites merge, their rings and arrows are
   drawn from the counts added together.
8. **Dives with no buddy get a pale arc** in the split ring, so the ring
   reads as shares of the site's dives.
9. **The dive editor gains the hint** "The way the water flows" under
   Current Direction.
10. **Four real layers** sharing one site-anchored helper (see
    Approaches).
11. **The site bubble's tap target becomes its circle**, so the ring
    around it can be tapped all the way round. The corners of a bubble's
    box stop opening the site.
12. **The buddy ring shares the Sites layer's category palette.** Each
    legend is headed by its layer's name, and the two marks are never the
    same shape.
13. **Sites merge sooner while two or more of these layers are on**, at
    80 px instead of 36, and further apart still when arrows are among
    them (see "Settled while building"). Chosen from renders of the built
    layers: with one ring on, neighbouring sites read well at 36 px;
    with all four, their bands were drawn over each other. One layer of
    arrows beside the site bubbles merges sooner too, so that no bubble
    covers the next site's arrow. The site bubbles merge at the same
    distance, so a ring stays on its bubble.

Proposed by the designer and not objected to:

- **A wind arrow flies downwind.** The weather fetch stores the direction
  the wind comes from (`weather_mapper.dart`), so a "North" wind draws an
  arrow pointing south. The legend says so, and the card names the wind by
  where it comes from, as the rest of the app does.
- Current and wind are two layers, each with its own switch, arrow style,
  legend and card.
- The four layers follow the Insights filter through their dives and count
  only dives that statistics count.
- Buddies are counted as the Top buddies ranking counts them.
- With the Sites layer off, a ring draws around a small dot.
- Bands close up when a layer is off.
- Arrow thickness steps with strength.

## Approaches

Three ways of building it were considered.

1. **Four real layers that share one site-anchored helper (chosen).** Each
   of the four is one `InsightsMapLayer` in `kInsightsMapLayers` with its
   own read, provider, legend and card. A shared widget does what they
   have in common: it takes the Sites layer's site list and merge
   settings, so a merged ring sits on its merged bubble, and works out
   each mark's band. The cost is that these are the first layers that
   read another layer's option (the Sites layer's "Size by").
2. **The Sites layer draws them.** The four entries are only switches and
   the bubble paints its own decorations. Alignment is free, but nothing
   draws with the Sites layer off, and each of the four edits the Sites
   layer's files, which breaks the rule that a layer is added in one
   place.
3. **One "site dressing" layer with four sub-switches.** One mark per site
   draws everything. One legend block and one card would then serve four
   unrelated subjects, and the four could not be switched or ordered like
   other layers.

The first was chosen because it keeps the catalogue rule and keeps the
layers working with the Sites layer off, and its one new dependency is
narrow and can be held by a test.

## What exists and is reused

- `InsightsMapLayer`, `kInsightsMapLayers`, `InsightsMapLayerGroup`,
  `MapLegendBlock`, `MapRecordCard`, `MapOptionSwitch`, `framePointsOf`,
  `toggleMapSelection`, `ClearMapSelection`, `openChartDives`.
- The Sites layer's data and sizing: `siteMapAggregatesProvider` (one row
  per site with a dive on the map under the filter), `siteMapPaintProvider`
  (`radiusOf`, `radiusOfMerged`), `kSiteBubbleMinRadius`,
  `kInsightsClusterMaxZoom`, and its merge distance (`_clusterRadius` in
  `sites_layer.dart`, 36 px, which becomes a shared constant).
- `WorldWrappedMarkerClusterLayer`, as the Sites layer and
  `ClusteredMarksLayer` use it.
- `InsightsRepository` part files with `_diveFilter`, `_siteOnMapSql`,
  `_diveIds`.
- The provider pattern of `insights_map_safety_providers.dart`: follow the
  Insights filter, tick on the layer's own tables, stay alive five
  minutes, wait for the filter's caches, and show a result only to the
  diver it was read for.
- `buddyLinkCountsSql` and `buddyLabel`, which the Top buddies ranking
  uses.
- `CurrentDirection`, `CurrentStrength`, `parseStoredEnum`, the
  `enum_currentDirection_*` and current strength strings.
- `UnitFormatter.formatWindSpeed`.
- `MapDataColors` (`categorical`, `other`, `outline`, `layerHues`).
- The species picker in `sightings_layer.dart` as the model for the buddy
  picker.

## Shared rules

### Which dives count

Every read goes through `_diveFilter(filter, alias: 'd')`, so it applies
the statistics scope (no planned dives, no dives excluded from statistics)
and the Insights view filter, and joins the dive's site under
`_siteOnMapSql`. That is the Sites layer's own scope, so a site has a ring
wherever it has a bubble and nowhere else.

A dive with no site, or with a site the map cannot draw, is not drawn by
any layer on this map; the page's "N dives aren't on the map" chip counts
and opens those dives already. Each of these layers also names, in its
legend, the part of its own data that such dives hold (see each layer).

### Where the marks sit

All four marks are centred on the site's position and drawn in bands
around its bubble, inside to outside:

```
bubble | Seasons ring | Buddies ring | arrows (Current, Wind)
```

- **The bubble's radius** is the Sites layer's: `radiusOf` for one site
  and `radiusOfMerged` for a merged mark, from the current "Size by". With
  the Sites layer off, the radius is `kSiteBubbleMinRadius` and the
  innermost layer that is on draws a small dot at the centre in its own
  hue, so a ring is never an empty hole. (The dot is drawn by the shared
  helper for whichever of the four is innermost.)
- **Bands close up.** A band exists only while its layer is on. With
  Seasons off, the Buddies ring hugs the bubble; arrows start outside
  whichever ring is outermost, or at the bubble with no ring on. Switching
  one of these four layers can therefore move the other three's bands;
  the centre never moves, and no other layer's mark moves.
- **Rings** are about 7 px thick with a small gap between bands. Every
  segment and arc has the white outline every mark on this map carries.
- **Arrows** are short: a shaft and a head, about 16 px in all, pointing
  outward from the outermost band. They turn with the map, since a
  bearing is geographic and the map can be rotated. The month ring does
  not turn: January stays at the top of the screen.
- **Lanes.** A Current arrow rides a few pixels to one side of its
  bearing's ray and a Wind arrow the same distance to the other, always,
  so the two never stack when they point the same way and neither jumps
  when the other is switched.
- **One mark per site.** The four layers' bands at a site are painted in
  one marker by the shared helper (see Merging), not in four markers
  stacked on one another.
- **Under the bubble and the marks around it.** The layers take draw
  orders 25 to 28, with Sites not dived moved to 29 and the Sites layer at
  30 (the catalogue test wants them unique), and the shared marker is drawn
  at the order of the lowest of the four that is on. So a bubble, a site
  not dived and every mark of a layer above (`MapMarkSlot`'s photos,
  planned ring, sightings, records flag, wish, near-misses, findings) is on
  top of them. Those marks may hide part of a ring or arrow; that is accepted,
  as they already sit on top of a large bubble. The trip and track lines
  (22, 24) run under the rings. A trip's name and a track's glyph belong
  to those lower layers, so an arrow pointing straight at one can draw
  over it; neither loses its tap (next point).
- **Taps, one site.** The mark takes a tap only on its ink: a ring on its
  band, an arrow on its shape and a small margin, the round mark and the
  centre dot on their circles. The ink that was hit decides which layer's
  card opens. A tap anywhere else in the marker's box is not taken, so it
  reaches a lower layer's mark or the map (which closes an open card).
  The Sites layer is above, so the bubble answers first.
- **The bubble's tap target becomes its circle.** Today a bubble takes
  taps over its whole square box (`SiteBubble`, a square of side twice
  the radius plus 8), which would leave a ring that hugs it tappable only
  in four thin strips. The bubble now takes a tap inside its circle and
  the 4 px around it, and nothing in the corners of its box, so the
  innermost ring can be tapped all the way round. A merged bubble's box
  is the cluster plugin's own target and stays square, but from the
  closest zoom in, where a tap on it spreads the sites, the ring or arrow
  ink inside that box answers first and opens its card. The bubble's circle
  and its count still spread the sites.
- **Taps, a merged mark.** The cluster plugin makes every merged mark's
  whole box one tap target (`cluster_widget.dart`), and nothing in its
  API removes that. So a merged mark of these layers is one target: see
  Merging for what a tap on it does.

### Merging

The four layers share one cluster layer, built by the helper and drawn
once, by whichever of the four is lowest in draw order among those that
are on; the other three's `buildMapLayer` draw nothing. It holds one
marker for every site the Sites layer draws, in the same order and with
the Sites layer's merge distance (36 px, or more for both while two or
more of the four are on, or one of arrows: see "Settled while building"),
whatever there is to draw there. A site
with nothing to draw gets an empty marker. So these layers and the Sites
layer merge the same sites at every zoom, and a merged ring is centred on
its merged bubble. One cluster layer instead of four also means one merge
pass over 2,000 sites, not four.

- **The site list** is the one the Sites layer builds from:
  `siteMapSitesProvider` while the Sites layer is on (its values carry
  the extras that "Size by" species or money need, so `radiusOf` gives
  the bubble's real radius), and `siteMapAggregatesProvider` while it is
  off (the radius is then the minimum and no extra is needed). Both hold
  the same sites in the same order.
- A merged mark is drawn from its members' counts added together: months
  add, buddy counts add, direction counts add, and the two-arrow rule and
  the strength step are worked out again from the sums.
- A merged mark none of whose members has anything to draw draws nothing.
- **A tap on a merged mark** zooms to its sites, as a merged bubble does
  (`InsightsMapFrame.zoomToBounds`), wherever in its box it lands. From
  `kInsightsClusterMaxZoom` in, where zooming can no longer part the
  sites, a tap on its ink opens one card for those sites together
  (`buildGroupCard`, of the layer whose ink was hit), and a tap off its
  ink does what a tap on the map does (closes an open card). These layers
  never spread a merged mark in place: a ring spread away from its bubble
  would say nothing.
- **When the Sites layer spreads a merged bubble** (a tap on it at the
  closest zoom fans its sites out), the merged ring and arrows stay where
  they are, around the shared position, and the spread bubbles carry
  none. This is accepted: it happens only for sites that share a
  position, at the closest zoom, and the spread is how each of those
  sites is opened. The merged ring still speaks for them together.

### Selection and cards

- A card opens from a tap on a mark's ink and closes as every card on
  this map does. The mark of the selected site is outlined in the theme's
  primary colour.
- Every card is a `MapRecordCard` titled with the site's name (or "N
  sites" for a group card), with the actions **View dives** (exactly the
  dives the card counted, through `openChartDives` with ids from a loader
  in the repository part file) and **Open site** (one site only).
- A card whose site has left the data returns `ClearMapSelection`.

### Legends and the panel

- Each layer has one `MapLegendBlock`.
- A layer with nothing to draw says "None in this view" in its legend,
  unless it has a count to give (see each layer), in which case it gives
  the count.
- Whatever a layer's legend says when it draws nothing, it also says
  under the layer's switch in the panel, in the same words (step 4's
  rule: a phone's legend starts closed, and an open card replaces it).
- The legend of Current and of Wind states which way an arrow points,
  always while the layer is on, and the same sentence sits under the
  layer's switch.
- Panel order within "Your dives": Sites, Dive density, Journey lines,
  **Seasons, Buddies, Current, Wind**, then Entry and exit points and the
  rest as they are.

### The active diver

Each read takes `currentDiverIdProvider`, the id the Sites layer reads
with, so a ring's counts are about the same dives as the bubble it
surrounds. Each layer's result is stamped with that id and is shown
through a guard that yields nothing unless it is the id now current (the
shape of `mapIncidentsShownProvider`, which compares the validated id
because near-misses are read with that one). A provider keeps its
last value while it re-reads and after a failed read, so without the
guard a ring would show the previous diver's buddies. The marks, the
legend, the card, the options and the framing all read the guarded value.
The picked buddy (session state) is cleared when the active diver changes
and whenever the buddy is no longer in the data.

## The layers

### Seasons

- **Read.** Rows of (site id, month 1 to 12, dives) for the dives in
  scope. The month is decoded exactly as the Seasonal chart decodes it
  (`getDivesBySeason`: `strftime('%m', dive_date_time / 1000,
  'unixepoch')`, the dive's wall clock), so a site's twelve counts add up
  to its dive count and the map's July is the chart's July.
- **Ring.** Twelve segments, January at the top, clockwise. A segment's
  strength is its month's dives against the site's own busiest month (a
  merged mark's own busiest month), in up to four tonal steps of one hue.
  A month with no dives is an outline only. Strength is relative to the
  site, not to the map, so a two-dive site and a thousand-dive site are
  both readable; the card gives the counts.
- **Card.** Facts: "120 dives in 11 months"; "Busiest: July, 22 dives";
  then the twelve months with their counts (a compact row each or a small
  bar chart; the builder's choice), months with no dives included.
  Actions: View dives, Open site.
- **Legend.** A small ring with January marked and the direction of
  reading; a strength strip "Fewer to more dives, of each site's busiest
  month". Nothing is left out: every dive on the map has a month.
- **Options.** None.

### Buddies

- **Who counts.** A buddy counts on a dive as the Top buddies ranking
  counts them: a `dive_buddies` row under `buddyLinkCountsSql` (anyone but
  an Other Diver), distinct dives per buddy. Names are `buddyLabel(name,
  suffix)`.
- **A buddy excluded from rankings** (`excluded_from_rankings`, meant
  for a placeholder such as someone whose name the diver forgot) is never
  named on the map: not coloured, not in the picker, not a row in a card.
  Their dives are buddy dives all the same, so they count under "Others".
- **Read.** Rows of (site id, buddy id, dives) for buddies not excluded
  from rankings, with their labels; per site, the distinct dives whose
  only counted buddies are excluded ones, as one unnamed count; and per
  site the number of dives with no counted buddy. One read serves both
  modes; picking a buddy reads nothing new.
- **Colours.** The seven named buddies with the most dives in the view
  get a colour each from `MapDataColors.categorical`, in rank order (ties
  by label). Every other buddy, and the unnamed count, is "Others"
  (`MapDataColors.other`). This is the Sites layer's rule for categories,
  and its palette: with the Sites layer coloured by a category, one
  colour can mean a buddy on the ring and a category on the bubble. Each
  legend block is headed by its layer's name, and the two marks are never
  the same shape.
- **Split ring (all buddies).** Arcs clockwise from the top in legend
  order: the coloured buddies, Others, then a pale arc for dives with no
  linked buddy. An arc's length is its count over the sum of all the arcs'
  counts. A dive with two buddies counts once under each, so the arcs are
  shares of the ring, not percentages of the site's dives; the card gives
  the true counts. A site all of whose dives have no buddy draws a full
  pale ring.
- **One buddy.** The ring is a pale track with one arc from the top,
  clockwise, as long as the share of the site's dives done with that buddy
  (dives with the buddy over the site's dives, a true share). The arc
  takes the buddy's colour, or the layer's own hue for a buddy who has
  none. A site with no dive with that buddy draws no ring.
- **A share too small to see.** An arc that stands for any dives is at
  least 4 px long, so the white edge around it never covers its color. In
  the split ring the other arcs give up the room in proportion.
- **Option.** "Buddy": All buddies (default), or one buddy. The list
  holds every buddy with a dive in the view who is not excluded from
  rankings, most dives first, and can be searched by typing, since it may
  hold 1,500 names. With no buddy in the view the row is disabled with the
  reason, as the Sites layer's empty choices are.
- **Card.** All buddies: "120 dives"; a row per named buddy at the site,
  most dives first, "Alex (Sydney): 60 dives", scrolling beyond five;
  "Others: 4 dives" for the unnamed count; "8 dives with no linked
  buddy". One buddy: "30 of 120 dives with Kim". Actions: View dives (the
  site's dives in scope for All buddies; the dives with the picked buddy
  for one buddy), Open site.
- **Legend.** All buddies: a swatch row per coloured buddy present, then
  Others and "No linked buddy" when present. One buddy: one swatch with
  the buddy's label and "Share of each site's dives". Notes: "N dives
  name a buddy only in text" and "N dives with a buddy have no site on
  the map".
- **"Only in text"** follows the Solo vs Buddy card, which already
  decides whether a dive's free-text buddy names someone: the columns of
  `soloVsBuddyColumnsSql` read per dive and
  `LegacyNameParser.namesSomeoneBeside` applied in Dart, so a text of
  "None" or "solo", or one that only repeats a linked person, is not a
  buddy here either. Such a dive draws in the "No linked buddy" arc; the
  note says how many of that arc's dives did name someone.
- **Nothing to draw.** One buddy with no dive in the view: the count
  notes if any, else "None in this view". All buddies draws whenever a
  site does.

### Current

- **A dive's reading**, from `current_direction` and `current_strength`:
  - *a heading*: the direction is one of the eight compass points. The
    heading is that point: the way the water flows toward.
  - *none*: the direction is "None", or there is no direction and the
    strength is "None".
  - *variable*: the direction is "Variable".
  - *strength only*: no direction, and a strength of light, moderate or
    strong.
  - *not recorded*: neither column holds a value this build knows.
- **Read.** Rows of (site id, direction, strength, dives), grouped in
  SQL, for dives in scope with either column set. The rest is pure Dart.
- **Arrows.** Among a site's dives with a heading: the most common
  heading draws the first arrow. The second most common draws a second
  arrow when it holds at least a quarter of those dives. Ties go to the
  heading that comes first clockwise from north. An arrow points at its
  heading.
- **Thickness.** Three steps for light, moderate and strong, from the
  most common recorded strength among that heading's dives (ties to the
  stronger). A heading with no strength recorded, or only "None", draws
  at the lightest step, and the card says the strength was not recorded.
- **The round mark.** A site with a reading of none, variable or strength
  only on at least one dive, and no dive with a heading, draws a small
  hollow circle in the layer's hue at the top of the arrow band. It does
  not turn with the map.
- **Card.** Facts: "Current recorded on 75 of 120 dives"; a row per
  heading, most dives first, "North-East: 40 dives, mostly moderate"
  ("North: 10 dives, mostly strong (strength recorded on 1)" when not all
  of them have one);
  then "None: 20 dives", "Variable: 3 dives", "Strength only: 2 dives"
  when present. Actions: View dives (the dives with any reading), Open
  site.
- **Legend.** An arrow swatch with "Arrows point the way the water
  flows"; the three thickness steps with the strength names; the round
  mark with "No single direction"; "Up to two directions per site. Tap an
  arrow for all of them." Notes: "N dives in this view have no current
  recorded" and "Current on N dives with no site on the map isn't drawn".
- **Nothing to draw.** The notes, which then say why; "None in this
  view" only when there is no dive in the view at all.
- **Options.** None.

### Wind

As Current, with these differences.

- **A dive's reading**, from `wind_direction` and `wind_speed`: a heading
  when the direction is one of the eight points; *calm* when the
  direction is "None", or the speed is 0 whatever the direction (the
  weather lookup stores a direction for still air, and never "None");
  *variable* when it is "Variable"; *speed only* with a speed and no
  direction; else not recorded.
- **Heading.** The stored direction is where the wind comes from. The
  arrow points the opposite way, downwind. Headings are counted and
  named by the stored direction ("North: 31 dives"), and only the drawing
  is turned.
- **Read.** Rows of (site id, direction, dives, sum of speed, dives with
  a speed, dives with a speed of 0), so a mean speed can be formed for one
  site and for merged sites.
- **Thickness.** Three steps from the mean speed of that heading's dives,
  at fixed bounds in m/s taken from the Beaufort scale (up to a gentle
  breeze, up to a fresh breeze, above). The legend gives the bounds in
  the diver's wind speed unit. A heading with no speed recorded draws at
  the lightest step and the card says so.
- **Arrow style.** A hollow head and a thinner shaft in the Wind hue, so
  Current and Wind differ in shape and not in hue alone.
- **Card.** "Wind recorded on 110 of 120 dives"; a row per stored
  direction, "North: 31 dives, 14 km/h on average" in the diver's unit,
  with how many dives the speed was recorded on when not on all;
  "Calm", "Variable" and "Speed only" rows when present.
- **Legend.** "Arrows point the way the wind blows. A north wind points
  south."; the three steps with their bounds; the round mark; the same
  notes with "wind" for "current".

## Colours and marks

- New fixed hues in `MapDataColors`, each in `layerHues`: `seasons` (with
  its lighter tonal steps), `buddies` (the one-buddy arc and the centre
  dot), `current`, `wind`. `map_data_colors_test.dart` requires every
  layer hue to be opaque, distinct from the others and from the Sites
  default, and at least 3:1 against the white outline; its pinned counts
  are updated. Every tonal step of `seasons` keeps 3:1 against the white
  outline, so the faintest month with dives is still visible, and an
  empty month is an outline, not a tone.
- The pale "no buddy" arc and the one-buddy track are the white outline
  colour at reduced strength with a hue edge; they are not layer hues.
- No new `MapMarkShape` and no new `MapMarkSlot` place: these marks are
  painted by the shared helper's painters, not by `MapMark`.

## The dive editor hint

`diveLog_edit_hint_currentDirection`: "The way the water flows". Shown as
the helper text of the Current Direction field wherever a dive's
environment is edited (`dive_environment_fields.dart`, and the bulk
editor if it shows a helper for its fields; the builder follows each
editor's own pattern). Nothing about the stored value changes.

## Data and code layout

- `insights_repository_map_rings.dart`: a new part file of
  `InsightsRepository` with the four reads, their dive id loaders (a
  site's dives in scope; with one buddy; with a current reading; with a
  wind reading) and the legend counts. Each read that touches `dives`
  goes through `_diveFilter`, and the file joins the stats-scope census.
  A change stream for `dive_buddies` and `buddies` if
  `watchInsightsChanges` does not already tick on them (it does for the
  buddy tables today; the builder checks).
- `lib/features/insights/domain/map/map_ring_records.dart` and
  `map_arrow_records.dart`: the row types and the pure rules. Adding
  months; strength steps; ranking and colouring buddies; arc lengths; a
  dive's current and wind reading; the two-arrow rule; typical strength
  and mean speed; combining for a merged mark. Tested without a
  database.
- `insights_map_ring_providers.dart` and
  `insights_map_arrow_providers.dart`, on the safety providers' pattern,
  each stamped with its diver and read through a guard.
- `presentation/map/layers/site_anchored_layer.dart`: the shared helper.
  It watches the site list, the Sites paint and which of the four layers
  are on; builds one marker per site and the merged marks; works out the
  bands; and asks each layer that is on for a painter for one site's or
  one merged mark's data, for its hit test and for its tap handlers. Each
  layer's `buildMapLayer` returns the helper, which draws only when that
  layer is the lowest of the four that are on.
- `site_bubble.dart`: the bubble's tap target becomes its circle. Painters live beside it
  (`site_ring_painters.dart`, `site_arrow_painters.dart`).
- One file per layer under `presentation/map/layers/`
  (`seasons_layer.dart`, `buddies_layer.dart`, `current_layer.dart`,
  `wind_layer.dart`). A layer over about 400 lines splits its card or
  legend into a file beside it.
- `watchFramePoints` for each layer: the positions of the sites it draws
  a mark at.

## Strings

About 60 new keys in all 12 locales, with every plural form the language
has. Existing strings are reused where they say the same thing in the
same context: View dives, Open site, the compass point names, the current
strength names, the month names from the locale's date symbols, "Other".

## Testing

Tests are written first.

- **Domain:** month counts add and step; a site with one month; ranking
  buddies with ties, with more than seven, with one excluded from
  rankings; arc lengths with a dive under two buddies and with dives with
  no buddy; the one-buddy share; each current and wind reading, including
  a direction this build does not know; the two-arrow rule at the quarter
  boundary, with a tie and with one heading; typical strength ties; mean
  speed over merged sites; the downwind turn.
- **Repository** (in-memory database): each read under scope, diver and
  filter; a planned dive, a dive excluded from statistics, a dive with no
  site, a site with bad coordinates; the month of a dive near midnight at
  a month's end matches `getDivesBySeason` for the same data; an Other
  Diver link is not a buddy; a buddy linked twice on one dive counts
  once; the text-only count; the id loaders return exactly the dives a
  card counted.
- **Scale:** each read under a second on a 15,000-dive log with 2,000
  sites and 1,500 buddies, as step 4's scale test does.
- **Widget**, per layer: mark, merged mark, legend rows and notes, the
  words under the switch, card, group card at the closest zoom, empty,
  error with Retry, the buddy picker and its search.
- **Placement:** a merged ring is centred on its merged bubble at several
  zooms, with all four layers on and in one-buddy mode; bands close up
  and open as layers switch; a tap on a bubble under a ring opens the
  site; a tap on a mark placed around the site (a photo count, a planned
  ring) opens that mark's card with all four layers on; a tap in the
  empty corner of a ring's box reaches the map; the arrows turn with a
  rotated map and the month ring does not.
- **Diver switch:** after the active diver changes, and when the new
  read fails, no ring, legend or card shows the previous diver's data,
  and the picked buddy is cleared.
- **Ends of the range:** one site with one dive; 2,000 sites with all
  four layers on build and merge; a long buddy label and a long site name
  on a 360 px phone; 2x text; a right-to-left locale (the ring still
  reads clockwise from the top).
- **Guards:** catalogue test, the palette contrast test, the stats-scope
  census, the l10n guards.

## Left to the builder

- Exact band thicknesses and gaps, arrow size, lane offset, hue values
  and tonal steps, within the rules above.
- The Beaufort bounds used for the wind steps.
- Whether the Seasons card lists months as rows or as a small chart.
- The buddy picker's widget, following the species picker where it fits.
- Screenshots: before and after of the layers panel and the dive editor
  field, and each new layer, light and dark, phone and desktop, rendered
  headlessly as steps 1 to 4 were.

## The designer's own calls

- Strength in the month ring is relative to each site's own busiest
  month.
- A buddy excluded from rankings is never named on the map; their dives
  count under Others.
- A dive whose buddy is named only in text draws as no linked buddy and
  is counted in a legend note, by the Solo vs Buddy card's own rule.
- The four layers are painted in one marker per site by one shared
  cluster layer.
- Draw orders 25 to 28; the rings sit above the trip and track
  lines.
- When the Sites layer spreads a merged bubble at the closest zoom, the
  merged ring stays at the shared position.
- The reads take the id the Sites layer reads with, not the validated
  one.
- Ties between headings go clockwise from north.
- A heading with no strength or speed recorded draws at the lightest
  step.
- A "strength only" or "speed only" reading counts toward the round mark
  and the card, not toward an arrow.
- These layers never spread a merged mark in place; at the closest zoom
  a merged mark opens one card for its sites.
- With the Sites layer off, the innermost layer draws a centre dot.
- The four layers sit after Journey lines in the panel.

## Settled while building

- **The merge distance depends on how many of the four are on.** See
  decision 13. `siteClusterRadius` holds the rule for the Sites layer and
  for these, so the two cannot drift apart.
- **Sites merge across the date line as anywhere else.** The cluster
  plugin works on one flat world and never merges over its edges, which
  are at 180 degrees. The Sites layer and these count their longitudes
  from a centre (`worldCentreFor`) that puts the edges in the widest gap
  between the log's sites instead. That gap is over the date line in most
  logs, and then nothing moves. Only a log with sites all round the world
  has an edge near any of them.
- **One layer of arrows beside the bubbles has the same rule**, without
  the least of 80 px: 100 px with bubbles of 28 px. At 36 px a large
  bubble could cover the whole arrow of a site 45 px away, and a tap on it
  opened the wrong site. With the Sites layer off, one layer of arrows
  stays at 36.
- **The legend's wind steps are worded as the arrows are drawn**: below
  the first bound, from it to below the second, and the second or more. A
  speed of exactly a bound has the thicker arrow.
- **With arrows in a stack, it is the width of the largest mark**, and 80 px
  at least: 136 px with all four on, 118 with one ring and one arrow layer,
  100 with Current and Wind. At 80 px an arrow of one site could lie
  exactly under an arrow of the next (all four on, bubbles of 28 px, sites
  112 px apart), and its card could not be opened at that zoom. Overlapping
  rings keep parts that can be tapped, so two rings alone stay at 80. With
  bubbles of the same size, or the Sites layer off, marks are smaller and
  sites stay apart longer.
- **The closest zoom follows the merge distance.** A tap on merged sites
  zooms in as far as 14, or 16 while sites merge sooner, and only from
  there opens them together (`siteClosestZoom`). At 14 alone, two sites
  500 m apart would have stayed merged however often they were tapped.
- **A tap on merged sites always comes in by a zoom level at least**,
  until the closest zoom. Sites merged sooner can span more than the room
  the fit keeps on a short map (a phone on its side), where the fit alone
  would not zoom in and the tap did nothing.
- **These layers do not depend on the Sites layer's measure.** When what
  "Size by" or "Color by" reads fails to load, no bubble is drawn, and the
  rings and arrows draw as with the Sites layer off.
- **A merged mark with nothing to draw has no size.** The plugin makes its
  whole box a tap target, so an invisible one would take taps meant for
  the map, or for a ring or an arrow beside it.
- **Arrows start at least 22 px from the site while Current and Wind are
  both on.** The lanes keep two arrows apart when they point the same
  way. Nearer than this, those of neighbouring bearings cross.
- **A screen reader is offered each layer at a mark by name**, since the
  layers share one mark and a tap by ear cannot pick a band.
- **The buddy dialog gives its title and button up to the list** when
  there is little height, as on a phone on its side with the keyboard
  open.
- **Round marks sit side by side.** Current's is a little left of the top
  and Wind's a little right of it. On one spot, the one drawn last would
  hide the other at a site with both and no heading in either.
- **The centre dot belongs to the innermost layer with something to draw
  at that site.** A dot of a layer with nothing there (the buddy ring in
  one-buddy mode) would open an empty card.
- **The buddy ring stays upright too**, so its arcs read from the top of
  the screen on a rotated map, as the month ring does.
- **"No current recorded" counts the whole view**, dives with no site on
  the map included, because the note says "in this view". The wind note
  does the same.
- **The buddy picker is a searchable dialog.** The species picker's menu
  lays out every entry before it opens, which 1,500 buddies would make
  slow.
- **A failed read is said at the switch too**, in the legend's words.
- **A selected arrow keeps its white edge**, with the theme's color
  outside it. The theme's blue against the arrow's own made a light
  current look strong.
- **The dive editor hint is a caption under the row**, as Exposure
  protection has on the same card. The bulk editor shows no captions on
  its fields and has none.
