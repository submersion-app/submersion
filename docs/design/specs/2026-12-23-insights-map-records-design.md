# Insights map, step 3: other records

Date: 2026-12-23. Targets v1.8.9. Step 3 of the Insights map program
(umbrella issue #5870). Builds on step 1 (issue #5871, PR #5875), whose
design is `docs/design/specs/2026-12-18-insights-map-design.md`, and step 2
(PR #5901), `docs/design/specs/2026-12-18-insights-map-measures-design.md`.

## Intent

Steps 1 and 2 put dives on the Insights map: one bubble per site, sized and
coloured by something counted from that site's dives. Everything else a
diver records has a place too: the life they logged, the photos they took,
where they got in and out, the tracks and routes their devices recorded,
their records, the dives they have planned and the trips those dives belong
to. Each of those has a map of its own somewhere in the app, or none. None
can be read against another, and none follows the Insights filter.

Step 3 adds them as layers, so a diver can switch on photos over site
bubbles, or routes over depth contours, and narrow all of it with the
filter and saved groups they already use.

The diver's reason, in their words: to be able to visualize all aspects of
their dive data on a map.

## Goals

Ten new layers in the layer catalogue, in three panel sections.

| Section | Layer | Draws |
| --- | --- | --- |
| Your dives | Entry and exit points | Where each dive started and ended, with its drift |
| Your dives | Records and extremes | A flag at the site of each record dive |
| Your dives | Planned dives | A ring at each site with a dive planned and not yet dived |
| Tracks and trips | GPS tracks | Surface tracks as lines |
| Tracks and trips | Underwater tracks | Recorded underwater tracks as lines |
| Tracks and trips | Underwater coverage | The ground those tracks passed over |
| Tracks and trips | Trips | Each trip's name where it happened, and a liveaboard's route |
| Life and photos | Species sightings | Where life was logged, for all species or one |
| Life and photos | Photos | Where photos were taken |
| Life and photos | Photo density | A heat map of the same photos |

Steps 1 and 2's layers (Sites, Dive density, Journey lines) stay as they
are, in the Your dives section.

A note on one word. The app calls a recording from an underwater
navigation console a **track** everywhere a diver reads it (the Tracks
destination, held by `underwater_track_vocabulary_test.dart`), so on screen
this layer is "Underwater tracks" and its section "Tracks and trips". The
rest of this document was written before that was checked and says
"underwater route" for the same thing; read it as "underwater track". A
trip's route (the line through its itinerary) is a different thing and
keeps the word. In code the layer's id is still `routes`.

For every layer:

- It follows the Insights filter and saved groups through the dive each
  record belongs to (see The filter rule).
- It has a legend block, and every tappable mark has a card that states
  what it is and links to the record.
- Records in scope that it cannot draw are counted in its legend.
- It works for a 5-dive log and a 15,000-dive log, on a phone and a
  desktop.

## Non-goals

- The planner's saved plans (`dive_plans`). The Planned dives layer draws
  planned entries in the dive log. A saved plan that was never logged as a
  planned dive is not drawn.
- Wish-list sites, dive centres and site landmarks (step 4).
- Thumbnails as map markers. The photo library's own map does that; this
  map shows counts and puts thumbnails in the tap card.
- Colouring a track or route along its length (by speed, depth or time).
- An area figure for coverage in square metres (step 6 brings area totals).
- Reading each dive's visibility to size the coverage swath.
- A time slider (step 6).
- Remembering which layers are on between launches (step 1's call).
- Any change to the photo library map, the Tracks pages, the species map,
  the trip maps or the Records page.
- Any schema change or new setting.

## Anti-goals

- A layer that ignores the filter while the bubbles beside it obey it.
- A record that vanishes because it has no position, with nothing said.
- Colour as the only way to tell layers apart. With ten layers on, each
  mark is recognisable by its shape.
- A layer that loads full dive, media or track entities to draw points.
- A page, panel or legend edit per layer. The shared pieces change once in
  this step, for all ten.
- A mark that cannot be reached by keyboard or screen reader while its
  neighbours can.

## Constraints

- Step 1's constraints all still apply: statistics rules, measured runtime,
  the diver's units, colours and spacing from the APIs in
  `docs/developer/ui-conventions.md`, fixed hues over map tiles, world maps
  that wrap at the date line (`WorldWrappedMarkerClusterLayer`,
  `MapCameraAnimator`), files under 800 lines.
- `insights_map_page.dart` is 499 lines and `insights_repository.dart` is
  large. New queries go in new part files; new page logic goes in new
  files, not in the page.
- A layer that is off fetches nothing.
- All strings are localized in every ARB file the project keeps.
- A position is drawable when both coordinates are present and in range
  (-90 to 90, -180 to 180). A GPS fix (a dive's entry or exit fix, a
  photo's own position) must also pass `isPlausibleFix`, which rejects the
  0, 0 a device writes when it had no fix.

## Approaches

Three ways of building it were considered.

1. **One catalogue layer per record (chosen).** Each of the ten is an
   `InsightsMapLayer` with its own query, provider, drawing and legend. Two
   shared pieces are generalised once: the panel gains sections, and the
   page's site-only selection and framing become a contract any layer can
   use. This is what step 1 built the catalogue for.
2. **Mount the existing maps.** The photo library map, the Tracks overview
   and the species map already draw three of these. They read their own
   filters, not the Insights filter, load heavier entities than a combined
   map can afford, and cannot be layered over each other. They stay as the
   places to manage those records; this map is the place to read them
   together.
3. **Fold them into the Sites layer's lists**, as step 2 did. None of these
   is a value per site: a photo, a route and an entry fix have positions of
   their own, and a record is one dive, not a site total.

## The filter rule

Decided by the maintainer: every layer follows the Insights filter through
the dive a record belongs to.

- **A dive is in scope** when it passes what the Sites layer reads:
  `DiveStatsScope` (not planned, not excluded from statistics), the active
  diver and the Insights view filter. In the repository this is
  `_diveFilter(filter, alias: 'd')` plus the diver clause.
- **A record that is a dive's own** (a sighting, an entry or exit fix, a
  record) is drawn when that dive is in scope. These always have a dive.
- **A record that can exist without a dive** (a photo, a GPS track, an
  underwater route, a trip) is drawn:
  - with no filter (`DiveFilterState.hasActiveFilters` is false): always,
    for the active diver;
  - with a filter: when at least one of its dives is in scope.

  So a record with no dive at all shows only with no filter: a GPS track no
  dive matches, an unlinked route, a photo attached only to a site or a
  trip, a trip with no dives. The same holds for a record whose dives can
  never be in scope, such as an upcoming liveaboard that so far has only
  planned dives, or a photo on a dive excluded from statistics: it is the
  diver's record and shows with no filter, and no filter can select it.
- **Planned dives** are the exception, because the statistics scope is what
  hides them. That layer reads dives that are planned and not yet dived
  (`diveUndivedSql`), for the active diver, under the view filter alone
  (`_viewFilterOnly`). A date range in the past therefore hides them.

Per record:

| Record | Its dive |
| --- | --- |
| Sighting | `sightings.dive_id` |
| Photo | Any dive it is linked to through `media_owner_links`, as the photo library's own filter reads a photo's dives. A photo on two dives is in scope when either is. Its position still comes from its first dive, as in the library |
| Entry or exit fix | The dive itself |
| Underwater route | `nav_tracks.dive_id` |
| GPS track | Any dive `GpsTrackMatcher` would put on the track: the dive's entry time (else its date) falls within the track's trimmed window (`effectiveStartTime` to `effectiveEndTime`) widened by `toleranceSeconds` on each side. The same rule in SQL, so the map and the track's own page agree |
| Record | The record dive itself; records are chosen among dives in scope |
| Trip | A trip is drawn when at least one of its dives is in scope, counting side trips' dives as the trip maps do (`tripDivesJoinSql`) |

Ownership where there is no dive to carry it: an underwater route belongs
to the active diver or to nobody (`nav_tracks.diver_id` null, which every
diver sees). GPS tracks have no owner column, so with no filter every track
is drawn, as the Tracks page lists them. Trips are limited to those the
active diver can see (`VisibilityFilter`, `SharedItemKind.trip`). Photos
use the photo library's own diver rule.

## Shared changes

These are made once, and are the only edits to shared code in this step.

### Layer contract

`InsightsMapLayer` gains two optional members:

- **A selection card.** `Widget? buildSelectionCard(BuildContext context,
  String key)`: the card for the layer's mark identified by `key`, or null
  when the layer has no tappable marks or the key no longer exists.
- **Frame points.** A way for the page to learn the positions the layer is
  drawing now (for example `List<LatLng>? watchFramePoints(WidgetRef ref)`,
  null while loading). Used for fit-all and the empty state.

### Selection

`selectedMapSiteIdProvider` becomes one selection for the whole map: a
layer id and a key within that layer, or nothing. Rules, unchanged in
spirit from step 1:

- Tapping a mark selects it; tapping it again, or the map, clears it.
- One card at a time, at the bottom, in place of the legend.
- Switching a layer off clears a selection that belongs to it.
- A filter or diver change clears the selection.

The Sites layer moves onto this with no visible change. Each selectable
mark watches only whether it is the selected one, as site bubbles do, so a
tap rebuilds two marks and not a marker list.

### Framing and the empty state

Today the page frames sites only, and shows "no dives on the map" when
there are no sites. With step 3 a diver can have entry fixes, photos or
tracks on the map and no sited dive.

- **Fit-all** frames the union of the frame points of the layers that are
  on. With no layer on, or none of them drawing anything, it frames the
  sites in scope, as it did before step 3, so the button never does
  nothing.
- **The automatic refit** after a filter or diver change keeps framing the
  sites, as today, so it does not wait on ten providers. With no sites it
  leaves the camera where it is.
- **Switching a layer on never moves the camera.**
- **The empty-state card** shows only when there are no sites and no layer
  that is on has a frame point.

### Panel sections

`InsightsMapLayerGroup` gains `routesAndTrips` and `lifeAndPhotos`. The
panel already lists layers by group under a heading; it gains the two
headings. Order within a section is the catalogue's order, given in the
Goals table.

### Draw order

Bottom to top: Dive density, Photo density, Underwater coverage, Journey
lines, Trips, GPS tracks, Sites, Underwater tracks, Planned dives, Species
sightings, Photos, Entry and exit points, Records and extremes. Areas are
under lines, lines under points, and the fewest, most specific points on
top. Underwater tracks sit just above Sites because their glyph has a
place beside the site (see Marks at the same position).

### Colours and shapes

New fixed hues in `MapDataColors`, one per layer, each checked over the
light, dark and satellite basemaps and against the Sites layer's default
magenta. Every point mark keeps the white outline step 1 gave bubbles.
Shapes:

| Layer | Mark |
| --- | --- |
| Sites | Filled circle (step 1) |
| Planned dives | Dashed ring, hollow |
| Species sightings | Diamond |
| Photos | Rounded square with a count |
| Entry and exit points | Triangle pointing down (entry), up (exit) |
| Records and extremes | Flag with a text label |
| GPS tracks | Solid line, small boat glyph at its start |
| Underwater routes | Solid line in a second hue, small route glyph at its anchor |
| Trips | Text label, dashed line for a route |

Lines use `MapTrackStyle`'s dark and light edges so they read on any
basemap, as journey lines do.

### Marks at the same position

A site bubble, a planned ring, a sightings diamond, a records flag, a
photos square placed by its site and a one-site trip label can all belong
at one coordinate. Stacked centred, the top one would hide the rest and
take every tap.

So each of these layers has its own fixed place around the position, in
pixels that do not change with zoom:

```
  photos   track   records flag
          (site)
  planned          sightings

           trip name
```

| Layer | Sits |
| --- | --- |
| Sites | On the position (step 1) |
| Underwater tracks | Above. A track's anchor is its site's position until the diver moves it, so this is the usual case, not a rare one |
| Photos | Above left |
| Records and extremes | Above right |
| Planned dives | Below left |
| Species sightings | Below right |
| Trips | Below, under the two lower marks |

Entry and exit triangles and a GPS track's glyph sit on their own
positions, which are GPS fixes and seldom a site's exact coordinate.

Every place starts 6 px clear of the position, the radius of the smallest
site bubble, and grows outward, so no two places overlap whatever size
their marks are, and the site keeps its centre. A large bubble can reach
under its neighbours; they are drawn above it and it stays tappable
around them. The Underwater tracks layer is therefore drawn just above
Sites, not below it with the other lines. Merged marks keep their layer's
place.

A mark takes taps on its shape and a little around it, not on a 48 px
square. Marks crowd a site, and a full-size target each would cover the
site's bubble and one another: the first build did exactly that. So map
marks have tap targets smaller than the app's usual minimum, as site
bubbles already do.

### Merging when zoomed out

Every point layer merges nearby marks through
`WorldWrappedMarkerClusterLayer`, in its own cluster layer, so a merged
mark only ever holds one kind of record. A merged mark keeps the layer's
shape and shows how many it holds. Tapping it zooms to its members through
`InsightsMapFrame`, as merged bubbles do. Marker lists are rebuilt only
when their data or language changes.

### Data plumbing

- New repository part files beside `insights_repository_map.dart`, split so
  none passes 800 lines.
- New providers in their own file or files, following
  `insights_map_providers.dart`: watch the repository, the diver and the
  filter; invalidate on `watchInsightsChanges(filter:)`; `retainFor` five
  minutes; `awaitInsightsFilterCaches`.
- The tables these layers read that `watchInsightsChanges` does not follow
  (media and its owner links, GPS tracks, underwater routes, itinerary
  days, liveaboard details) get one extra change stream, as step 2 added
  `watchSiteMapMeasureChanges`. Sightings, species and trips are already
  in `watchInsightsChanges` and stay out of the new stream, so one write
  refreshes once.
- Tap-throughs to a list of dives go through `openChartDives`, with a
  loader in `insights_repository_chart_dives.dart` that returns exactly the
  dives the mark counted.

## The layers

### Entry and exit points

- **Data.** One row per dive in scope that has a plausible entry fix, exit
  fix or both: dive id, the two positions, dive number, date and site name.
  Also the number of dives in scope, for the legend.
- **Draws.** A down triangle at each entry fix and an up triangle at each
  exit fix. A dotted drift line joins the two when a dive has both, in
  `MapTrackColors.driftLine`, as the dive page's locations map draws it.
- **Zoomed out.** Entry triangles merge. Exit triangles and drift lines are
  drawn only from a zoom at which a drift of a few hundred metres is
  visible; below it they would sit on top of their entry.
- **Tap** a triangle: the dive's number, date and site, and when it has
  both fixes the drift distance in the diver's units and its compass
  bearing. Action: Open dive.
- **Legend.** The two triangles and the drift line, and "N of M dives have
  a GPS fix".
- **Frame points.** The entry fixes, or the exit fix for a dive with no
  entry.

### Records and extremes

- **Records.** The seven the Records page shows: deepest, longest, coldest,
  warmest, shallowest, first and most recent dive. The layer watches the
  provider that page watches (`filteredDiveRecordsProvider`, over
  `DiveRepository.getRecords`), so the two never disagree, and adds one
  light read of the record dives' site positions by dive id. `DiveRecord`
  is not changed.
- **Extremes.** Three that only a map can show, among dives in scope with a
  drawable site: the northernmost, the southernmost, and the highest
  altitude (the dive's own altitude, else its site's; only when above
  zero). Northernmost and southernmost are shown only when the dives span
  more than one latitude: a diver with one site has no extreme to flag.
- **Draws.** A flag at the record dive's site, labelled with the record and
  its value in the diver's units ("Deepest 62 m"). Records at the same site
  share one flag that names the first and counts the rest.
- **Zoomed out.** Flags merge into one that says how many records it holds.
- **Tap** a flag: each record there with its value, dive number and date;
  each row opens its dive.
- **Legend.** The flag, and the records whose dive is not on the map, by
  name ("Not on the map: Coldest").
- **Frame points.** The flags.

### Planned dives

- **Data.** One row per site with a drawable position and at least one
  planned, undived dive under the rule above: site id, name, position,
  count and the earliest planned date. Also the number of such dives with
  no drawable site.
- **Draws.** A dashed, hollow ring at the site, with a count when it has
  more than one. Hollow because nothing has happened there yet; it sits
  around a site bubble when the site also has logged dives.
- **Tap:** the site name, how many dives are planned and the next date:
  the earliest plan from the start of today on. A site whose plans are
  all before today shows its count and no date.
  Actions: View dives (those planned dives), Open site.
- **Legend.** The ring, and "N planned dives aren't on the map" when N is
  above zero.
- **Frame points.** The sites.

### GPS tracks

- **Data.** The tracks in scope that have finished recording, newest
  first: id, name or device, start and end time, and how many there are in
  all. Geometry comes from the cache the Tracks pages already use
  (`gpsTrackGeometryProvider` at the overview's level of detail), so no
  track is decoded twice.
- **Cap.** The newest tracks up to a fixed limit are drawn (the Tracks
  overview draws 40 for the same reason: each line is a blob to decode).
  The legend says when the cap dropped some.
- **Draws.** Each track as a solid line, trimmed as its own page shows it,
  and a small glyph at its first point.
- **Zoomed out.** Glyphs merge; lines are simply short.
- **Tap** a glyph: the track's name, date and duration. Action: Open track.
- **Legend.** The line and glyph, and "Showing the newest N of M" when
  capped.
- **Frame points.** Each drawn track's first point.

### Underwater routes

- **Data.** Routes in scope for the active diver: id, name, date, distance,
  deepest point, whether it has an anchor. Points are read only for the
  routes drawn.
- **Placement.** A route has a position only when it has an anchor. It is
  drawn with the corrections its own page applies (anchor, end mode, trust
  fraction, heading offset, scale), through the same georeferencing code,
  so it sits where the route page puts it.
- **Cap.** As GPS tracks.
- **Draws.** A solid line in the routes hue, and a small glyph at the
  anchor.
- **Tap** a glyph: name, date, distance and deepest point in the diver's
  units. Action: Open route.
- **Legend.** The line and glyph, "N routes have no anchor" when N is above
  zero, and the cap note.
- **Frame points.** The anchors.

### Underwater coverage

What it answers: at a site dived many times, which ground have I seen, and
where are the gaps?

- **Data.** The same routes as the Underwater routes layer, through the
  same provider, so both layers on cost one read.
- **Draws.** A translucent band along each route, 5 m to either side, with
  its width set in metres so it keeps its true size as the map zooms. Where
  bands from different dives overlap the tint is stronger. No outline, no
  glyph.
- **Zoomed out.** A 10 m band is thinner than a pixel and nothing shows.
  The legend says to zoom in to a site.
- **Tap.** None; a tap falls through to whatever is under it.
- **Legend.** A light and a strong swatch ("once", "more than once"), the
  band's width in the diver's units, and the no-anchor count.
- **Frame points.** None; the Underwater routes layer supplies them when it
  is on.

The band is a fixed width, not the dive's visibility. Visibility is stored
in three shapes and is missing on most dives; a fixed, stated width is
honest about what it is.

### Trips

- **Data.** One row per trip in scope: id, name, dates, type, the vessel
  name for a liveaboard, how many of its dives are in scope, and the
  positions of the sites of those dives. For a trip with itinerary days
  that have positions: those days in order, with the embark and disembark
  ports from the liveaboard details when they have positions.
- **Draws.**
  - The trip's name at the middle of its dive sites (the spherical mean in
    `trip_map_geometry.dart`), or of its itinerary stops when it has no
    dives.
  - A dashed line from the embark port through the itinerary days to the
    disembark port, for a trip with at least two such positions. Drawn the
    short way across the date line, as journey lines are.
- **Zoomed out.** Name labels merge into "N trips".
- **Tap** a label: name, dates, type and vessel, dives in scope. Actions:
  View dives, Open trip.
- **Legend.** The label and the dashed line, and "N trips aren't on the
  map" for trips in scope with no dive site and no itinerary stop to place
  them by.
- **Frame points.** The label positions.

This is not a second Journey lines layer. Journey lines join sites in the
order they were dived across the whole log; Trips names the groups and
draws the route a boat was scheduled to take.

### Species sightings

Step 2 made the number of species at a site a Sites measure. This layer
answers the other question: where did I see it?

- **Option.** Species: All species (default), or one picked from the
  species sighted on dives in scope, most sighted first, searchable.
- **Data.** One row per site with a drawable position: sightings there, the
  dives that had any, and the top species by sightings. One sighting is one
  species on one dive: distinct (dive, species) pairs are counted, because
  the table allows a species twice on a dive and its `count` column is a
  number of animals, not of sightings. With a species picked, only its sightings count.
  Also the number of sightings in scope on dives with no drawable site.
- **Draws.** A diamond per site, its area following its sightings between a
  fixed minimum and maximum, scaled to the largest site in the data.
- **Zoomed out.** Diamonds merge and add their sightings.
- **Tap:** the site, its sightings, and its five most sighted species with
  counts and "and N more". With a species picked: how many dives it was
  seen on there. Actions: View dives (the dives counted), Open site.
- **Legend.** The diamond with three reference sizes, the picked species'
  name, and "N sightings aren't on the map".
- **Frame points.** The sites.

A sighting sits at its dive's site. The time a sighting was logged in the
dive cannot give it a position of its own.

### Photos

- **Data.** For every item the photo library's map would place and that
  the filter rule keeps: its id and the four
  candidate positions, resolved by `resolveMediaPlacement`, the function
  the library uses, so a photo sits at the same spot on both maps (own GPS,
  then the dive's entry fix, then the dive's site, then an attached site).
  Items at one position form one spot: position, count, date range, the
  dives they belong to, and a few ids for thumbnails. Also the number of
  items in scope with no position. Videos are included, as on the library
  map; the layer is titled Photos, as the library's tab is.
- **Draws.** A rounded square with the count at each spot.
- **Zoomed out.** Squares merge and add their counts.
- **Tap:** the count and date range, a row of thumbnails that open in the
  media viewer, and View dives (the dives those photos belong to).
- **Legend.** The square, and "N photos have no position".
- **Frame points.** The spots.

### Photo density

- **Data.** The Photos layer's spots, through the same provider.
- **Draws.** `HeatMapLayer`, each spot weighted by its count, with its own
  state, as Dive density has. It uses the heat map's one ramp, which is
  fixed in the shared shader; that shader is not changed. Two heat maps
  over each other blend whatever their colours, so the two densities are
  read one at a time, and each legend strip is titled with its layer.
- **Legend.** A titled low-to-high strip. No options, no tap.
- **Frame points.** None.

## Edges

- **A record with no position** is counted in its layer's legend, never
  dropped silently. Entry and exit points say how many dives have a fix
  rather than how many lack one, because lacking one is the normal case.
- **Ten layers on at once.** The legend already scrolls within a height
  limit and collapses to a button on a phone. Blocks stay short: a mark, a
  line of text, at most one note.
- **A large log.** 15,000 dives with fixes is 15,000 light rows and one
  cluster layer; exits and drift lines wait for zoom. Tens of thousands of
  photos collapse to spots before they become markers. Tracks and routes
  are capped.
- **A small log.** One photo, one route, one planned dive: each mark still
  reads, and a legend with nothing to count shows no count line.
- **A layer with nothing to draw** under the current filter draws nothing
  and says so in its legend block ("None in this view"), so a diver does
  not wonder whether the switch worked.
- **A selected mark that leaves the data** (the filter changed, the record
  was deleted) closes its card.
- **Loading and errors.** A layer draws nothing while it loads. A layer
  that fails shows its error in its legend block with a retry; the map and
  the other layers carry on.
- **Long names** (sites, trips, species, tracks) are cut with an ellipsis
  in labels and cards.
- **Semantics.** Every tappable mark is a button with a label that names
  the layer's record and its value: "Photos, 48, Blue Hole", "Deepest dive,
  62 metres, Blue Hole", "Planned dives, 2, Elphinstone". Merged marks say
  how many they hold.
- **Light and dark.** Cards use theme surfaces; data colours are fixed
  hues.
- **The date line.** Point layers use the wrapped cluster layer; lines are
  drawn the short way.

## Testing

Tests are written first.

- **Repository (in-memory database), per query:** the diver, the filter,
  planned and excluded dives, missing, out-of-range and implausible
  positions. Specifically:
  - the no-dive rule for each record that can lack a dive (drawn with no
    filter, hidden with one);
  - GPS track matching at both edges of the tolerance, and a track still
    recording left out;
  - planned dives under the view filter, with a mirrored dive that was
    really dived left out, and drafts left out;
  - sightings for all species and for one, top species order, unplaced
    count;
  - photo placement order for each of the four sources, spots formed from
    shared positions, unplaced count, site-only and trip-only photos;
  - records agreeing with `getRecords`, the three extremes, ties, records
    off the map;
  - trips with side trips, itinerary order, embark and disembark, a trip
    the diver cannot see, a trip with no dives;
  - routes with and without an anchor, unlinked routes, another diver's.
- **Domain (pure Dart):** drift distance and bearing; grouping photos into
  spots; the sightings size scale; records sharing a flag; the trip label
  position; a route line across the date line.
- **Catalogue:** ids unique, every layer titled and grouped, draw orders
  distinct.
- **Widgets:** each layer adds and removes its map layer and legend block
  with its switch; the panel shows three sections; a tap on each tappable
  layer opens its card and a second layer's tap replaces it; switching a
  layer off closes its card; the species picker narrows the layer; fit-all
  includes a non-site layer's points; the empty state stays hidden when a
  layer has points and no site does; legend notes appear only when their
  count is above zero; phone and desktop widths.
- **Existing tests** for the Sites layer's selection keep passing against
  the shared selection.

## Left to the builder

- Names, file split and provider shapes under `lib/features/insights/`.
- The exact contract for frame points and selection keys.
- The hues, within the rules under Colours and shapes, and each mark's
  size, as long as tap targets meet the app's minimum.
- The track and route cap, and the zoom at which exits and drift lines
  appear.
- Cluster radius per layer.
- How coverage gets its stronger tint where bands overlap (one polyline
  layer or one per route), as long as overlapping dives read stronger and
  one route crossing itself does not.
- Whether the photo card reuses `MediaPlaceStrip` or a smaller strip of its
  own, as long as a thumbnail opens the media viewer.
- How many thumbnails a photo card shows and how many species a sightings
  card lists (five was the design's number).
- Whether the species picker reuses step 2's gear picker or the app's
  species picker.
- Query shapes, as long as each reads the filter as stated and returns
  light rows.
- The routes for Open track, Open route and Open trip, taken from the
  router.

## Decisions

Made by the maintainer:

- Every layer follows the Insights filter through its record's dive;
  records with no dive show only under no filter; planned dives skip the
  logged-dives rule and obey the rest of the filter.
- The ten layers and what each shows, as proposed in a mockup and accepted
  without change. The maintainer asked the designer to use their own
  judgement for the detail, so everything below is the designer's call.

The designer's own calls:

- GPS tracks and underwater routes are two layers, not one.
- Underwater coverage is a fixed 5 m band either side of each route, drawn
  from underwater routes only, with no area figure.
- Photos are count squares; thumbnails live in the card.
- Extremes are northernmost, southernmost and highest altitude.
- Planned dives are planned entries in the log, not the planner's saved
  plans.
- Tracks and routes carry a glyph at their start that takes the tap, rather
  than making lines tappable.
- Tracks and routes are capped at the newest, with the cap stated.
- Three panel sections and their names.
- One selection for the whole map, and fit-all over every layer that is on.
- The automatic refit still frames sites only.
- Entry and exit points count dives that have a fix, not those that lack
  one.
- Videos count as photos, as on the photo library map.
- A sighting is one species on one dive.
- A record whose dives can never be in scope is treated as a record with
  no dive: shown with no filter, hidden under any filter.
- A photo on several dives is in scope when any of them is.
- Marks that belong at one position each take a fixed place around it.
- Photo density shares the heat map's ramp with Dive density.

Settled while building:

- On screen the layer is "Underwater tracks" and the section "Tracks and
  trips", the app's own word (see the note under Goals).
- A track with no position is described as "isn't placed on the map"; the
  app has no word "anchor" a diver reads.
- Map marks have tap targets smaller than the usual minimum, so a site and
  the marks around it all stay reachable; and an underwater track's glyph
  has a place above its site, since it is anchored there by default. Both
  found by looking at screenshots of several layers on at once.
- Side trips are not drawn as trips of their own; their dives and stops
  count for the larger trip, as on the Trips list.
- A GPS track is titled by its name, else by when it started, as the
  Tracks list titles it (not by its device).
- The extremes' flags show the record's name alone; a latitude on a flag
  would read as noise.

Settled in review:

- The map draws at most 40 GPS tracks and 40 underwater tracks, the
  newest: the Tracks overview's own limit (`kTracksOverviewLimit`), which
  was measured against the cost of decoding and simplifying a track.
- A photo spot's View dives opens only dives the map counts. A photo on a
  planned dive, or on one excluded from statistics, is still drawn with
  no filter on, but that dive is not behind its spot.
- Photo density and Underwater coverage report frame points (the photo
  spots, and the tracks' anchors), so a map that shows only one of them
  is not called empty and fit-all frames it.
- The drawn lines are released when no layer draws them, rather than
  kept for the app's life.
- A card is never taller than the map: its title and actions stay put and
  the part between scrolls. A flag can hold every record (a new diver at
  one site), which is more rows than a phone on its side has room for.
  With too little room even for the title and actions (a phone on its
  side with the layers panel open leaves about 80 px), the whole card
  scrolls instead. The Sites card is built on the same frame, so it
  follows the same rule; before, it was a fixed column that the slot's
  new height limit cut off.
- A flag's and a trip name's box follows the diver's text size, so large
  text is shown whole rather than cut off half way down its line.
- A dive's entry and exit triangles say which of the two they are to a
  screen reader, and the legend counts fixes as "Dives with a GPS fix: N
  of M", which reads correctly for one dive as for many.
- A GPS track with no line to draw (it never got a fix, or its line
  cannot be read) is counted in the legend once every line has loaded
  or failed, as every other record with no position is.
- A legend's Retry also reloads the provider its layer reads from (the
  Records page's records, the species list a picked species is checked
  against), and a failed site load reports no frame points rather than
  a load still in progress, so it cannot hold fit-all back.
- A GPS track that starts on a site in view (within about 28 m, which
  zooming never separates) has its glyph in a place of its own above the
  site, since the site's bubble is drawn on top and would take its tap.
  Every other track keeps its glyph on its start.
- Fit-all frames whatever the layers that are on have drawn so far, and
  does not wait for one still loading. Only the empty state waits.
- A planned site's "Next" is read again when the day turns, with no
  table written: it is counted from the start of today.
- Underwater coverage counts a track as present only while it has a band
  to draw or may yet have one. A track that has loaded with fewer than
  two points (or cannot be read, or is gone) gives no frame point, so a
  map of only such tracks shows the empty state, and the legend counts
  them in place of the swatches. Underwater tracks still frames every
  anchor, since it draws a glyph at each.
- Photo density's legend counts the photos with no position under its
  strip, as the Photos block does, so the count is there with only this
  layer on.
- The GPS tracks legend drops its start symbol once every track is known
  to have no line, leaving the count of those tracks.
- A count on a mark is written in the language's short form (12K, 60K,
  1.2M) wherever that is shorter than the number; a screen reader hears
  the whole number. German writes thousands whole and Arabic's short form
  is a word, so those keep the digits.
- "Today on" for a planned site's next date means from the start of
  today, so a dive planned for this morning is still next this afternoon.
- The Trips legend shows the route mark only when a route is drawn, and
  Photo density's legend says "None in this view" when it has no photo.
- A merged mark that zooming can no longer separate spreads its marks in
  place only up to 8 of them. With more, on Entry and exit points and on
  Photos, a tap opens one card for them all: the dives (with their site
  when they share one, the days they span and View dives), or the photos
  as one spot with the newest of them. Those are the two layers whose
  marks pile up at one position: every dive from a home site, and photos
  carrying their own GPS position a few metres apart. The limit is where
  the cluster plugin's circle becomes a spiral; a spiral of a home site's
  dives runs far off the screen. The other layers hold few marks at a
  point and keep spreading them, as Sites does.
- A count beside a small mark (a triangle, a ring, a glyph) starts at
  the mark's corner and grows away from it, so a three digit count does
  not cover the mark it counts.
