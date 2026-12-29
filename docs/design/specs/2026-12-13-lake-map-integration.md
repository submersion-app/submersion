# Lake map: integration plan

Issues: #1511 (lake pack data), #5327 (freely navigable 3D lake view).

## Goal

Wherever the app shows map or terrain material, it uses the lake pack's data
for the place when the pack covers it, with all the auxiliary data the place
has today. Outside the pack's lakes everything stays as it is.

The data comes from the lake pack (`submersion-app/submersion-bathymetry-pack`,
release `v0`): one PMTiles archive per water body with Terrarium-encoded
elevation tiles (lake bed at native resolution, a shore ring of swissALTI3D),
a `manifest.json`, and `outlines-r1.geojson` with the outline of every water
body. 23 waters (22 Swiss lakes, Wörthersee), 1.95 GB in total, read tile by
tile over HTTP range requests, never bundled.

A spike (branch `github-issue-5327-lake-fly-through`, not merged) proved the
renderer on a phone: median 97 fps at 120 Hz, under 0.05 % of frames over
33 ms, up to 16 million triangles, memory bounded by a per-device tile
budget. Its findings decide the controls, the level of detail and the look
described below.

## Where it shows

1. **Dive sites map** (map icon in the dive site list, `SiteMapPage`): from a
   zoom level where a lake is well visible, its surface is marked as a thin
   overlay (outline with a light fill). Tapping it opens the 3D lake map of
   that lake.
2. **3D lake map** (full screen): free flight, the user's dive sites in the
   lake, and the same auxiliary data as the site's seascape (table below).
3. **Dive site > "Standort-Seelandschaft"** (`SiteSeascapeSection`,
   `SiteTerrainPane`, 3D mode): for a site in a pack lake, the 3D view shows
   the pack data in the new renderer, with the auxiliary data, and expands to
   the full-screen lake map.
4. **Dive > "3D-Unterwasserwelt"** (`SpatialSitePage`): for a dive at a site
   in a pack lake, the same, plus the dive path and the measured route.

The web build keeps the lake map unavailable (release assets send no CORS
headers; Flutter GPU on the web is untested).

### Auxiliary data in the new renderer

| Today in `SiteTerrainPane` | In the new renderer |
|---|---|
| Overlay paths (`SceneOverlay.paths`), measured route | lines in the scene, from the same providers |
| Overlay markers | markers in the scene; the lake map also shows every own dive site |
| Overlay contours | shader contour lines; spacing from `SeascapeAppearance.contourMode` |
| Overlay steep walls | shader highlight from `wallAngleDeg` |
| Overlay features | feature markers from the same providers |
| Overlay water surface | water surface (in the spike) |
| Surface depth colours / map imagery / blend | depth colours in the shader; imagery as a second texture (last PR) |
| Ramp range, banded ramp | shader parameters |
| Vertical exaggeration (per-site override) | `exaggeration` parameter (in the spike) |

The appearance settings stay where they are (`SeascapeAppearance`, per
diver); the renderer reads them.

## Decided in the spike

- **Controls:** one finger or the left mouse button looks around; a pinch or
  the wheel zooms towards the point between the fingers or under the
  pointer; two fingers moved together or the middle mouse button grab the
  map (the ground spot under the fingers stays under them, bounded between a
  clearance-based step and eight times it); turning two fingers turns the map
  around the spot between them, once they turned past 15 degrees, and zoom
  and grab pause for that gesture. Defaults: left/right and up/down
  reversed, map grab not reversed; stored per device.
- **Level of detail:** fully automatic. Target screen-space error 1 px with
  two virtual levels below the pack's finest zoom (cut from its tiles, mesh
  0.8 m). A per-device tile budget grows by a tenth a second while frames
  stay within 1.15 refresh periods and the budget is limiting, and shrinks
  under 50 fps or above a quarter of the device memory; the error adapts to
  80 % of the budget.
- **Look:** a terrain material (`.fmat`, built by flutter_scene's material
  hook) keeps a baked texture (depth colours, hillshade) on gentle ground,
  colours steep faces per pixel (the top-down texture streaks there), and
  draws contour lines from the pixel's depth at every level of detail, faded
  where they crowd and on flat ground. No fog.

## Pull requests

0. **Pack: lake outlines** (pack repository, done): `outlines-r1.geojson`,
   linked from the manifest.
1. **Manifest, outlines, lake at a point** (#1511, no UI): manifest model and
   validation, client with typed failures, outline parsing, `LakeLocator`
   (point in outline, or within 150 m of the shore for sites logged at the
   entry point), providers.
2. **Tile access** (#1511): PMTiles reader over range requests, disk cache
   with a size budget, offline download of a whole lake. Cache the redirect
   target of GitHub release assets, up to six requests in parallel, timeout
   and retry, a clear message offline; measure on a phone over mobile data.
3. **Pack as a bathymetry source** (#1511): `LakePackSource` in the resolver
   ahead of the direct swissBATHY3D access, so the 2D depth squares, map
   contours and today's 3D view use the pack data in its lakes.
   The pack's coverage (manifest and outlines) is kept on the device and
   refreshed in the background, so no request waits on the pack host and
   the source declines without it. A point in a pack lake keys its cached
   grids by its own coordinate, its water and the revision (archive and
   reference level), so a shore site never shares a 0.02 degree cell with
   inland sites and a corrected release is read again.
4. **Terrain core** (#5327, pure Dart): decoder, mesh with skirts, cut-outs
   for the fine levels, baked texture, level-of-detail selection with budget
   control, tile budget, worker pool; the spike's tests as a start.
5. **Renderer and 3D lake map** (#5327, behind a feature flag; on by default in native builds since #6183): flutter_scene
   with its material hook, Flutter GPU, the gestures, the full-screen page,
   auxiliary data, own dive sites, legend, attribution, web lock.
6. **Entry points** (#5327): lake overlay on the dive sites map; the seascape
   and the 3D underwater world use the new renderer in pack lakes; settings
   for offline lakes and the cache. Decided while building it:
   - The overlay draws from zoom 10 in fixed map colours (a dark water blue
     with a light halo, as map tracks have), since the tiles do not follow
     the theme; a site marker in a lake keeps the tap.
   - The pack's manifest and outlines are kept on disk after each fetch and
     read from there when the network fails, so offline lakes open without a
     connection.
   - Automatic contours keep the lake map's spacing (25 m and 5 m, 100 ft and
     20 ft); custom levels (at most eight) replace them. A custom ramp range
     or bands colour every pixel by depth, since the baked texture holds the
     stock ramp. Walls are tinted from their true slope, the exaggeration
     taken out.
   - The lake renderer draws true to scale unless the site has an
     exaggeration override; a change rebuilds the terrain once the slider
     rests.
   - Chart mode, the hover depth read-out and the axes stay in the seascape;
     so does a device that cannot draw the lake, which falls back for good.
   - The full-screen lake map opened from a site starts at it and shows its
     dive paths.
7. **Polish** (#5327): imagery as a surface mode, jump to a dive site,
   screenshots.

## Risks

- Flutter GPU is experimental and app-wide; PR 5 checks that no other
  screen changes and gates the lake map on a capability check.
- flutter_scene 0.24 is young; the version is pinned.
- The material hook compiles shaders during the build; CI must build with it.
- Measured on one phone (120 Hz, much memory); an older or low-memory phone
  and a 60 Hz display are still to be measured.
- GitHub release assets suit single users; many users or the web need a CDN
  or a host with CORS.
- Privacy: tiles are requested by tile id, which tells the host roughly which
  area is viewed, like any map tile; no dive site coordinates are sent.
