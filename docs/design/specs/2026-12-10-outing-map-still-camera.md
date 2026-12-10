# Outing postcard map: a camera that never moves

Issue: #5442 (follow-up to #5451, see `2026-12-06-map-tile-retry.md`)

## Problem

After #5451, the map cover of a "Recent outings" postcard on Home still lost
whole tiles on Android, and the holes stayed blue for good. Only postcards
with several sites were affected, and only after the postcard was swiped
away and back; the first view was complete. The Debug Log held no tile entry
at all: no failure, no timeout. So no tile failed, and the retries of
`TileLoadRetrier` never fired.

## Cause

`OutingSitesMap` showed its tiles with `TileDisplay.instantaneous()` and,
for several sites, framed them with `MapOptions.initialCameraFit`. That fit
is applied in a post-frame callback: the first frame builds the map at the
first site and zoom 12, the next one at the framed camera.

When a postcard is swiped back, its tiles are still in the image cache and
complete synchronously. With instantaneous display, flutter_map's
`TileLayer` then prunes at once (`_pruneIfAllTilesLoaded` calls
`_pruneWithCurrentCamera`), reading the camera from the layer's last build,
which is still the zoom-12 one. The tiles of the framed view it has just
loaded lie outside that range and are discarded. The map never moves, so
they are never requested again: no error, no log, a blue hole.

This is the race described for the dive details header's map in #3285,
whose rule is: only a map whose camera never moves may skip the fade.
`OutingSitesMap` claimed its camera never moved, but the fit moved it.

## Fix

`OutingSitesMap.cameraFor` works out the framed camera before the map is
built, from the size a `LayoutBuilder` gives: `CameraFit.bounds` with the
same padding and zoom cap, applied to a camera of that size. The map starts
on it through `initialCenter`/`initialZoom` and has no `initialCameraFit`,
so its camera really never moves and instantaneous display stays safe.

## Decisions

- **Frame up front rather than fade in.** `TileDisplay.fadeIn()` would also
  defer the prune past the camera change (the #3285 fix). Rejected: a
  postcard swiped back would fade its map in from transparent every time,
  the blink the instantaneous display was chosen to avoid. Framing up front
  keeps the look and also stops the zoom-12 tiles at the first site from
  being requested at all.
- **No map until there is a size.** With an empty or unbounded size there is
  nothing to frame; the cover shows nothing until the layout gives it a
  size, which happens in the same frame for a card.
- **A later size change keeps the camera.** flutter_map keeps the camera
  when options change, as it did with the one-time `initialCameraFit`, so
  this is unchanged behaviour. On a phone the carousel fixes a postcard's
  size; on desktop the cards of the row follow the window width, and a
  narrowed window keeps the framing of the first layout. Two ways to
  refit were rejected:
  - Moving the camera through a `MapController` on a size change brings
    the race back: the tiles of the new view may come straight from the
    image cache and be pruned against the old camera.
  - Remounting the map on every size change (a key with the size) would
    rebuild every postcard map and request tiles on every frame of a
    window resize.
- **Same fit as before.** `CameraFit.bounds` with the existing padding and
  `maxZoom`, not `WorldCameraFit`: this change fixes the tiles and leaves
  the framing as it was.
- **Other maps unchanged.** Every other map with `initialCameraFit` fades
  its tiles in (the `SubmersionMapLayers` default), and the dive details
  header picks instantaneous display only when its camera never moves.
