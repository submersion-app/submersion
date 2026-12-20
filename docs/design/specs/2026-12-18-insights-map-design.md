# Insights map

Date: 2026-12-18. First version targets v1.8.9.

## Intent

Insights shows a diver's history as lists and charts. Some questions only make
sense on a map: where do I dive most, how deep is it there, how did I get from
one place to the next. The Dive Log has one map (site pins and a heat map
toggle), and photos, tracks and species sightings each have a map of their
own, but none of them can be combined and none follows the Insights filter.

The Insights map is an exploration tool. The diver switches on layers, each
drawing one aspect of their data, and reads them against each other and
against things that only exist on a map (depth contours, nautical charts).
It is not a second pin map.

This is a program of nine pull requests. This document designs the first in
full and records the other eight as a backlog. Each later step gets its own
short design when its turn comes.

## Goals (first version)

- A Map category in Insights that follows the Insights filter and saved
  groups, like every other Insights page.
- A layer catalogue: adding a layer means adding one unit, with no edits to
  the page, the panel or the legend.
- Three layers: Sites (one bubble per site, sized by one thing and coloured
  by another), Dive density, Journey lines.
- A layers panel that also holds the map style and chart overlays, so the map
  has one place for everything drawn on it.
- A legend for every active layer.
- Tapping a site opens exactly the dives it counted.
- Dives that cannot be drawn are counted and reachable, never silently
  dropped.
- Works for 5 dives at 2 sites and for 15,000 dives at 2,000 sites, on a
  phone and on a desktop.

## Non-goals (first version)

- Remembering layer choices between launches. They last for the session, as
  the Insights filter and chart settings do. Saved map views (step 6) are the
  way to keep a setup.
- Anything in steps 2 to 9 of the backlog.
- Any change to the Dive Log's activity map, or to the photo, track and
  species maps.
- Placing a dive by its own entry GPS fix. In this version a dive is placed
  by its site. Entry and exit points are a step 3 layer.
- Controls for the heat map's radius and opacity.

## Anti-goals

- A map that only repeats what the Dive Log map shows.
- A layer that needs the page, panel or legend edited to exist.
- Colour as the only way to read a value. Every coloured mark has a legend
  entry and a tap card that states the value.
- A dive that vanishes because it has no coordinates.
- A map that loads every dive into memory, or stalls on a large log.

## Constraints

- Statistics rules apply. Every query goes through the repository's
  `_diveFilter`, which applies `DiveStatsScope` (drops planned dives and
  dives excluded from statistics) and the Insights view filter.
- Durations read `measuredRuntimeSecondsSql`. Bottom time never counts as
  runtime (issue #3304).
- Units follow the active diver's settings (`UnitFormatter`).
- Colours, type, spacing and radii come from the APIs in
  `docs/developer/ui-conventions.md`. Colours drawn over map tiles are fixed
  hues in their own palette, as `MapTrackColors` is.
- No schema change and no new setting.
- World maps scroll across the date line. Clustered markers use
  `WorldWrappedMarkerClusterLayer`; fits use `MapCameraAnimator`.
- Files stay under 800 lines. `insights_repository.dart` is already large, so
  new queries go in a new part file.

## Approaches

Three ways of building it were considered.

1. **A layer catalogue (chosen).** Each layer is one unit that knows how to
   fetch its data under the Insights filter, how to draw itself, what its
   legend says and what options it offers. The page, panel and legend are
   written once and read the catalogue. Data comes from SQL aggregates, one
   row per site. More structure up front than three layers need, but every
   later step plugs in without touching shared code.
2. **Grow the Dive Log's activity map.** Add switches to
   `DiveActivityMapPage` and mount it in Insights. Quickest first version.
   That page is tied to the dive list's filter and list pane, builds its heat
   map from fully loaded dives, and every later layer would edit the same
   file, which passes the 800-line limit by step 3.
3. **A free-form builder.** Pick any field and any drawing style. Most
   combinations are meaningless, legends become guesswork, and layers that
   are not "a field per site" (tracks, country shading, sea temperature) do
   not fit.

The catalogue was chosen because the program is nine steps long and its cost
is dominated by how cheap the fiftieth layer is, not the third.

## Where it lives

- A new Insights category with id `map`, third in the list after Overview and
  Connections. Title "Map". It has its own icon and accent like the other
  categories.
- Route `/insights/map`. On a phone the category tile pushes it as a page
  with the Insights filter bar and filter action (`InsightsFilteredScaffold`
  or an equivalent that lets the body fill the height without scrolling).
- On desktop it is the detail pane of the Insights master-detail page
  (`InsightsMapPage(embedded: true)`), like the other categories.
- Code lives in `lib/features/insights/` (it is Insights data), using the
  widgets in `lib/features/maps/`.

## The screen

Desktop, panel open:

```
+-----------+----------------------------------+-------------+
| Overview  |  [3 dives aren't on the map]  (L)| Layers      |
| Connect.  |                               (N)| Your dives  |
| Map       |        O        o                |  Sites   [x]|
| Gas       |    O       .                     |   Size by   |
| ...       |                                  |   Colour by |
|           | +legend---+                      |  Density [ ]|
|           | | Max depth|                     |  Journey [ ]|
|           | | ##### 8-62 m                   | Map         |
|           | | Size: dives                    |  Style      |
|           | +---------+                      |  Overlays   |
+-----------+----------------------------------+-------------+
```

`(L)` is the Layers button, `(N)` the compass (shown only when the map is
rotated). Phone, sheet pulled up:

```
+--------------------------+
| <- Map           filter  |
| All dives v              |
|      O        o          |
|   O      .           (L) |
| +legend+                 |
+--------------------------+
| ==  Layers               |
| Sites                [x] |
|   Size by   Dives      v |
|   Colour by Max depth  v |
+--------------------------+
```

Parts:

- **Map.** `FlutterMap` in a `TrackpadZoomMap`, with
  `SubmersionMapLayers(overlays: MapOverlayScope.all)`, rotatable, world
  camera constraint, attribution, the same zoom limits as the Dive Log map.
- **Corner controls**, top right: a Layers button that opens or closes the
  panel, a fit-all button, and the compass. The standard `MapLayersButton`
  menu is not shown on this map; its contents are in the panel.
  `test/architecture/map_style_switcher_adoption_test.dart` requires one
  `MapCornerControls` per pannable map, and that widget always builds
  `MapLayersButton`. So `MapCornerControls` gains a way to swap the layers
  button for a caller's own and to add a fit-all button. The guard keeps
  holding with no allowlist entry.
- **Not-on-map chip**, top left, when at least one dive in scope cannot be
  drawn.
- **Legend**, bottom left.
- **Site card**, bottom, when a site is selected.
- **Layers panel.** Docked at the right of the map when the map pane is wide
  enough to keep the map usable (builder picks the breakpoint; about 280
  wide), open by default there, and collapsible. Otherwise a panel over the
  lower part of the map, closed by default and opened by the Layers button.
  It is not a draggable sheet: a mouse cannot pull one up, and the same panel
  serves a phone and a narrow desktop window. In both forms the map stays
  visible and redraws live as controls change; the panel is not modal.

## Layer catalogue

A layer is one object. Sketch of the contract (names are the builder's):

```dart
abstract class InsightsMapLayer {
  String get id;                       // stable: 'sites', 'density', 'journey'
  InsightsMapLayerGroup get group;     // panel section; 'yourDives' for now
  bool get onByDefault;
  int get drawOrder;                   // lower draws underneath
  String title(AppLocalizations l10n);

  /// flutter_map children for this layer.
  List<Widget> buildMapLayers(BuildContext context, WidgetRef ref);

  /// Panel rows shown under the switch while the layer is on, or null.
  Widget? buildOptions(BuildContext context, WidgetRef ref);

  /// Legend block, or null.
  Widget? buildLegend(BuildContext context, WidgetRef ref);
}
```

- The catalogue is one list of layers. The page draws the enabled layers in
  `drawOrder`; the panel lists them by group with a switch each; the legend
  stacks the blocks of the enabled layers.
- Each layer watches its own data providers, so a layer that is off fetches
  nothing.
- Each layer owns its option state in its own provider.
- Which layers are on is one session-only provider holding a set of ids,
  seeded from `onByDefault`.
- Draw order, bottom to top: Dive density, Journey lines, Sites.
- Opening state: Sites on, Density off, Journey lines off.

A catalogue test asserts ids are unique and every layer has a title, so a new
layer cannot be half-registered.

## Data

New part file `insights_repository_map.dart`. All queries take `diverId` and
the Insights `DiveFilterState`, and use `_diveFilter(filter, alias: 'd')`.

A dive is **on the map** when it has a site whose latitude and longitude are
both present and in range (-90 to 90, -180 to 180).

1. **Site aggregates.** One row per site that has at least one dive on the
   map:
   - site id, name, latitude, longitude
   - dive count
   - total measured runtime in seconds, and how many dives had one
   - deepest: `MAX(max_depth)`
   - average depth: sum and count of `avg_depth` over dives that have it
   - water temperature: sum and count
   - rating: sum and count of the dive's own rating
   Sums and counts are returned, not means, so that merged bubbles can
   combine sites correctly.
2. **Category counts** for one category at a time: rows of (site id, key,
   dive count). Fetched only for the category chosen in Colour by.
   - Dive type: keys are dive type ids from `dive_dive_types`; a dive with
     several types counts once under each.
   - Gas: `diveGasClassSql` (air, nitrox, trimix).
   - Circuit: `dive_mode`.
   - Entry: the dive's effective entry method, as the entry method
     distribution reads it (`singleSiteEntryMethodSql` fallback).
   - Water type: `diveEffectiveWaterTypeSql`.
   - Visibility: the band keys the Insights visibility card emits
     (`VisibilityBandSql`, on the dive's trip scale or its water type's), so
     a measured distance, a range and a legacy value are all read the way the
     rest of Insights reads them. Visibility is a category here, not a
     measure, because no reader in the app turns a range or a legacy value
     into one number.
   A dive with no value for the category counts under a "no value" key.
   Category queries use the same plain scope as the site aggregates, so a
   site's category counts always add up to its dive count. For Gas, a dive
   excluded from gas statistics and a gauge dive count under "no value".
3. **Journey pairs.** Over on-map dives in date order, drop a dive whose site
   equals the previous dive's site, then count each unordered pair of
   consecutive sites: (site a, site b, trips, most recent trip date). Done in
   SQL with a window function so the result is one row per pair, not one per
   dive. A dive that is not on the map is skipped and its neighbours are
   joined.
4. **Not-on-map dive ids.** Dives in scope that are not on the map.
5. **Dive ids for one site**, for the tap-through.

Providers follow the existing Insights pattern, so data refreshes when dives
change and when the filter changes. `_keepAliveWithExpiry` is private to
`insights_providers.dart`, which is already near its size limit; new
providers go in their own file and use the equivalent in
`my_role_providers.dart` (`watchInsightsChanges(filter:)`, `retainFor`,
`awaitInsightsFilterCaches`).

## Sites layer

One bubble per site. Two options.

**Size by:** Dives (default), Time underwater, Same size.

**Colour by:**

- Measures: Deepest depth, Average depth, Water temperature, Rating.
- Categories: Dive type, Gas, Circuit, Entry, Water type, Visibility.
- One colour (default).

Rules:

- **Size.** Bubble area is proportional to the value (radius follows the
  square root). Radius runs between a fixed minimum and maximum, scaled to the
  largest site in the loaded data, not the visible area, so bubbles do not
  resize while panning.
- **Colour, measure.** Sites are sorted into up to five classes by quantile
  over the sites that have a value, so the colours stay spread whether the
  log has 5 dives or 15,000. Fewer distinct values give fewer classes. One
  sequential ramp for all measures, in `MapDataColors` beside
  `MapTrackColors` (fixed hues, because map tiles do not follow the theme),
  chosen to be
  readable for colour-blind divers and over satellite, light and dark
  basemaps. A site with no value for the measure draws in a neutral "no data"
  colour.
- **Colour, category.** A site takes its most common recorded key; ties go
  to a fixed key order. "No value" never competes: a site draws in the
  neutral "no data" colour only when none of its dives has a value. The seven
  most common recorded keys across the data get a colour each; the rest share
  "Other". "No value" is outside those seven. Gas uses the app's existing
  air, nitrox and trimix hues. Visibility colours its four bands in order,
  poor to excellent, on the sequential ramp, and its other keys (a range
  spanning bands, legacy values) share "Other". The remaining categories use
  one categorical palette in `MapDataColors`.
- **Outline.** Every bubble has an outline in the theme's surface colour so
  it reads over any basemap.
- **Each measure declares how it combines**: add (dives, time), maximum
  (deepest), or mean weighted by the number of dives that have a value
  (average depth, temperature, visibility, rating). Categories combine by
  adding their counts and taking the most common key again.
- **Zoomed out.** Nearby sites merge into one bubble through
  `WorldWrappedMarkerClusterLayer`. The merged bubble is drawn like a site
  bubble from the combined values, with a small badge giving the number of
  sites. Its radius may exceed the site maximum up to a fixed cap. Tapping it
  zooms to its sites. The cluster radius is small enough that sized bubbles
  stay separate at regional zoom.
- **Tap a site.** A card at the bottom shows the site name, its dive count
  and time underwater, and the value behind the current colour choice (for a
  category, the top keys with their counts). Two actions: View dives, which
  opens the dive list on exactly that site's dives in scope through
  `openChartDives`, and Open site, which pushes the site's page. Tapping the
  map closes the card.
- **Legend.** A colour block (the measure name with its class boundaries in
  the diver's units, or the category name with its keys) and a size block
  (three reference circles with values). No colour block for One colour; no
  size block for Same size.

## Dive density layer

The existing `HeatMapLayer`, fed from the site aggregates with each site
weighted by its dive count, at the layer's default radius and opacity. It has
its own state and does not share the Dive Log map's heat map settings. Legend:
a low-to-high strip. No options.

## Journey lines layer

One line per pair of sites from the journey pairs query.

- Width grows with the number of trips between the two sites, within a fixed
  range.
- Opacity follows how recently the pair was last travelled: the newest is
  strongest, the oldest faintest.
- Lines are straight on the map. A line whose ends are more than half the
  world apart is drawn the short way across the date line.
- Legend: one line of text explaining width and fading. No options.

## Layers panel

- Section "Your dives": one row per catalogue layer with a switch; while a
  layer is on, its options sit under it.
- Section "Map": the map style radio list and `ChartOverlaySwitches`, the
  same controls and the same synced settings as the standard layers menu. The
  radio list is extracted from `MapLayersButton` into a shared widget so both
  use one implementation.
- Standard switches, radio rows and pickers, so it works with a keyboard and
  a screen reader.

## Not-on-map chip

"N dives aren't on the map." Tapping it opens those dives through
`openChartDives`. Hidden when N is 0.

## State and camera

- Session-only providers: enabled layers, size choice, colour choice, panel
  open, selected site. Nothing is written to settings or the database.
- The map opens fitted to every site in scope. When the Insights filter or
  group changes, the map refits to the new set and clears the selected site.
- A fit-all button returns to that framing.

## Edges

- **No dive on the map.** The world view with an empty-state card that says
  dives appear here once their sites have coordinates; the chip still links
  to the dives that are not drawn.
- **One site, or every site with the same value.** One class in the legend;
  the fit uses a sensible maximum zoom.
- **Thousands of sites.** One aggregate query; merged bubbles keep the marker
  count on screen low; the marker list is rebuilt only when the data or the
  two choices change.
- **Long site names** are cut with an ellipsis in the card.
- **Semantics.** Each bubble is a button labelled with the site name, dive
  count and the current colour value. A merged bubble is labelled with its
  site count.
- **Light and dark.** Cards and panel use theme surfaces; data colours are
  fixed hues checked against both.
- **Strings** go in the ARB files in every locale the project keeps.

## Testing

Tests are written first.

- **Domain (pure Dart):** quantile classes (few values, ties, one value),
  the size scale, combining site values for each rule, most-common-key with
  ties and with "no value" present, picking the top seven keys.
- **Repository (in-memory database):** site aggregates honour the diver, the
  filter, planned and excluded dives, and missing or out-of-range
  coordinates; sums and counts skip nulls; each category's counts, including
  the "no value" key, a dive with several types, visibility bands for all
  three stored shapes, and gas-excluded dives under Gas; journey pairs collapse
  repeat visits, skip unplaced dives and count both directions as one pair;
  not-on-map ids; ids for one site.
- **Catalogue:** ids unique, every layer titled.
- **Widgets:** switching a layer adds and removes its map layer and legend
  block; the two pickers change the legend; the panel docks on a wide pane
  and is a sheet on a phone-sized one; tapping a site shows the card and View
  dives calls the tap-through; the empty state; the chip appears only when
  needed. Map tiles are stubbed the way the existing map widget tests do it.

## Left to the builder

- Names, file split and provider shapes under `lib/features/insights/`.
- The docking breakpoint, panel width, radius limits, cluster radius, line
  widths and opacities.
- The exact ramp and palette values, within the constraints above.
- Whether the phone page reuses `InsightsFilteredScaffold` or needs a variant
  for a non-scrolling body.
- The category's icon and accent.

## Backlog

Agreed order. Each row is one pull request with its own short design.

| Step | Theme | Items |
| --- | --- | --- |
| 1 | The map and core layers | This document |
| 2 | More measures and categories | Spending, species richness, first visit and recency, this year against last, tide state, tags and custom fields, training, gear footprint |
| 3 | Other records | Species sightings, photos, photo density, GPS tracks and underwater routes, entry and exit points, underwater coverage, records and extremes, planned dives, trips and liveaboard routes |
| 4 | Places around the diving | Dive centres, gas fills, emergency chambers with distance rings, wish list and undived sites, incidents and safety findings, site landmarks |
| 5 | Rings and arrows | Seasons, buddies, current and wind arrows |
| 6 | Time and comparison | Time slider, compare two groups, grid cells, area totals, saved map views |
| 7 | Regions | Countries shaded, seas and oceans shaded, region totals as labels, climate bands, maritime borders, travel arcs from home (needs a home location setting) |
| 8 | Sharing and surfacing | Share as an image, tour, side-by-side maps, dashboard panel, map observations |
| 9 | Outside data | Marine protected areas first (ProtectedSeas is already a source in `lib/features/reef`), then sea surface temperature, monthly sea temperature norms, charted wrecks, species ranges, coral reef extent, prevailing ocean currents. Each needs a licence check and an attribution |

Considered and declined: Milestones (pins for dive 100, 500, 1,000).

Tracking: the umbrella issue #5870 holds this table. Step 1 is issue #5871,
which its pull request closes, and refers to the umbrella.

## Decisions

Made by the maintainer:

- The map is an exploration tool with several layers on at once, in Insights.
- The backlog above and its order.
- Layer controls live in a panel: docked on desktop, a sheet on a phone.
- Sized bubbles, colour by measure and colour by category are one Sites layer
  with Size by and Colour by.
- Layer choices last for the session only.
- Built as a layer catalogue.

Proposed by the designer and not objected to:

- It follows the Insights filter and saved groups.
- Map style and chart overlays move into the panel on this map.
- The Map category sits third in the list.
- The starter lists for Size by and Colour by.
- A site with mixed categories takes its most common one.
- Merged bubbles when zoomed out, and how values combine.
- The site card and its two actions.
- Journey lines join sites in dive order, one thicker line per repeated pair,
  older lines fainter.
- Opens with Sites on, sized by dives, in one colour.
- The not-on-map chip.
- The Dive Log map stays as it is.

The designer's own calls:

- A dive is placed by its site only in this version.
- Quantile classes for measure colours.
- Visibility is a category read as bands, not a measure in metres.
- "No value" never wins a site's colour while any dive there has a value.
- Gas colours keep every dive in the count; gas-excluded and gauge dives read
  as "no value".
- `MapCornerControls` is extended, not bypassed.
- The map refits when the filter changes.
- Density has no options and its own state.
- Journey lines are straight, and unplaced dives are skipped.
