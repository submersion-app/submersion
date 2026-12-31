# Map tiles that fail are loaded again

Issue #5442.

## Problem

On Home, the map cover of a "Recent outings" postcard often showed only part
of its tiles; the rest stayed the map's background colour for good. The
postcard map never moves (`InteractiveFlag.none`, camera placed once), and
two things together left a hole there permanently:

1. **No deadline on tile requests.** `TileCacheService._httpClientFor` built
   its client with `connectionTimeout: null` and no response or idle
   deadline. A request on a socket that went quiet (a phone moving between
   LTE and Wi-Fi, a stalled TLS handshake) never completed, so its tile
   never even reached the error path.
2. **No retry for a failed tile.** `TileCacheService.handleTileError`
   returns `null`, so a failed tile is drawn blank. `TileLayer` defaults to
   `EvictErrorTileStrategy.none`, and even an evicting strategy only drops an
   error tile once it leaves the view. A still map never asks for it again.

3. **Aborted shared loads turn into transparent tiles** (found while
   testing on the web, with the demo logbook). Without the tile cache (the
   web, or a cache that failed to start) maps used flutter_map's default
   `NetworkTileProvider`, which aborts a tile's request once the layer drops
   the tile. Two postcards whose first site is the same request the same
   tiles for their initial camera and share each load through the
   ImageCache (the image providers compare equal by URL). When one map's
   camera fit drops a tile, the abort ends the shared load, and flutter_map
   hands every listener a transparent tile as a success: the other map
   draws nothing there, logs no error and never retries. Two of the five
   demo postcards stayed entirely blue this way.

## Change

- **Deadlines** (`tile_cache_service.dart`): each per-template client is a
  `TileDeadlineClient` over a platform client with a bounded connect. Connect
  15 s, response headers 20 s, body idle gap 15 s. A tile is tens of
  kilobytes, so these are generous for a slow link and still end a wedged
  one. The client stays one per template, so provider equality (and with it
  the ImageCache hits for remounted maps) is unchanged.
- **Retry** (`tile_load_retrier.dart`, used by `SubmersionMapLayers`): the
  basemap and labels layers pass `TileLoadRetrier.onTileError` as
  `errorTileCallback`. A failed tile is evicted from the ImageCache and
  loaded again in place after 2 s, 6 s and 15 s, then given up on.
- **No aborts** (`TileCacheService.tileProviderFor`): without the cache it
  now returns a `NetworkTileProvider` with `abortObsoleteRequests: false`
  over the same client with deadlines, instead of null (flutter_map's
  aborting default). This also covers the chart overlays and the geofence
  map, which use the same method.
- **Moving maps** also get `EvictErrorTileStrategy.notVisibleRespectMargin`,
  so a tile still failed after the retries is asked for afresh when the user
  pans it out of view and back.

## Decisions

| Question | Chosen | Rejected | Why |
| --- | --- | --- | --- |
| Where to retry | Shared `SubmersionMapLayers` | Only `OutingSitesMap` | The dive details header map is just as still and has the same hole; every map benefits, and the layer is already the one place for tile policy. |
| How to retry | Reload the failed `TileImage` in place (`evict` then `load`) | `TileLayer.reset` stream | A reset drops and recreates every tile, so on fade-in maps all loaded tiles would fade again; reloading only the failed one leaves the rest untouched. |
| Evict before reload | Yes | Plain `load()` | The ImageCache keeps the failed completer under the tile's key and would replay the error to the new listener. |
| Retry cap | 3 tries, 2/6/15 s | Unbounded with backoff | Offline, or a tile the server lacks, would otherwise poll forever; a later pan still retries on moving maps. |
| Attempt bookkeeping | `Expando` keyed by `TileImage` | Map keyed by coordinates | Goes with the tile when the layer drops it, no cleanup or leak; a tile recreated later starts fresh, which is right. |
| Tile deadlines | Dedicated 15/20/15 s constants | The cloud client's `TimeoutHttpClient` defaults (30 s) | Tiles are small and a user is looking at the hole; a shorter deadline gets the retry going sooner. |
| Background colour of the postcard map | Unchanged | Neutral colour, skyline fallback | With the cause fixed the hole should not persist; changing the look is a separate design question. |
| Which errors to retry | All but a 4xx refusal (408 excepted) | Every error alike | A 404/403 answers the same again, and a 429 means the server limits the client: three more requests per tile would press it harder. |
| A map style switch | The attempt count belongs to the tile's image provider; a pending retry for the old provider is dropped | Count per tile only | flutter_map reloads the same `TileImage` through a new provider; a tile that used its retries offline would otherwise get none under the new style, and an old timer would reload a tile that already loaded. |
| Abort a timed-out request | Yes: `TileDeadlineClient` sends each request as an `AbortableRequest` and fires its trigger when a deadline passes | Abandon it, as `TimeoutHttpClient` does | Only stopping the wait leaves the socket open while the retrier starts another request, so a stalled connection would pile up requests. The tile client is its own class because `TimeoutHttpClient` also carries streamed cloud uploads. A deadline is reported as a `TimeoutException`, so `RetryClient` still retries it; a caller's own abort stays a `RequestAbortedException`. |
| Aborted shared loads | Never abort (`abortObsoleteRequests: false`) | Give each map its own provider key; patch flutter_map | The abort is what poisons a shared load. A request for a tile already off screen finishes and fills the cache, which the FMTC provider on native platforms has always done anyway (it does not support cancelling). |
| Chart overlays (NOAA, seamarks) | Same retrier and evicting strategy | Basemap only | The tile deadline now applies to them too, and a slow NOAA export that misses it would otherwise stay missing on a still map. |
| 5xx without the cache | `RetryClient` over the deadline client | Bare deadline client | flutter_map's default provider retried transient 5xx through `RetryClient`; layers without the retrier (the geofence map) keep that. |
| Timeouts in the debug log | Info level, like an offline miss | Warning | A weak network would otherwise fill the log with a warning per tile and retry. |
| Browser connection queue without aborts | Accepted | Abort only on the web | The tile servers speak HTTP/2, which multiplexes requests over one connection; there is no six-per-host queue for obsolete requests to clog. |
| Two maps retrying one shared failed tile | Accepted: the tile may be requested twice in a round | Track in-flight keys | Rare (both maps must fail the same tile) and bounded by the retry cap. |
| A retry whose `evict` fails | Accepted: that tile gets no further retries | Schedule the next attempt without the error callback | Evicting from the ImageCache does not fail in practice; the moving-map eviction still covers it. |

## Stress test

- *A tile is dropped while its retry waits* (pan away, map closed): the
  layer completes the tile's `cancelLoading`; the retrier checks it before
  and after the evict and does nothing. `dispose` cancels pending timers.
- *Error storm offline*: at most three extra requests per visible tile, then
  silence. FMTC's offline misses are logged at info level, so the log stays
  calm.
- *Retry succeeds on a fade-in map*: `TileImage` fades the tile in with
  `reloadStartOpacity`, like any reload; other tiles are not touched.
- *Web*: `TileDeadlineClient` wraps the browser client too, which honours
  the abort trigger; the connect timeout is ignored there, the response and
  idle deadlines still apply.
- *Root cause not proven from the field*: the screenshots do not say which
  error the tiles hit. Both fixes are needed whichever it was: a hang needs
  the deadline to become an error, and an error needs the retry.

## Tests

- `tile_load_retrier_test.dart`: a tile failing once is reloaded and drawn,
  with no further round; a tile always failing stops after the cap; a
  disposed retrier and a dropped layer ask for nothing more.
- `submersion_map_layers_test.dart`: basemap layers carry the error callback
  and the evicting strategy.
- `tile_cache_service_test.dart`: the browse provider's client has the tile
  deadlines; without the cache the network provider does not abort; a
  timed-out tile is logged at info.
- `tile_load_retrier_test.dart` also covers 4xx refusals from flutter_map's
  network provider (the web), and `submersion_map_layers_test.dart` the
  chart overlays.
