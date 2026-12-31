# One 3D terrain view for every dive site

Status: draft for approval. No issue yet (one is opened before the first PR).

Builds on the 3D lake map, see
[2026-12-13-lake-map-integration.md](2026-12-13-lake-map-integration.md), and on
the open pull requests #6210, #6211, #6213, #6215, #6216 and #6217, which this
design treats as its starting state.

## Why

A dive site in a lake of the lake pack opens in the lake renderer: free flight,
a GPU scene, detail that streams in. Every other site (the sea, and lakes
outside the pack) opens in the older seascape: an orbit camera around one fixed
8 km box drawn on a canvas. The two look different, are steered differently and
offer different tools, and which one a diver gets depends on where the data
comes from, which the diver neither chose nor sees.

The maintainer wants one 3D view everywhere: the lake view.

## Goals

- A site with terrain opens in the lake renderer whether it lies in a pack
  lake, in the sea, or in a lake outside the pack. Same camera, controls,
  shader look, overlays, chart view, settings menu and playback.
- Sea terrain is not a box around the site. It grows around where the
  camera looks, so a diver can fly along a coast.
- The vertical scale follows one rule: true to scale, with the existing
  per-site slider to raise it.
- The tools sea sites have today and the lake renderer lacks (a depth
  read-out under the pointer, a compass) exist in the lake renderer, for
  lakes too.

## Non-goals

- A "whole sea" page like the whole-lake map, or a list of sea areas.
- New bathymetry sources, a hosted sea tile pack, or a second cache.
- Changing how pack lakes are drawn, apart from gaining the read-out and
  the compass.
- The lake map on the web. The web build keeps the seascape.
- The seascape's metre axes. The chart view's scale bar (#6217) replaces
  them.
- Dives and tracks with no position at all. Their standalone seascapes
  (`_DiveSeascapeStandalone`, `_NavTrackSeascapeStandalone`), which can draw
  a synthesized sea floor, stay as they are.
- Changing how the bathymetry sources or the resolver react to an HTTP
  error. The 2D map shares them.

## Anti-goals

These would make the result a failure even if it works. They are the author's
proposal, not something the maintainer dictated.

- Opening a site costs the free public bathymetry services more than it
  does today. Today that is one square, cached for good.
- Terrain that was not measured: no filling of gaps, no smoothing of a
  source's holes into sea floor, no water drawn where nothing is known.
- A pack lake view that changes look, speed or memory use.
- A site that showed terrain before and shows a blank or a spinner now,
  online or offline.
- A release in which sea sites have lost a tool or detail they had.

## What exists today

Stated as of #6217.

- `SiteTerrainPane` is the pane behind the site card, its full screen and
  the sites map. Its `build` asks `siteLakeProvider`; with a lake it returns
  `SiteLakePaneBody`, otherwise it builds the seascape from
  `siteSeascapeProvider`. Three more places make the same lake-or-seascape
  choice on their own: `_DiveAtSite` in `spatial_site_page.dart`,
  `NavTrackSeascapePage`, and `LakePositionPage` (dives and tracks without a
  site, #6211 and #6213), which shows a `fallback` when
  `positionLakeProvider` finds no lake.
- Whether a site has terrain at all is decided by one grid:
  `bathymetryGridProvider(BathymetryRepository.quantize(location))`, the
  8 km square around the site's own 0.02 degree cell. `SiteScapeModeToggle`,
  `_DiveAtSite` and `NavTrackSeascapePage` test that same grid, and it is
  the grid the seascape draws. A diver who has opened a site has it cached.
- Only `LakeTerrainView` takes a `LakeWater`. It reads four things from it:
  a bounding box (camera start, camera bounds, the root tiles), a zoom
  range, a water level, and the identity its host keys the view by. The
  camera builders take the `LakeBbox`. `TerrainStreamer` takes a selector,
  `readTile`, `rejectTile` and the water level; `readTile(z, x, y)` returns
  the bytes of a Terrarium elevation tile, decoded by `ArchiveTileDecoder`.
  `TerrainLodSelector` holds a fixed list of root tiles and refines towards
  the camera. A tile that fails is retried per tile, after 1 s doubling to
  60 s.
- The scene around the terrain (paths, markers, features, playback) comes
  from a `LakeSceneSubject` (#6211): a site or a bare position. Its overlay
  type `LakeSiteOverlay` carries a `LakeWater`, and "the diver's sites
  here" is `lakeSitesProvider(water.id)`.
- Sea depth already streams in 2D, where the diver has switched the depth
  layer on (`mapDepthOverlay`, off by default). `depth_lattice.dart`
  divides the globe into a fixed lattice of squares: rows 0.06 degrees
  apart, columns a whole number of 0.02 degree quanta apart that depends on
  the latitude. Each square is the grid `BathymetryRepository.getGrid`
  serves for a quantized cell: 8 km wide (ETOPO widens its own request to
  10 km), at most 120 by 120 cells, so about 67 m a cell.
  `DepthContoursLayer` admits at most 16 squares a view
  (`kDepthMaxSquares`), nearest the centre first, 4 loading at once
  (`kDepthMaxInFlight`), from zoom 12 in, and only once the camera has
  rested for `kDepthSettleDelay`. Those caps live in that layer, not in the
  repository. Each square is resolved on its own by `BathymetryResolver`
  (NOAA coastal DEM, EMODnet, GMRT, ETOPO, swissBATHY3D, the lake pack) and
  cached in `bathymetry_cache` under a 128 MB budget. A downloaded map
  region pins up to 400 squares for offline use.
- Squares overlap their neighbours by about 1.3 km north to south. East to
  west the overlap depends on the latitude: about 1.3 km at the equator,
  under 300 m at 30 degrees, and close to nothing just poleward of a few
  latitudes where the column step changes.
- A site's own square is a lattice square only by coincidence. The lattice
  takes every third quantum north to south and every third to Nth east to
  west.
- Near a site the seascape also loads sharper patches as the diver zooms in
  (`BathymetryLodStage`: 6 km, 4 km and 1 km spans around the site, the last
  at up to 600 cells a side), one stage at a time. Only sources finer than
  the base square gain from them: the NOAA coastal DEM and swissBATHY3D.
- Errors are not visible to a caller. A source throws
  `BathymetryFetchException` with the status only in its message, the
  resolver tries the next source in the same resolve, and `getGrid` returns
  a grid, a provisional grid (not cached) or null.
- Vertical scale: the seascape stretches depth automatically, up to 8 times
  (`computeVerticalExaggeration`), unless the site has an override in
  `seascapeVerticalExaggerationOverrides`. The lake renderer draws true to
  scale unless the site has an override (`lakeExaggerationOf`).
- The lake renderer is offered on native builds only (`lakeMapOffered`), and
  a device without Flutter GPU reports `LakeViewStatus.unsupported`, after
  which every pane keeps its seascape for the session
  (`lakeRendererUnsupportedProvider`).

## Approaches

Three ways to give the lake renderer sea terrain were weighed.

| | A. Site box | B. Streamed squares | C. Public terrain tiles |
| --- | --- | --- | --- |
| Data | The site's 8 km grid and zoom patches, cut into tiles | The site's grid first, then the depth lattice's squares around the camera | Ready-made global elevation tiles from a public host |
| Extent | Ends 4 km from the site | Follows the camera | Unlimited |
| New network behaviour | None | The 2D depth layer's, now also from 3D | A new host |
| Sea floor detail | As today | As today | Far coarser than today |

**Chosen: B.** The maintainer picked streaming over the box. It costs less
than first estimated, because the 2D depth layer already has the lattice, the
cache, its budget and offline regions. C was dropped because its sea floor is
a one arc-minute global model (ETOPO1), and in the tiles sampled the sea is
flat from zoom 11 on, so the reefs and walls sea sites show today would be
gone. A survives twice: as how a sea view opens (see below) and as the
fallback, where the seascape still draws the site box.

## Design

### 1. The renderer reads a terrain, not a lake

`LakeTerrainView` stops taking a `LakeWater`, and the camera builders stop
taking a `LakeBbox`. They take a terrain description with what they actually
use:

- an identity and revision, for the view's key;
- where the camera starts and how far it may go;
- the water level (0 for the sea);
- the zoom of the root tiles, the finest zoom, and how many virtual levels
  to cut below it;
- which root tiles to hold for a given camera position;
- a source of decoded elevation tiles (`DecodedTile`), with a way to report
  a tile that failed and a way for the source to say that a tile's data
  has changed.

A pack lake's terrain is built from its `LakeWater` and the tile repository
and behaves exactly as now: fixed roots over the lake's box, the pack's zoom
range, two virtual levels, the lake's level. This step is a refactor with no
visible change and lands first, on its own.

The overlay loses its `LakeWater` the same way: `LakeSiteOverlay` carries the
terrain description, and the diver's other sites come from a provider the
terrain names (the sites in the lake, or the sites near the place at sea).

### 2. A sea terrain

A sea terrain serves tiles by resampling depth grids. It has three kinds, in
this order of preference where they overlap:

1. a sharper patch around the place (section 6);
2. the place's own square, the grid that decides today whether the site has
   terrain;
3. lattice squares.

**Opening costs nothing new.** A view opens on the place's own square alone,
which a diver who has opened the site before has cached, and which also works
offline. The box a diver sees at first is the box the seascape shows today.

**It grows when the diver flies.** Once the camera has moved and rested for
`kDepthSettleDelay`, the terrain admits the lattice squares nearest the point
the camera looks at, at most `kDepthMaxSquares` of them, at most
`kDepthMaxInFlight` loading at once, by the view's own count. Squares the
camera has left go through the streamer's dropped-tile cache and the grid
cache like any other.

**Tiles.** One fixed zoom for the roots, chosen so a tile is never wider than
a lattice step (zoom 13: at most 4.9 km), so a tile draws on a few grids.
Elevation is `-depth`, encoded as Terrarium so the mesh workers stay as they
are. Each tile is sampled with a one pixel border so neighbours meet without
a crack. The roots are the tiles under the grids the terrain holds, and they
change as grids come and go, so the selector gains roots that can change
between selections.

**A tile is built from what is there.** It does not wait for every grid that
could reach it. When a grid arrives later, the terrain reports the tiles it
touches as changed and they are built again.

**Loading and failure are per grid, not per tile.** The terrain asks
`BathymetryRepository.getGrid` once for a square and keeps the answer for as
long as the view lives: a grid, "no water here", or a provisional grid.
Provisional grids are not cached by the repository, so without this every
tile cut from one would resolve it again. A square that came back null
without a definite answer is asked again after a back-off of its own, the
streamer's 1 s doubling to 60 s, counted per square. That is the whole of
this design's manners towards the services: EMODnet and ETOPO are served by
ERDDAP, whose documentation asks clients to run one request at a time and
whose default throttle processes two an address at once, and GMRT is one
academic server with no published limit. The view never asks at once for
more than the 2D layer may, never asks twice for what it holds, and never
prefetches beyond the admitted squares.

**Seams.** Neighbouring grids can come from different sources with different
vertical references (EMODnet is lowest astronomical tide, ETOPO is close to
mean sea level, the NOAA coastal mosaic mixes several, GMRT does not state
one). Where two grids both have a value, the tile blends them across their
overlap, so a difference shows as a gentle ramp. A cell only one grid knows
keeps that value. A cell no grid knows stays empty. Where the overlap is too
narrow to blend (east to west at some latitudes), a step between two sources
remains. That is accepted: the alternatives are to alter measured cells or to
change the lattice the 2D layer and offline pins share.

**Offline.** Squares pinned by a downloaded map region are read like any
cached square, so a region saved for the 2D map flies in 3D with no further
download. Nothing new is added to the offline pages.

**Lakes outside the pack** are sea terrains too. Their water level is the one
their grids already use.

### 3. Depth read-out and compass

- **Depth read-out.** With a mouse, the point of terrain under the pointer
  shows its depth (in the diver's unit) and position, as the seascape's
  hover tooltip does. With touch, a long press does the same, since one
  finger already looks around. The camera's existing ray-to-ground query
  gives the point. No read-out where there is no terrain.
- **Compass.** A small rose in a corner shows which way is north from the
  camera's heading; tapping it turns the view north. Hidden in the chart
  view, which is always north up.

Both work in every lake renderer view, pack lakes included, and land before
sea sites switch over.

### 4. True to scale

A sea terrain is built with `lakeExaggerationOf(override)`: 1.0 unless the
site has an override. Existing overrides are kept as they are. Sites that
relied on the automatic stretch look flatter from a distance than they did;
the slider in the settings menu is how a diver raises them, and it now starts
from 1.0 for every site.

### 5. Sites use it

Every place that chooses between the lake renderer and the seascape
(`SiteTerrainPane`, `_DiveAtSite`, `NavTrackSeascapePage`, `LakePositionPage`)
chooses in this order, where the lake renderer is offered, has not been found
unsupported, and the sea terrain is switched on (see Rollout):

1. A pack lake whose terrain loads: the lake's terrain, as now.
2. A place whose own square has data, by the same
   `bathymetryGridProvider` test as today: the sea terrain.
3. Otherwise: today's messages (no coordinates, no data, pack still
   loading), or for a position without a site, today's fallback.

The seascape remains for the web, for a device without Flutter GPU, and for a
sea terrain that reports `failed` or `empty`, with the same remember-and-retry
behaviour the pane has for a lake that would not load. It is not offered as a
choice.

What a diver sees at sea, compared with a pack lake:

- Same camera, gestures, chart view, overlays, playback and settings menu.
- Depth colours use the lake renderer's ramp (deepest colour at 250 m),
  unless the diver set a ramp range. The legend follows.
- Contours use the lake renderer's rule: automatic spacing of 25 m and 5 m
  (100 ft and 20 ft), or the diver's custom levels.
- The credit lists every source among the grids drawn, and changes as they
  come and go. Tapping it opens the same sources sheet.
- No "whole lake" button.
- The tile activity mark shows while grids are on their way.

### Rollout

The sea terrain sits behind a build flag, as the lake map did while it was
new (`LAKE_MAP` in `lake_map_availability.dart`): a `bool.fromEnvironment`
that is off by default, read through a provider so a test can switch it.
With the flag off, step 2 of the choice above is skipped and every place
behaves as it does today. Pack lakes are not behind this flag. A later pull
request turns the default on, once the view has been tried on more devices;
the flag then stays as a way to build without it.

### 6. Sharper terrain near the site

The zoom patches the seascape loads around a site stay available, one stage
at a time as now, chosen by how close the camera is to the site and not by a
zoom number. A patch is requested only where the place's own square came from
a source that is finer than the square's cells (the NOAA coastal DEM,
swissBATHY3D), since no other source gains from one. It uses the same
`getGridForSpan` call and cache row as today. The finest zoom of a sea
terrain is set so the 1 km patch's cells survive (zoom 16). This lands before
sea sites switch over.

## Decisions

| Question | Chosen | Rejected | Why |
| --- | --- | --- | --- |
| Which view becomes the one | The lake renderer | The seascape; two engines with a matched look | Maintainer's choice. |
| How sea data reaches it | Streamed lattice squares | A box around the site; public terrain tiles | Maintainer's choice; see Approaches. |
| Vertical scale at sea | True to scale, slider to raise | Keep the automatic stretch at sea; stretch lakes too | Maintainer's choice: one rule. |
| What a view opens on | The place's own square | The nearest 16 lattice squares | The site card mounts the pane on every site page, so 16 squares an open would multiply default traffic to the free services. The own square is cached, works offline, and is the grid every existing gate already tests. |
| When more terrain loads | After the camera moves and rests | On open; continuously while flying | Same reason, and the 2D layer's settle rule. |
| Where squares are fetched from | `BathymetryRepository` and its cache | A tile cache of its own | No second cache, offline regions work at once, and the services see nothing new. |
| Request limit | The view's own count, with the 2D layer's numbers | One limiter shared with the 2D map, region downloads and the seascape | None exists today, the 2D map does not load while a 3D view is in front of it, and a shared limiter would change code this design does not otherwise touch. |
| Reacting to HTTP 429 | A per-square back-off on any indefinite answer | Detecting 429 in the sources | No caller can see a status today; see Non-goals. |
| Seams between sources | Blend across the overlap; accept a step where there is none | One source for the whole view; altering cells; changing the lattice | One source would end terrain at coverage edges. The others touch measured data or shared code. |
| Seascape axes | Dropped | Ported | A perspective flight has no single scale; the chart view has a scale bar. |
| Automatic stretch in the fallback seascape | Kept | True to scale there too | Its orbit camera cannot fly close, where true scale reads well. |
| Slice order | Read-out, compass and patches before the switch | The switch first | The anti-goal on losing a tool or detail in a release. |
| Rollout of the switch | A build flag, off by default, turned on by a later pull request | On for everyone at once; an opt-in setting | Maintainer's choice. Flutter GPU becomes the main path, and it was measured on few devices. |

## Delivery

Each slice is its own pull request, in this order. Slices 2, 3 and 4 do not
depend on each other.

1. The renderer reads a terrain description (refactor, nothing visible).
2. The sea terrain: tiles from grids, changing roots, rebuilt tiles,
   blending, per-square loading (pure Dart plus the selector and streamer
   changes, nothing visible).
3. Depth read-out and compass, visible on pack lakes.
4. Sharper patches in the sea terrain (nothing visible yet).
5. Sites at sea open in the lake renderer, behind the build flag: the
   choice in all four places, the overlay, credits, legend, true scale,
   fallback.
6. The flag's default turns on, after device tests. User documentation
   lands here, since it describes what a released build shows.

The work starts from the tip of #6217, or from `main` once that chain has
merged.

## Left to the builder

- The names and homes of the new types, and whether sea code sits under
  `lake_map` or `bathymetry`. The `lake_map` folder is not renamed.
- The tile pixel size at sea and the resampling filter, as long as a tile is
  not coarser than the grids it is cut from.
- The blend curve, and the overlap below which no blend is attempted.
- How the selector takes changing roots, and how the streamer rebuilds a
  tile whose data changed.
- How far the camera may travel from where it started at sea, as long as it
  cannot leave all loaded terrain behind with no way back (the home action
  already returns it).
- How close to the site each patch stage is requested.
- Where the compass and the read-out sit, within the conventions in
  `docs/developer/ui-conventions.md`.
- Test doubles: the existing pattern of replacing
  `LakeTerrainView.initializeRenderer`.

## Risks

- **Flutter GPU becomes the main path.** Until now only sites in pack lakes
  used the lake renderer. Once the flag's default turns on, most sites on
  native builds do. The renderer was measured on few devices, Flutter GPU is
  experimental, and `unsupported` covers a device that cannot start it, not
  one that starts it and performs badly. The flag exists so that this is
  tried on more devices before it is the default. What counts as enough
  device testing is the maintainer's to say when slice 6 is proposed.
- **Free services.** Opening costs nothing new, but a diver flying a coast
  touches more squares in a session than one looking at a site.
- **Flat first impressions.** At true scale a wide shallow site looks nearly
  flat from the start pose.
- **Seams.** A step between sources remains where squares barely overlap.
- **Screenshots.** The lake renderer cannot be drawn in a widget test, so
  the pull requests for slices 3 and 5 need shots from a real build.
