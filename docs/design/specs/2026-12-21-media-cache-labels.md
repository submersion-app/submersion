# Media cache settings: what each cache covers, and how full it is

Issue #6008.

## Problem

Photos & videos > Advanced > Cache has two sliders, the in-memory image cache
and the thumbnail disk cache with its Empty cache button. A diver cannot tell
from them:

- that the in-memory cache is gone when the app closes;
- how much either cache holds now, only the size it may grow to;
- that images from network sources (URLs, manifest feeds, Synology shares)
  are in neither: they sit in the `cached_network_image` cache, emptied under
  Network sources;
- where the other pools (originals, compressed copies, network images) are
  shown: on Storage usage, which nothing on the card leads to.

## Scope

Wording and small additions to the existing widgets. No restructuring: the
cache controls stay where they are, and the network image cache keeps having
no byte cap (decided in #1375: `flutter_cache_manager` has no byte budget, and
a custom cache manager would orphan the existing cache directory).

## Changes

1. In-memory slider subtitle: adds that the cache is emptied when the app
   closes.
2. Thumbnail slider subtitle: adds that images from network sources are not
   counted and have their own cache under Network sources.
3. Network sources cache card: one sentence on what it holds and why it has no
   size to set.
4. Thumbnail slider: an "In use" line with the pool's current size.
5. In-memory slider: an "In use" line with a snapshot of the decoded image
   bytes (`imageCache.currentSizeBytes`).
6. The message after Empty cache names the space freed.
7. A "Show full storage usage" row under the card opens Storage usage.

## Decisions

- **Where the thumbnail figure comes from.** The Storage usage page's own
  Thumbnails category (`storageCategoriesProvider`), so the two pages cannot
  disagree. Not through `storageCategorySizeProvider`, which keeps its figure
  for the session and would show a size from before an empty or a trim; the
  card measures afresh per visit (auto-dispose) and invalidates both after it
  changes the pool. Rejected: a second measurement path on `MediaCacheStore`,
  which would duplicate the inventory's wiring.
- **Memory figure is a snapshot, not live.** It changes with every scroll
  through a gallery; a live readout would flicker without telling the diver
  more. Read when the card is built, again after Empty cache (which clears
  the image cache too) and on the next visit.
- **Usage beside the subtitle, not in place of the size.** The trailing figure
  is the slider's value and changes while dragging; replacing it with
  "180 MB of 512 MB" would make the drag readout harder to follow. The usage
  sits as its own line under the subtitle.
- **Unmeasurable pool.** Where the thumbnail pool cannot be measured (no cache
  database, a browser without a cache directory) the line is left out rather
  than showing "0 B", which would claim an empty pool.
- **Freed size.** The figure measured before emptying, shown only when it is
  known and above zero; otherwise the existing "Thumbnail cache emptied".
  Decoded images in memory are not added: they are rebuilt from disk or the
  source, and the slider beside the button is the disk pool's.
- **A new disk size measures again.** Lowering the size trims the pool at
  once, so the "In use" line is refreshed after the change is stored.
- **Link target.** The existing Storage usage page, opened with
  `pushSettingsPage` so it stays in the desktop settings pane. No new page,
  no duplicated rows.

## Out of scope

- A byte cap for the network image cache (#1375).
- Sliders for the originals (2 GB) and compressed copies (1 GB) pools.
- Merging the cache controls into one page.
