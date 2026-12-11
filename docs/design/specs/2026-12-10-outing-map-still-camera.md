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
built, from the size a `LayoutBuilder` gives: the sites' bounds framed with
the same padding and zoom cap as before, for a camera of that size. The map
starts on it through `initialCenter`/`initialZoom` and has no
`initialCameraFit`, so its camera really never moves and instantaneous
display stays safe. The keyboard is switched off too: flutter_map's default
`KeyboardOptions` focus the map and pan it with the arrow keys whatever the
interaction flags say.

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
- **A size change keeps the map while it still frames the sites.** On
  desktop the cards of the row follow the window width, and a phone can
  rotate. The map in place stays while every pin is at least half the
  padding inside the edges and the framing for the new size is within a
  quarter of a zoom level; otherwise a new map, under a new key, starts on
  the new framing. A narrowed window therefore refits in a few steps, not
  on every frame. Two other ways were rejected:
  - Moving the camera through a `MapController` on a size change brings
    the race back: the tiles of the new view may come straight from the
    image cache and be pruned against the old camera.
  - Remounting the map on every size change (a key with the size) would
    rebuild every postcard map and request tiles on every frame of a
    window resize.
- **Framed across the 180th meridian when that is closer.** Sites either
  side of it (Taveuni in Fiji) would otherwise get bounds from -180 to 180
  and a map of the world. The framing is worked out in projected pixels,
  with the sites west of the widest gap moved a world east, because a
  `LatLng` cannot hold a longitude past 180.
- **The padding shrinks on a small map.** It takes at most half of each
  axis, so a cover smaller than the padding still frames its sites rather
  than the world.
- **The map takes taps.** The card used to wrap its whole cover in an
  `IgnorePointer`, which left the map's folded tile credits unopenable.
  The map now passes its taps on to the card through `MapOptions.onTap`,
  and a trackpad scroll over it reaches the page through
  `LockedMapScrollPassthrough`, as on the Recent sites panel.
- **Other maps unchanged.** Every other map with `initialCameraFit` fades
  its tiles in (the `SubmersionMapLayers` default), and the dive details
  header picks instantaneous display only when its camera never moves.
