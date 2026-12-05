# Built-in marine charts: design

**Date:** 2026-12-04
**Release:** v1.8.8
**Status:** design approved in conversation; this document awaits approval

## Intent

Divers use charts to answer a few practical questions: where is the wreck
buoy or the mooring, where does the marine park start, where does the bottom
drop away, and how deep is the water off this beach. Today Submersion's maps
show streets, topography or satellite imagery, so a diver answers those
questions in a separate chart app and then comes back to log or place a site.

This feature puts chart information on every interactive map in the app, as
layers the diver switches on from the existing map layers button:

- a depth-shaded **Nautical** basemap, worldwide
- **Seamarks** (buoys, lights, wrecks, moorings, restricted areas), worldwide
- **NOAA charts** (official US nautical charts with soundings), US waters only
- **Depth contours** drawn from the app's own bathymetry, following the map
  view

The main moments it serves: placing a new site on the right spot (the
location picker), looking over a site before a dive, and reading the area
around a logged dive. It also has to work at a remote shore entry with no
signal, so region downloads carry the chart layers too.

## Goals

- One layers menu on every map that has the map controls column: pick one
  basemap, switch any combination of chart overlays on.
- Every choice in that menu is a per-diver setting, synced across devices,
  and the same switches appear in Settings > Appearance next to Map style.
  The menu and Settings can never disagree (the rule set by #3386).
- Depth contours follow the map view: zoomed in near the coast, depth shows
  anywhere data exists, including places with no site yet.
- Depth figures follow the diver's depth unit: contour labels and NOAA
  soundings in metres or feet.
- Region downloads save the basemap plus NOAA charts and depth data when
  those switches are on.

## Non-goals

- Navigation. Nothing here is fit for navigating a vessel, and the NOAA
  attribution says so.
- Tappable seamarks (tap a wreck to read its name or create a site there).
  That needs our own vector seamark rendering; it can come later, plugged
  into the same layer stack.
- Seamarks offline. OpenSeaMap publishes no bulk-download policy, and the
  OpenStreetMap tile policy forbids prefetching for offline use. Seamarks are
  cached as the diver browses, never downloaded in bulk.
- Charts outside the US from other national hydrographic offices.
- Our own tile server or a backend of any kind.
- Changing how the 3D seascape looks or which bathymetry sources it uses,
  beyond draping the Nautical basemap when the diver picks it.

## Anti-goals

These would make the feature a failure even if it technically works:

- Hammering volunteer or free services: bulk-downloading OpenSeaMap tiles,
  or the depth layer firing a burst of grid fetches on every pan.
- Showing depth in the wrong unit, or a NOAA chart in feet for a metric
  diver.
- Visible seams or double-dark bands where neighbouring depth squares meet.
- Caching placeholder images ("Map data not yet available") as if they were
  real tiles.
- Clutter on small thumbnails (site list tiles, track thumbnails).
- A depth overlay that silently disappears offline for a region the diver
  downloaded for exactly that purpose.

## What exists today

- **Basemaps.** `MapStyle` (`lib/core/constants/map_style.dart`) has
  `openStreetMap`, `openTopoMap` and `esriSatellite`. `MapTileConfig`
  (`lib/core/constants/map_tile_config.dart`) maps each to a URL template,
  max zoom and attribution. The style is a synced per-diver setting
  (`diver_settings.map_style`, `settingsProvider.mapStyle`, `setMapStyle`).
- **Layers button.** `MapStyleButton`
  (`lib/features/maps/presentation/widgets/map_style_button.dart`) is a
  popup of the three styles. It sits at the top of `MapCornerControls`,
  which 22 maps use. The species map has its own `SpeciesMapLayersButton`
  built on `MenuAnchor`, which is the pattern the new menu follows.
- **Tile layers.** 12 maps build their basemap with `submersionTileLayer(ref)`
  (`lib/features/maps/presentation/widgets/submersion_tile_layer.dart`);
  others construct a `TileLayer` themselves. Tiles go through
  `TileCacheService` (FMTC 10.1.1): a browse store (capped, swept) and a
  store per downloaded region.
- **Attribution.** `MapAttribution` shows the basemap's credit only.
- **Depth overlay.** Since August 2026 a water-drop app-bar button
  (`DepthOverlayToggleButton`, on the Sites map and the nav-track align page)
  switches `seascapeAppearance.mapDepthOverlay`, a synced flag.
  `BathymetryDepthOverlayLayer` then draws ONE 8 km square around the
  selected site: the seascape depth ramp plus contour lines, rendered to a
  PNG by `buildBathymetryOverlay` and shown in an `OverlayImageLayer`. Hosts:
  `site_map_content.dart`, `site_map_page.dart`, `site_detail_page.dart`,
  `site_detail_page_fullscreen_scape.dart`, `nav_track_align_page.dart`,
  `catalogue_site_map_strip.dart`.
- **Bathymetry.** `BathymetryRepository` caches grids per quantized cell
  (`quantumDeg` 0.02 degrees, 8 km span, `quantize(GeoPoint)`), with a
  byte budget (`bathymetry_cache_budget.dart`) and transient-failure retry in
  `bathymetryGridProvider`. Contour levels come from
  `resolvedContourLevels` (Auto or Custom, in the diver's depth unit).

## Verified facts about the sources

Probed on 2026-12-04:

- **Esri Ocean.** `https://services.arcgisonline.com/ArcGIS/rest/services/Ocean/World_Ocean_Base/MapServer/tile/{z}/{y}/{x}`
  and `.../Ocean/World_Ocean_Reference/MapServer/tile/{z}/{y}/{x}` (labels)
  both answer. Near shore (Florida Keys) zoom 14 and 15 return HTTP 200 with
  a "Map data not yet available" image; zoom 12 is real. So the native zoom
  must be capped (13) and the map overzooms past it. Same Esri terms as the
  satellite style already in use. Credit: "Esri, Garmin, GEBCO, NOAA NGDC,
  and other contributors".
- **NOAA.** The tiled endpoints (`MarineChart_Services/NOAACharts` tile and
  WMTS tile) return 400/404. The dynamic export endpoint works:
  `https://gis.charttools.noaa.gov/arcgis/rest/services/MCS/NOAAChartDisplay/MapServer/exts/MaritimeChartService/MapServer/export`
  with `bbox` (EPSG:3857), `bboxSR=3857`, `imageSR=3857`, `size=256,256`,
  `format=png`, `transparent=true`, `f=image`. It honours
  `display_params={"ECDISParameters":{"version":"10.9.1","DynamicParameters":{"Parameter":[{"name":"DisplayDepthUnits","value":N}]}}}`
  where 1 is metres and 2 is feet (the service default is feet). The WMS
  server ignores that parameter, so the export endpoint is the one to use.
  The export endpoint tolerates extra WMS-style query parameters, so
  flutter_map's `WMSTileLayerOptions` with `baseUrl` set to the export
  endpoint and the parameters above in `otherParameters` produces a working,
  deterministic URL per tile (verified byte-identical to a hand-built export
  request). Outside US coverage it returns a small fully transparent PNG.
- **OpenSeaMap.** `https://tiles.openseamap.org/seamark/{z}/{x}/{y}.png`
  answers with transparent PNGs. No published usage or bulk policy found.
- **Web app.** All three new sources send `Access-Control-Allow-Origin`
  (Esri and OpenSeaMap `*`, NOAA echoes the origin), so the layers work in
  the web build too; it has no offline downloads to worry about.
- **FMTC 10.1.1** downloads a region from a `TileLayer` that has either a
  `urlTemplate` or `wmsOptions`, so NOAA tiles can be downloaded with the
  same machinery.

## Approaches considered

1. **Ready-made map images through one shared layer stack (chosen).** Seamarks
   from OpenSeaMap tiles, NOAA through the export endpoint, depth from the
   existing overlay renderer extended to follow the view, Nautical from Esri
   Ocean. Every map's basemap call becomes one shared stack, so layer order
   and the thumbnail rule live in one place. Seamarks are pictures, not
   tappable. Cheapest, worldwide, fits the existing menu and downloads.
2. **Draw seamarks ourselves from OpenStreetMap data.** Tappable wrecks with
   name, charted depth and "Create site here", and offline-capable. Dozens of
   IALA symbols, rate-limited query servers, roughly half a PR on its own.
   Deferred; it plugs into the stack from approach 1.
3. **Add overlay layers map by map.** Dropped: with about 25 maps the order
   and the thumbnail rule would drift, which is why `submersionTileLayer` was
   extracted in the first place.

The diver chose approach 1.

## Design

### Settings

- `MapStyle` gains `nautical`. Stored as its name in the existing
  `diver_settings.map_style` column; an older app version reads an unknown
  name as `openStreetMap` (`MapStyle.fromName`), which is acceptable.
- Two new synced per-diver settings: `mapSeamarks` and `mapNoaaCharts`, both
  `bool`, default `false`. New `diver_settings` columns, following the
  precedent of the deco zone switch (#5291): table column, ladder rung, the
  before-open settings column backstop, repository read and write, the
  diver-settings conflict field catalogue, and a sync fallback test.
  Defaults apply to fresh and existing rows alike (both are off), so there
  is no backfill.
- The depth contours switch IS the existing
  `seascapeAppearance.mapDepthOverlay` flag. No new storage for it.
- Notifier setters: `setMapSeamarks(bool)`, `setMapNoaaCharts(bool)`, and the
  existing `setSeascapeAppearance(... mapDepthOverlay ...)`.

### Shared layer stack

One function (working name `submersionMapLayers`) replaces every map's
basemap construction. It returns the layers in this order, bottom to top:

1. Basemap (for Nautical: Ocean Base, then Ocean Reference labels)
2. Depth contours (viewport depth layer, below)
3. NOAA charts
4. Seamarks

The map's own layers (markers, tracks, polylines, attribution) follow.
NOAA sits above depth because, in US waters, the official chart is the
better depth source; seamarks stay on top so buoys are never hidden.
NOAA's export paints every pixel of US water, so while depth contours are
on the NOAA layer is drawn at 60% opacity and the contours show through
(decided after the first screenshots); with depth off it stays solid.

A parameter says whether the map shows overlays. Maps with
`MapCornerControls` (the layers menu) show all of them. Thumbnails (site
list tile, GPS track thumbnail, empty-state maps and the like) get the
basemap only. One small map sits between those: the 200 px map card on the
site detail page has no layers menu but shows depth today, so it keeps depth
contours (when the switch is on) and gets no NOAA charts or seamarks (my
call). The catalogue site map strip has the layers menu, so it shows every
overlay like any other map with one. Every place that hosts
`BathymetryDepthOverlayLayer` today keeps showing depth when the switch is
on, now through the viewport layer, and that old site-anchored layer is
removed.

The builder inventories every `FlutterMap` in `lib/` (the `TileLayer(`
call sites) and routes each through the stack, except the region download
machinery, which builds its own layers (see Offline).

### Layers menu

`MapStyleButton` becomes a `MenuAnchor` menu, styled as today (round, raised,
44 px, layers icon) and opening:

- **Basemap**: Street, Topographic, Satellite, Nautical as a radio list, the
  current one checked.
- divider
- **Chart overlays**: three switches with a one-line hint each:
  - Seamarks: "Buoys, lights and wrecks"
  - NOAA charts: "US waters only"
  - Depth contours: "Zoom in near the coast"

Menu width follows `SpeciesMapLayersButton`: 320, narrower on a phone too
narrow to hold it. The app-bar `DepthOverlayToggleButton` is removed from the
Sites map and the nav-track align page; the menu is the one place to switch
depth on. Where the species map shows both its own layers button and the
corner controls, both stay: species layers are species-specific.

### Settings > Appearance

Under Map style (which gains Nautical), three switches with the same labels
and hints as the menu.

### Nautical basemap

`MapTileConfig` gains the Ocean Base URL and attribution. The Ocean
Reference labels layer is part of the style, drawn above the base inside the
basemap slot. Both use `maxNativeZoom` 13 so tiles past 13 are stretched from
13, never fetched as placeholders. The map's own maximum zoom for this style
is left to the builder, between 16 and 18, so overlays can be read when
zoomed in.

The 3D seascape drapes the chosen basemap today. With Nautical chosen it
drapes Ocean Base only (no Reference labels, which would be unreadable on
terrain), fetched at native zoom 13 or lower (my call).

### Seamarks overlay

A transparent `TileLayer` on the OpenSeaMap seamark template, with the app's
user agent, through the browse cache only. Credit: "OpenSeaMap
contributors". The builder picks the minimum zoom at which it draws (seamark
tiles are empty when zoomed far out).

### NOAA charts overlay

A `TileLayer` with `WMSTileLayerOptions`: `baseUrl` the export endpoint,
`otherParameters` carrying `f=image`, `size=256,256`, `bboxSR=3857`,
`imageSR=3857`, `format=png`, `transparent=true` and `display_params` with
`DisplayDepthUnits` 1 for a metric diver and 2 for an imperial one. A unit
change gives new URLs, so the cache never shows the other unit. Through the
browse cache (and region stores; see Offline). Credit: "NOAA Office of Coast
Survey. Not for navigation."

### Depth contours, following the view

A new layer replaces `BathymetryDepthOverlayLayer`:

- Draws only at zoom 12 and closer. Further out it draws nothing.
- Chooses the bathymetry cells under the visible area from a lattice whose
  points are multiples of the bathymetry quantum, spaced so neighbouring
  8 km squares just meet. Cache keys therefore stay on the existing quantized
  keys, and panning back over an area reads the local cache.
- Loads at most 16 squares per view, nearest the view centre first, with at
  most 4 requests in flight, and only after the camera has been still
  briefly, so a pan does not fire a burst (my call). On a wide desktop window
  at zoom 12 the edges of the view can stay blank until the diver zooms in.
- Renders each square with the existing `bathymetryOverlayProvider` (depth
  ramp and contour lines, Auto or Custom levels) and clips each to its own
  lattice tile, so overlapping squares never double-tint.
- No data at a square (inland, gap in the sources): that square draws
  nothing, with no message. The existing transient retry in
  `bathymetryGridProvider` still applies.

**Fixed colour scale (the diver's choice).** Every square uses the same
scale, so colours and lines match where squares meet. The ramp runs from
0 to the diver's seascape ramp range when they set one
(`rampMaxDepthMeters`), otherwise 0 to 60 m; deeper water takes the
darkest colour. Today the overlay falls back to each square's own deepest
point, and Auto contour levels are also picked from that point
(`resolvedContourLevels(maxDepthMeters: grid.maxDepthMeters)`), so both
change for the map: Auto picks its step from the fixed range, and lines
continue at that same step past the end of the range, so a 100 m wall
still gets its lines (my call). Deeper than five times the range (300 m
by default, past any diveable depth) only every 25th line is drawn, so a
wall to thousands of metres does not pack hundreds of lines into one white
band (code review round 3); the rule depends on depth alone, so squares
still meet at their seams. Custom levels are used as the diver set
them. The 3D seascape keeps its own scale.

**Labels along the contour lines (the diver's choice).** Depth values are
written along the lines, in the diver's depth unit, using the level labels
`resolvedContourLevels` already produces:

- A separate text layer above the depth images, drawn in screen space so
  the text stays a readable size at every zoom instead of scaling with the
  picture. The PNG squares stay label-free.
- Text follows the line's direction, is never upside down, and has a halo
  so it reads on every basemap in light and dark themes.
- Labels come from the same contour polylines, converted to map
  coordinates, taking only the part of each line inside its square's own
  lattice tile, so overlapping squares never label a line twice.
- Labels that would overlap each other, or sit on a line too short on
  screen to hold them, are dropped; when space is short, major levels win.
- Custom levels are all labelled, as they are in the seascape.

Lattice spacing, the debounce length, the clip method, label spacing along
a line and the exact collision rule are the builder's.

### Attribution

`MapAttribution` lists the basemap's credit plus one line per overlay that is
switched on and shown on that map. The app has no licences page listing map
credits, so the map's attribution is where Esri Ocean, OpenSeaMap and NOAA
are credited; depth contours add no map credit (the bathymetry sources are
credited where the seascape already shows them).

### Offline

The region download dialog downloads, into the region's own store:

- the current basemap, as today (for Nautical: Ocean Base and Ocean
  Reference, capped at native zoom 13)
- NOAA chart tiles, when that switch is on
- the depth squares covering the region, when depth is on

The tile estimate shown before download counts every tile layer it will
fetch. Seamarks are never downloaded; when the switch is on, the dialog says
seamarks stay online only. NOAA tiles are rendered on request, so a large
region takes noticeably longer; the existing progress UI covers that.

Downloaded depth is pinned to its region (my call). A square fetched for a
region download sits outside the 128 MB bathymetry cache budget and its
sweep, survives a `selectionGeneration` bump, and is deleted with the
region unless another region still holds it. Each region pins at most 400
squares (about 160 by 160 km); for a bigger region the download takes the
central 400 and the dialog says depth covers only the middle of the area.
The pin record lives with the bathymetry grids in `LocalCacheDatabase`,
keyed by the region id from `cached_regions` (`app_tables.dart`), since
the two tables sit in different databases.

### Units and the range of divers

- Contour labels and NOAA soundings in the diver's depth unit.
- Check at both ends: a world-zoomed map (no depth, NOAA blank outside the
  US), a site map with thousands of pins, a 6 m reef site and a 60 m wall,
  phone and desktop widths for the menu, light and dark themes.

### Localization and docs

- New strings in every locale the app ships.
- User docs: the layers menu, the four new layers, what is and is not
  offline, and the not-for-navigation note.

## Testing

TDD per the repo. At least:

- `MapTileConfig` for Nautical: URLs, native zoom cap, attribution.
- NOAA URL building: export endpoint, parameters, unit 1 and 2.
- Depth lattice: the cells chosen for a view, the cap of 16 squares and 4
  in flight, nearest-first order, nothing below zoom 12.
- Fixed scale: two neighbouring squares of different depth get the same
  ramp colour for the same depth and the same Auto levels; lines continue
  past the end of the range.
- Contour labels: unit, upright text, one label per line piece across an
  overlap, collisions dropped with majors kept.
- Pinned depth: survives the budget sweep and a generation bump, released
  with the last region that holds it, capped at 400 per region.
- Settings: new columns persist, migrate, sync, default off; Nautical round
  trips through `MapStyle.fromName`.
- Layers menu widget: selecting a basemap and toggling each overlay writes
  the setting; Settings > Appearance shows the same state.
- Layer stack: order; thumbnails get the basemap only.
- Attribution lists active overlays.
- Region download: tile count and layers include NOAA when on, seamarks never.

## Left to the builder

File layout, names, the minimum zooms for seamarks and NOAA, the Nautical
style's maximum map zoom (16 to 18), lattice spacing, debounce, clip method,
exact strings, and how to sequence the work. Build order agreed: layers menu,
Nautical and Seamarks first, then NOAA, then depth following the view, then
offline.

## Decisions after the builder check

The diver chose:

- a fixed colour scale for depth (0 to 60 m, or their seascape ramp range)
- depth labels written along the contour lines

Calls I made, marked "(my call)" above:

- depth draws from zoom 12, loads at most 16 squares per view, 4 at a time
- downloaded depth is pinned to its region, up to 400 squares each
- the site detail map card keeps depth only
- the 3D seascape drapes Ocean Base, without labels, when Nautical is chosen
- Auto contour levels take their step from the fixed range and continue
  past it
