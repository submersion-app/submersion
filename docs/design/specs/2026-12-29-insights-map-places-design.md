# Insights map, step 4: places around the diving

Issue: #5870 (step 4 of 9). Builds on step 1
(`2026-12-18-insights-map-design.md`), step 2
(`2026-12-18-insights-map-measures-design.md`) and step 3
(`2026-12-23-insights-map-records-design.md`).

## Intent

The Insights map shows where a diver has dived and what they recorded
there. It does not yet show the places that surround the diving: the dive
centre they went out with, the nearest chamber, the sites they still want
to dive, the wreck and the mooring inside a site, and where something went
wrong. Those answer questions the dive marks cannot: how far from help was
I, which centres do I really use, what is left to dive near where I
already go, and is there a place where my dives keep raising findings.

Step 4 adds seven layers for them. Each is one unit in the layer catalogue
and changes nothing about the page, the panel or the legend structure.

## Goals

- Seven new layers, all off by default:

| Layer | Section | Draws |
| --- | --- | --- |
| Incidents | Your dives | A mark at the site of each incident report's dive |
| Safety findings | Your dives | A count at each site of the open findings on its dives |
| Dive centres | Places (new) | One mark per dive centre, sized by dives, by gas fills, or all the same |
| Emergency chambers | Places | A mark per chamber near the diver's sites, and each site's nearest one however far, with distance rings |
| Wish list | Places | A star at each site wished for on a trip and not yet dived |
| Sites not dived | Places | A small hollow mark at each library site the Sites page counts as not dived |
| Landmarks | Places | The diver's site features (wreck, mooring, hazard, current) when zoomed in |

- Each layer says in its legend what it could not place, and says "None in
  this view" when it has nothing to draw, as step 3's layers do.
- Every distance, depth and date follows the active diver's unit and
  format settings.
- It works for a 5-dive log with no dive centre and for a 15,000-dive log
  with a 10,000-site library, on a phone and on a desktop.

## Non-goals

- A Gas fills layer of its own (decided: fills belong to Dive centres).
- Placing a cylinder-history fill (`cylinder_fills`) by matching its
  station name to a dive centre. The name is free text and matches too
  many places.
- Travel time, driving routes or evacuation planning. The rings are
  straight-line distance.
- Calling a chamber from the map. The emergency card is the surface for
  that; the chamber card links to the directory.
- Editing a landmark, a wish, a centre, a chamber or a report from the
  map. Every card is read-only with a link to the record's own page.
- Wind and current arrows as their own layer (step 5), a time slider
  (step 6), a home location (step 7), sharing the map as an image
  (step 8), outside data (step 9).
- Remembering which layers or options are on between launches (step 1's
  call).
- Any schema change or new setting.

## Anti-goals

- The chamber layer must never read as a promise. A place with no ring is
  not a place with no chamber, and a ring is not a travel time. The legend
  says both.
- A ring around a facility that does not treat divers. An elective wound
  care clinic 5 km away must not look like help.
- Safety findings drawn as alarms. The app renders findings with neutral,
  muted styling everywhere (`SafetySeverity`: "Not alarm levels"), and
  this layer keeps to that.
- An incident's narrative on the map. Reports are the one record every
  exporter leaves out; a card that shows the story to anyone looking at
  the screen breaks that.

## Decisions made with the maintainer

1. **Chambers: rings around each chamber**, not a line from each site to
   its nearest chamber. Fixed straight-line rings, drawn only for chambers
   near the diver's sites so the world is not covered in circles.
2. **A remote site still gets its nearest chamber.** Each of the diver's
   sites always has its nearest chamber that treats divers on the map,
   however far away. A site that sits outside every ring is the message;
   an empty map around it would read as "nothing to show".
3. **Gas fills live on the Dive centres layer**: a "Size by" choice and a
   line in the centre's card. No layer of their own.
4. **Incidents and Safety findings are two layers**, each with its own
   switch, mark and card. An incident is a report the diver wrote; a
   finding is something the review engine noticed, and there can be
   thousands.

## Approaches

**How the layers are built.** Three ways were considered.

- *One `InsightsMapLayer` per layer in the catalogue, in one pull request*
  (chosen). It is what steps 1 to 3 did, the issue says each step is one
  pull request, and the layers share one new panel section, the same mark
  and card widgets, and one batch of strings.
- *Two pull requests, places and safety.* Rejected: double the review
  rounds for layers that touch the same files (the catalogue, `MapMark`,
  `MapDataColors`, the string files), so the second would conflict with
  the first.
- *Readers of their own for chambers and landmarks.* Rejected: the map
  could then disagree with the emergency card about which chambers the
  diver hid, and with the site map about a feature. The layers read
  through what those pages already use.

## What exists and is reused

- `InsightsMapLayer`, `kInsightsMapLayers`, `InsightsMapLayerGroup`
  (`lib/features/insights/presentation/map/`). A layer is added to the
  catalogue and nowhere else.
- `ClusteredMarksLayer`, `MapMark`, `MapMarkSlot`, `MapLegendBlock`,
  `MapRecordCard`, `framePointsOf`, `toggleMapSelection`,
  `ClearMapSelection`, `openChartDives`. `PlannedLayer` is the closest
  model for a site-keyed layer that ignores the statistics scope.
- `InsightsRepository` part files (`insights_repository_map*.dart`) with
  `_diveFilter`, `_viewFilterOnly`, `_siteOnMapSql`, `_diveIds`,
  `VisibilityFilter.sqlFragment`, `topLevelTripFilter`,
  `tripDivesJoinSql`.
- Providers that follow the Insights filter, tick on their tables, stay
  alive five minutes and wait for the filter's caches
  (`insights_map_record_providers.dart` is the pattern).
- Chambers: `EmergencyDataService.loadBundledChambers()` (223 bundled, all
  with coordinates), `EmergencyChamberRepository.getUserChambers`,
  `settings.hiddenChamberIds`, `EmergencyChamber`, `ChamberCapability`.
- Landmarks: `site_features`, `SiteFeature`, `SiteFeatureType`, and the
  glyph the site map draws (`site_scape/presentation/site_feature_glyph.dart`).
- Distances: `UnitFormatter.formatGeoDistance` (the diver's distance
  unit), `geo_math.dart`.
- `bubbleRadius` (`site_map_scales.dart`) for area-proportional sizes.

## The layers

Every site-keyed read keeps to `_siteOnMapSql` (both coordinates present
and in range).

Site visibility (`VisibilityFilter`, kind `site`) applies to the layers
that read the diver's library: Sites not dived, Wish list, Landmarks with
no filter on, and the site set the chambers are measured from. The layers
that follow a dive (Incidents, Safety findings, Dive centres, Landmarks
under a filter) reach a site through the diver's own dives with no
visibility clause, exactly as the Sites layer does, so a site keeps its
finding count wherever it keeps its bubble. Landmarks with no filter on
read both ways (see Settled in review), so a filter never adds a feature.

### How the filter applies

Step 3's rule stands: a layer follows the Insights filter through the dive
its record belongs to. Three of these layers have no dive to follow.

| Layer | Filter |
| --- | --- |
| Incidents | Through the report's dive. A report with no dive is drawn only with no filter on, and it has no place, so it is only ever counted |
| Safety findings | Through the finding's dive |
| Dive centres | Through its dives and the trips of its fills. With no filter, every centre with a position |
| Landmarks | Through its site: with a filter, only features of sites that have a dive in scope. With none, every visible site's, and those of any site with a dive of the diver's that statistics count |
| Emergency chambers | None. Reference data |
| Wish list | None. A wish is about a dive that has not happened |
| Sites not dived | None. "Not dived" means never, not "not in this filter" |

A layer that ignores the filter says so in its legend while a filter is
on ("Not affected by the filter"), as step 2's year comparison does for
the date range.

### Incidents

- **Read.** One light row per report of the active diver: id, occurred at,
  category, severity, dive id, and the position and name of that dive's
  site. No narrative, factors or lessons are read.
- **Placed** at the dive's site. A report with no dive, with a dive that
  has no site, or with a site the map cannot draw is unplaced.
- **Mark.** One per site, in its own place around the site (see Marks). A
  hexagon with an exclamation mark, in one hue whose tone steps with the
  worst severity at that site (minor, moderate, serious: light to dark).
  A count when the site has more than one report. Merged marks sum the
  counts and take the worst severity.
- **Card.** Title: the site's name. Rows: each report's date, category and
  severity, newest first; each row opens that report. More than five
  reports scroll in the card's body. Action: Open site.
- **Legend.** A swatch row per severity that is present, with its count.
  Note: "N reports can't be placed on the map" (no dive, or a dive with no
  site on the map).
- **Privacy.** The narrative never appears on the map. Step 8 (share as an
  image, dashboard panel, observations) must leave this layer out unless
  the diver switches it in; that is recorded here for that step.

### Safety findings

- **Counted.** A finding counts when its dive is under the filter, the
  dive has a review marker (`dive_safety_reviews`), `dismissed_at` is
  null, the diver has not switched its rule off
  (`safetyReviewDisabledRules`), and its severity is caution or
  significant. This is the dive list's badge rule
  (`dive_repository_impl.dart`, the `safety_finding_count` subquery) plus
  the severity floor, so with info-level included a site's count is the
  sum of its dives' badges. A finding whose rule this build does not know
  (from a newer peer) is counted as the badge counts it, and the card
  lists it under "Other".
- **Option.** "Include info-level" (a switch, off, session only) drops the
  severity floor.
- **Safety review switched off** (`safetyReviewEnabled` false): the layer
  draws nothing and its legend says the review is switched off.
- **Mark.** One per site, in its own slot: a rounded badge with the count,
  in a muted hue whose tone steps with the worst counted severity. Merged
  marks sum.
- **Card.** Title: the site's name. Facts: "N findings on M dives", then a
  line per rule with its count, using the settings page's rule names
  (`safetySettings_rule_*`), which carry no value; the dive page's titles
  do.
  Actions: View dives (exactly the dives whose findings were counted),
  Open site.
- **Legend.** A swatch row per severity present. Notes: "N dives in this
  view haven't been reviewed" and "Findings on N dives with no site
  aren't on the map". The first counts dives that have a profile and no
  marker: a review is computed when such a dive is opened or by the sweep
  in Settings. A dive with no profile can never be reviewed and is not
  counted, or a hand-logged logbook would carry the note for ever.

### Dive centres

- **Read.** One row per dive centre the diver can see (the scope the Dive
  centres list uses): id, name, position, and under the filter:
  - dives with `dive_center_id` = the centre: count, first and last date;
  - gas fills: `trip_cylinder_events` rows of kind `fill` with
    `dive_center_id` = the centre, on a trip the diver can see. With a
    filter, only fills on a trip that has a dive in scope (side trips
    count toward their parent, as the trip layer does). Count, and counts
    by mix.
- **Mix of a fill**, from the mix ordered (`o2_percent`, `he_percent`),
  falling back to the analysed values: helium above 0 is trimix (heliox
  when the rest is oxygen only), oxygen 99 or more is oxygen, oxygen above
  22 is nitrox, 20 to 22 is air (the app's own gas names, `GasMix`, which
  the trip's gas ledger shows for the same fill), and no value is "mix not
  recorded".
- **Drawn.** With no filter: every centre with a position, including one
  with no dives and no fills (drawn at the smallest size). With a filter:
  centres with at least one dive in scope or one fill on a trip in scope.
- **Option.** "Size by": Dives (default), Gas fills, Same size. Sizes are
  area-proportional through `bubbleRadius`, as site bubbles are. A centre
  whose value is nothing keeps the minimum size.
- **Mark.** On the centre's own position: a pentagon (a house shape). No
  count on a single centre; a merged mark shows how many centres it holds.
- **Card.** Title: the centre's name. Facts: "N dives, 2019 to 2026" (one
  year when they match; omitted with no dives), "N gas fills: 12 nitrox,
  6 air" (omitted with none). Actions: View dives (the dives counted),
  Open centre.
- **Legend.** A mark swatch with the number of centres drawn and what size
  means. Notes: "N dive centres have no position"; with Size by Gas fills,
  "N gas fills name no dive centre" (trip ledger fills in scope with no
  centre) and, when the diver has any, "Fills in a cylinder's own history
  have no place and aren't counted".

### Emergency chambers

- **Chambers.** The set the emergency card and the directory use: bundled
  chambers minus the ones the diver hid, plus the ones the diver added.
  A chamber with no coordinates is not drawn (bundled ones all have them;
  a diver-added one may not) and is counted in the legend.
- **The diver's sites.** The sites the chambers are measured from: every
  visible site with a position that has a dive of the diver's (logged,
  planned, or a draft) or a standing wish. Not the whole library: a diver who keeps a
  10,000-site catalogue would otherwise pull in nearly every chamber in
  the world. The filter does not change this set.
- **Which chambers are drawn.** Three rules, any of which is enough:
  - it is within the outer ring's radius of one of the diver's sites;
  - it is the nearest chamber that treats divers (see the next point) to
    one of the diver's sites, however far away it is;
  - the diver added it.
  Nearest is measured among the chambers the diver has not hidden, so
  hiding a chamber promotes the next one.
- **Which chambers get rings.** Those that treat divers: capability
  `diving_emergency` or `hyperbaric_unit`, and every chamber the diver
  added. A chamber marked `elective` or `unknown` is drawn as a smaller,
  outline-only mark with no rings, and its card states its capability.
- **Rings.** Three, at 50, 100 and 250 km when the diver's distance unit
  is kilometres and at 30, 60 and 150 miles when it is miles. Dashed
  lines in the layer's hue over the shared dark and light edges, no fill,
  fainter outward. Each ring carries its distance once, at its top, hidden
  while the ring is too small on screen to hold the text. True radii in
  metres (`useRadiusInMeter`). A ring that crosses the date line is drawn
  on both sides, as merged marks are.
- **Option.** "Distance rings" (a switch, on, session only), with the
  legend's two caveats under it (see Settled in review).
- **Mark.** On the chamber's own position: a cross (a plus shape) with the
  white outline. Not a red cross on white, which is a protected emblem.
  Merged marks show how many chambers they hold; rings are drawn per
  chamber whether or not its mark is merged.
- **Card.** Title: the chamber's name. Facts: city and country; capability
  and availability in the directory's own words; the phone number to call
  (`callNumber`); "Nearest of your sites: Blue Hole, 38 km"; "Checked
  3 Aug 2026" for a bundled entry, with the directory's "Not confirmed
  with the facility" when its details came from a registry. Action:
  Chamber directory. The nearest
  site line is the same for a chamber drawn only because it is a remote
  site's nearest ("Nearest of your sites: Bikini Atoll, 1,240 km").
- **Legend.** A mark swatch with the number of chambers drawn; a ring
  swatch with the three distances; when any are drawn, an outline swatch
  "Not confirmed for diving emergencies". Notes, always while the layer is
  on: "Straight-line distance, not travel time." and "This list is not
  complete. A place with no ring may still have a chamber."; "N chambers
  have no position" when so; and, when any of the diver's sites lies
  outside every outer ring, "N of your sites are more than 250 km from a
  chamber listed here" (150 mi in miles).
- **With no site to measure from**, only the diver's own chambers are
  drawn, and the legend says there are no sites to measure from yet.

### Wish list

- **A standing wish**: a `trip_site_wishes` row on a trip the diver can
  see, not ticked off (`checked_off_at` null), and not dived by the trip
  page's own rule (`trip_site_wish_status.dart`): any dive of the active
  diver on the trip at that site, side trips included, that is not an
  undived plan. That rule is deliberately not the statistics scope (a
  dive excluded from statistics still meets a wish), and this layer
  follows it so the map never stars a site the trip page ticks as dived.
  A wish with only a planned dive still stands.
- **Mark.** One per site, in its own slot: a star. A count when the site
  is wished for on more than one trip.
- **Card.** Title: the site's name. Rows: each trip that wishes for it,
  with its dates, soonest first; a row opens the trip. "Planned" on a row
  whose trip has a planned dive there. Action: Open site.
- **Legend.** A star swatch with the number of sites. Note: "N wished
  sites have no position".

### Sites not dived

- **A site not dived**: a visible site with a position that the Sites
  page counts as "Not dived" for the active diver. That figure uses
  `DiveStatsScope`, so a site whose only dives are planned, drafts or
  excluded from statistics counts as not dived, there and here.
- **Read.** Light rows only (id, name, position, country), and whether the
  site has a standing wish.
- **Mark.** On the site's own position (a site with no dive has no
  bubble): a small ring with a solid line and a dot at its centre, so it
  is not the Planned dives layer's larger dashed ring. No count on a
  single site; merged marks show how many sites they hold.
- **Card.** Title: the site's name. Facts: country or region; "Not dived
  yet"; "On a wish list" when so. Action: Open site.
- **Legend.** A swatch with the number of sites. Note: "N sites not
  dived have no position" (see Settled in review).
- **Scale.** A library imported from a catalogue can hold 10,000 sites.
  The layer must stay responsive at that size (see Testing).

### Landmarks

- **Read.** The `site_features` of the sites in scope (see the filter
  table), with the site's name: id, type, name, position, bearing, depth,
  notes. All seven types are drawn (wreck, mooring, entry, exit,
  swim-through, hazard, current). An entry or exit landmark is a place the
  diver marked on the site; step 3's Entry and exit points are GPS fixes
  of single dives. They have different marks and both may be on.
- **Zoom.** Drawn from zoom 14 up (a named constant beside
  `kDriftMinZoom`). Below that the layer draws nothing and its legend
  says "Zoom in to see N landmarks".
- **Mark.** On the feature's own position, with the glyph and colours the
  site map uses for that type, and the white outline. Every feature with
  a bearing turns to it, as on the site map
  (`site_feature_marker_layer.dart`). A type this build does
  not know draws the generic marker. Only features inside the visible
  bounds are built. No merging: at this zoom they are metres apart.
- **Card.** Title: the feature's name, or its type when it has none.
  Facts: type; depth in the diver's unit; bearing; the site's name; the
  first two lines of its notes. Action: Open site.
- **Legend.** A row per type present, with its glyph. Note: "N landmarks
  can't be placed on the map", at any zoom (see Settled in review).

## Marks

New shapes in `MapMarkShape`, one per layer, so no two layers are told
apart by hue alone:

| Layer | Shape | Sits |
| --- | --- | --- |
| Incidents | Hexagon with an exclamation mark | A new place around the site |
| Safety findings | Rounded badge with a count | A new place around the site |
| Dive centres | Pentagon | On its own position |
| Emergency chambers | Cross | On its own position |
| Wish list | Star | A new place around the site |
| Sites not dived | Small solid ring with a centre dot | On its own position |
| Landmarks | The site map's glyphs | On its own position |

Three marks join the ones around a site, so `MapMarkSlot` gains three
places. The ground directly beside a site is not free: only a 12 px band
lies between the upper and lower rows, the records flag's box reaches
about 190 px to the right (wider and taller at large text), and the
photos and planned boxes reach about 54 px and 42 px to the left. So the
new places go where the layout is proven clear, for instance a column to
the left of the photos and planned places. Each must stay clear of every
existing place, start at least `MapMarkSlot.gap` from the position, and
keep its own tap target. `map_mark_test.dart` checks the existing places
at fixed sizes and the default text size; it is extended to the new
places and to 2x text, where the flag box grows. The exact offsets are
the builder's.

New fixed hues in `MapDataColors` (`diveCentres`, `chambers`, `wishList`,
`undived`, three tones for `incidents`, two for `safetyFindings`, three
with info), each in `layerHues`. `map_data_colors_test.dart` requires
every layer hue to be opaque, distinct from the others and from the Sites
default, and at least 3:1 against the white outline; its pinned counts
are updated. That 3:1 floor limits how light a tone can be, so severity
tones are as far apart as it allows, and severity is always also in the
legend and the card, never in tone alone. The Safety findings hue is a
muted neutral, not red or amber.

## Panel, framing and state

- `InsightsMapLayerGroup` gains `places`, listed last, titled "Places".
- Catalogue order: Incidents and Safety findings after Planned dives
  under Your dives; then Places: Dive centres, Emergency chambers, Wish
  list, Sites not dived, Landmarks.
- Every layer returns frame points for the marks it draws, so fit-all and
  the empty state behave as step 3 defined. Rings do not widen the frame.
  A remote site's nearest chamber is a mark like any other, so fit-all
  reaches out to it.
- Options ("Size by", "Distance rings", "Include info-level") are session
  state beside the layer, like the Sites layer's.
- A layer that is off reads nothing.

## Data and code layout

- `insights_repository_map_places.dart` (dive centres with fills, wish
  list, sites not dived, landmarks) and
  `insights_repository_map_safety.dart` (incidents, findings, and their
  dive id loaders): new part files of `InsightsRepository`. Each read that
  touches `dives` goes through `_diveFilter` or carries a
  `stats-scope-exempt` reason, and the files join the stats-scope census.
- `lib/features/insights/domain/map/map_place_records.dart` and
  `map_safety_records.dart`: the light row types, the fill mix rule, the
  ring radii per distance unit, and "which chambers are drawn for these
  sites" (within the outer ring, each site's nearest, the diver's own).
  Pure functions, tested without a database.
- Chambers are not read by the Insights repository. A provider composes
  the bundled list, the diver's own chambers and the hidden ids (the same
  three sources `chamberListingsProvider` uses, without its distance
  anchor and ordering) with the positions of the diver's sites.
- Providers in `insights_map_place_providers.dart` and
  `insights_map_safety_providers.dart`, on step 3's pattern, each ticking
  on its own tables (incidents; findings and reviews; dive centres and
  trip cylinder events; wishes; sites; site features; chambers and
  settings).
- One file per layer under `presentation/map/layers/`. A layer over about
  400 lines splits its card or legend into a file beside it.

## Strings

About 70 new keys in all 12 locales, with every plural form the language
has (Arabic's six). Existing strings are reused where they say the same
thing in the same context: Open site, View dives, the incident category
and severity names, the safety rule names, the chamber capability and
availability names, the site feature type names.

## Testing

- **Repository** (in-memory database): each read under scope, diver,
  filter and visibility; a hidden site, a shared site, bad coordinates; a
  report with no dive; a finding dismissed, of a disabled rule, of an
  unknown rule, on a dive with no marker; a fill with no centre, on a side
  trip, on a trip with no dive in scope; a wish ticked off, dived, only
  planned; a site with only a planned dive counts as not dived.
- **Domain:** fill mix boundaries; ring radii in both units; chamber
  nearness at the radius boundary and across the date line; a site with
  no chamber in range draws its nearest one that treats divers, skipping
  a nearer elective or hidden one; a library-only site draws nothing;
  worst severity and count merging.
- **Widget**, per layer: mark, merged mark, legend rows and notes, card,
  empty ("None in this view"), error with Retry, the option rows.
- **Ends of the range:** no dive centre, no chamber in range, no wish; 10,000
  sites not dived and 500 dive centres render and merge; a site with all
  site-side layers on shows every mark with its own tap target; a long
  centre or chamber name on a 360 px phone; 2x text; a right-to-left
  locale.
- **Guards:** catalogue test, the palette contrast test, the stats-scope
  census, the l10n guards.

## Left to the builder

- Exact slot offsets, mark sizes and hue values, within the rules above.
- How rings are painted (flutter_map's circle layer or a painter), and
  the on-screen size under which a ring's label is hidden.
- Whether a card's rows are `MapRecordCard` facts or a small list in its
  scrolling body.
- The routes each action opens, taken from the router as it is.
- Screenshots: before and after of the layers panel, and each new layer,
  light and dark, phone and desktop, rendered headlessly as steps 1 to 3
  were.

## Settled while building

Where this list and the text above differ, this list and the code are
right.

- **"Near-misses", not "Incidents".** The app calls these records
  near-misses everywhere (the Near-miss log, the dive page's section) and
  has no screen called Incidents, so the layer is titled Near-misses and
  its strings say near-miss. The code id of the layer stays `incidents`,
  as the table's is. English strings use the app's own spelling ("Dive
  centers").
- **Chambers draw above the site bubbles** (draw order 39), rings and all.
  A chamber often stands beside a dive site, and under the Sites layer its
  cross was hidden by that site's bubble. The cost is that a thin ring
  line can cross a bubble.
- **A site the diver has a stake in** is one with a dive of theirs
  (logged, planned, or a draft: see Settled in review) or a wish that
  still stands.
- **A wish is read against its own trip** (that trip's dives and its side
  trips'), which is what that trip's page shows.
- **Near-misses with no view filter:** every report is read, one on a dive
  left out of statistics included. With a view filter, only reports whose
  dive is in scope.
- **Safety findings are read once with every severity.** The "Include
  info-level" switch re-reads nothing. "Above info" is caution and
  significant; a severity text this build does not know is read as info.
- **Dive centers:** the card offers View dives only when a dive is
  counted there. A mark's radius runs from 9 to 18 px, so a centre under
  a quarter of the busiest keeps the smallest size.
- **The chamber legend is never "None in this view".** Its two caveats
  show whenever the layer is on. With rings switched off it drops the row
  that describes them.
- **A near-miss row does not open in a view-only browser,** as the
  Near-miss log's own rows do not: the report's page is its editor.
- **Landmarks:** the legend sits outside the map and cannot read its
  zoom, so the layer's map widget reports whether it is zoomed in through
  `mapLandmarksZoomedInProvider`.
- **Strings:** 58 new keys. "Other" and "Planned" reuse
  `insights_map_legend_other` and `diveLog_planned_chip`.
- **Ten thousand sites not dived** build and merge with the shared
  clustered marks; no thinning by view was needed.
- **Found on the way:** the Sites layer's legend overflowed its size row
  by 7 px at twice the text size. Its value now wraps.

## Settled in review

- **Landmarks near the date line.** What is in view is measured from the
  camera's centre the short way round, since the camera's own bounds stop
  at longitude 180.
- **Zooming out past zoom 14 closes a landmark's card.** Its mark is gone,
  so the card could not be tapped shut.
- **A merged chamber mark is hollow unless one of its chambers treats
  divers.** Two clinics merged must not read as a confirmed chamber.
- **Ring strengths are 1, 0.8 and 0.6,** so the outer ring keeps about 3:1
  on a light basemap. A ring's distance label grows with the text size.
- **A ring that encloses a pole** is left as its pieces and never joined
  across the map.
- **A near-miss card's row icons take the theme's colour.** The map tones
  are picked for map tiles; the darkest was lost on a dark card.
- **The info tone is darker** (`0xFF7D6B83`, 4.9:1), because the count is
  written on it in small white text.
- **"Haven't been reviewed" counts only profiles with more than one
  sample.** The review writes no marker for a profile it cannot analyse.
- **A fill's mix takes the app's own gas names.** Air is 20 to 22% oxygen
  and nitrox is above 22, as `GasMix` and the trip's gas ledger have it.
  The first cut drew the line at 21, so an air fill analysed at 21.3% read
  as nitrox on the map and as air on its trip.
- **A chamber's card carries the directory's caveat.** An entry whose
  details came from a registry says "Not confirmed with the facility"
  beside "Checked", as its directory tile does. The map must not sound
  surer of a chamber than the directory.
- **A draft dive is a stake in its site.** A draft happened and waits for
  its download; the chambers are measured from its site at once, not only
  after the dive computer syncs.
- **A filter never adds a landmark.** With no filter the layer reads the
  sites the diver can see and any site with a dive of theirs that
  statistics count. A site the diver hid, or one that is not theirs, has a
  bubble once dived, and its features show wherever its bubble does.
- **Leaving or joining a shared site library refreshes the places
  layers.** `shared_library_memberships` decides which sites a profile
  sees, with `site_shares` and `site_hides`; the layers follow all three.
- **The chamber caveats are also under the layer's switch.** On a phone
  the legend starts closed, and an open card replaces it on any device, so
  "always while the layer is on" did not hold there. Both notes now sit
  under "Distance rings" in the panel, in the legend's own words; the
  legend is unchanged.
- **A layer that draws nothing says why under its switch.** Landmarks
  zoomed out ("Zoom in to see N landmarks") and Safety findings with the
  review switched off say so in the panel as the chamber caveats do, for
  the same reason: a phone's legend starts closed.
- **The places reads cost what they return.** Asking "is there a dive at
  this site by this diver" once per site let SQLite answer through an
  index on the diver and read every dive each time: 7 s for Sites not
  dived at 15,000 dives and 10,000 sites. The dived sites, the standing
  wishes and the trips with a dive in scope are now each read once, as a
  set the rows are tested against, and a lookup that must stay per row
  filters on the diver without indexing by it (`+wd.diver_id`). A scale
  test holds each read under a second on a 15,000-dive logbook.
- **A trip's days are read as the trip page reads them.** They are stored
  as the device's own midnights (`storedTripDay`), not wall clock as UTC
  like a dive's time. Read as UTC, a trip starting 15 January showed the
  14th east of Greenwich. The Wish list now reads them the trip page's
  way, and so does step 2's Trips layer, which had the same reading.
- **Sized by gas fills, the legend keeps its fill notes with no centre to
  draw.** Fills that name no centre, and fills in a cylinder's own
  history, are said even when the layer draws nothing; "None in this
  view" hid them.
- **Landmarks whose marks would overlap sit side by side.** Overlap is
  judged in pixels at the map's closest zoom, where zooming can do no more:
  marks closer than one mark's width there are set on a ring around their
  middle, touching, so each opens its own card. Groups merge until none
  reaches into another (a chain of near marks, or a mark a pair's ring
  would cover, is one group). Landmarks that zooming can part keep their
  true places. The first cut used a 10 m cutoff and moved each mark around
  its own position, which left marks 11 m apart covering each other.
- **Near-misses are shown only to the diver they were read for.** A
  provider keeps its last result while it re-reads and after a failed
  read, so after a diver switch it held the previous diver's reports. The
  result is stamped with its diver (the validated id, as the near-miss log
  reads), and the marks, legend, card and framing read it through a guard
  that shows nothing on a mismatch. A diver lookup that fails after a
  switch still answers with the previous diver's id, so the guard also
  shows nothing while the lookup has an error.
- **"Haven't been reviewed" counts any series with more than one sample,**
  primary or not: a dive imported from a file can have no primary series,
  and the review analyses its samples all the same.
  A dive the review has no one recording to analyse is left out, by the
  review's own rule (`hasNoRecordingToAnalyse`, which mirrors
  `diveAnalysisSeriesProvider` from the series' stored summaries): a
  primary source with no samples beside two or more recordings made at
  once. The review writes nothing for such a dive, so counting it kept
  the note through every sweep.
- **Sites not dived and Landmarks count what they cannot place,** as the
  other layers do. A site with no position, or one off the globe, is one
  the Sites page counts as "Not dived", so the legend says "N sites not
  dived have no position" and never "None in this view" while there is
  one; drawn and counted together match that page's figure. A site
  feature always has a position, so a landmark is unplaced only when its
  numbers are off the globe (from a sync or an import); the legend says so
  at any zoom, since zooming in never brings it into view.
- **A landmark leaves its site's own mark clear.** A feature marked on
  its site's position (an entry point saved where the site is) drew above
  the site with a 40 px tap box, so a small site under it could not be
  opened at any zoom landmarks are drawn at. The site's position now takes
  part in the overlap rule as a point that does not move: a landmark, or a
  group of them, whose marks would reach it at the closest zoom is set on
  a ring around the site, wide enough to leave the smallest site mark
  clear (its 10 px and half the landmark's 40). One landmark sits to the
  site's left, two sit either side of it. This holds whether or not the
  Sites layer is on, as the other layers' places around a site do, so a
  mark does not jump when a layer is switched.
