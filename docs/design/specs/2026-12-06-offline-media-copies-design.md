# Offline copies of photos and videos

Date: 2026-12-06. Release: v1.8.8.

## Intent

A diver moved 657 dives from Divemate, attached 1,137 videos on a PC, and the
Photos and videos copies went to Google Drive (the media store). On their
phone the videos play only with a connection, and even on Wi-Fi some show no
data. They asked for a switch that keeps the videos on the phone, and for new
videos arriving by sync to download on their own, on Wi-Fi.

Why it fails today: on a phone a store-backed video plays only after the whole
file has been downloaded into the originals cache
(`MediaCacheStore.originalsCapBytes`, a fixed 2 GB, least recently used first,
in the OS cache directory that iOS and Android may empty at any time, issue
#3341). A library of 1,137 videos cannot live there, and a large video that
takes longer than the 30 s fetch budget reads as `stillFetching`, which is the
"no data" the diver sees.

## Goals

- Two device-local switches, **Keep videos on this device** and **Keep photos
  on this device**. Each keeps a copy of every item of that type in the
  library that has a store copy, so it plays or opens with no connection.
- Items that arrive later (sync from another device, a new upload from this
  one) are kept automatically while the switch is on.
- Downloads use Wi-Fi only unless the diver turns on **Use mobile data**.
- The diver can see progress, size, what could not be downloaded and why, and
  can retry those and remove every copy.
- Works the same for a new diver with 5 videos and one with 15,000 media
  items and 300 GB.

## Non-goals

- Per-dive or per-trip choices ("keep this trip"). Decided: whole library.
- Documents (PDFs) and signatures.
- The web app. It has no durable file storage worth the name; the page and
  the keeper do not exist there.
- Changing what the store holds, upload quality, or the upload queue.
- Media with no store copy (a gallery photo linked on another phone and
  never uploaded). Nothing exists to download.

## Anti-goals (a failure even if it works)

- Deleting or touching any original, on any device (product invariant,
  issue #1472). The keeper deletes only its own copies.
- Filling the device: a 300 GB library on a 128 GB phone must stop with
  room to spare, not fail writes elsewhere in the app or the OS.
- Kept copies going into iCloud or Android device backups.
- Slowing uploads or the app: one background download at a time, never on
  the UI isolate's critical path, and no per-tile work in galleries.
- Mobile data spent without the diver's say.
- Downloading a video twice that is already on this device (the PC or phone
  that linked it).

## Constraints

- **Links-only rule, settled exception.** Dive media are links; the app does
  not own originals (2026-09-02). On 2026-12-06 Eric ruled that offline
  copies live in a kept pool in app storage: they are copies of the store's
  objects, derived and removable, and the store stays the source of truth.
  Not a user-chosen folder, not the OS cache directory.
- One version per item exists in the store: the original
  (`remoteUploadedAt`) or a compressed rendition
  (`remoteCompressedUploadedAt`), set by the library's upload quality. The
  keeper keeps whichever exists, preferring the original if both do.
- Originals are verified against `contentHash` (sha256) like
  `DiskMediaStoreFetches.original`. Renditions are not hash-checked; their
  freshness is the row's `remoteCompressedUploadedAt` stamp, as for the
  rendition pool (`sourceVersion`).
- A media fetch path needs a time budget (memory: media fetch budgets). The
  keeper's downloads are background work and need none per item, but the
  playback lookup of a kept copy must be one index read and one stat, never
  a network call.
- The store runtime (`mediaStoreRuntimeProvider`) may be absent: no store
  attached on this device, credentials locked, provider unavailable. The
  keeper waits and says why; it never clears kept copies for that reason.

## Approaches considered

1. **A `keep` direction on the existing transfer queue.** One queue row per
   item, drained by `MediaStoreWorker`. Gains the existing retry, backoff,
   network gate, wakeups, stale-transfer recovery and progress rows. Costs:
   downloads share one drain with uploads, so a 2 GB video would hold up a
   new photo upload unless priorities are reworked; the Uploads page would
   fill with download rows; every sync must enqueue and cancel rows; and the
   upload path, where one wedged entry freezes the whole queue, gets heavier.
2. **A separate keeper that reconciles against the library.** Chosen. The
   wanted set is computed from the library (every eligible item, minus what
   is kept, minus what is local), and a keeper downloads the difference one
   item at a time, re-reconciling whenever the inputs change. Only failures
   are stored. Isolated from uploads; new and deleted media need no enqueue
   or cancel logic; switching off is emptying a pool. Costs: its own small
   retry/backoff and gating, and its own download resume.
3. **A size slider for the originals cache.** Rejected: the OS can still
   empty it, so it is not an offline mode.

Storage options considered (Eric's call): kept pool in app storage (chosen),
a diver-chosen folder (rejected: fiddly on iOS, duplicates the store), a
bigger cache only (rejected, as 3).

## Decisions

### Settings (device-local)

Stored in SharedPreferences, like `MediaStorePolicies`, because they describe
what this device spends, and must not reach another device by sync or ride a
database restore.

- `media_keep_videos` (bool, default false)
- `media_keep_photos` (bool, default false)
- `media_keep_on_cellular` (bool, default false). Separate from the upload
  cellular switches: spending download data is a different choice.
- `media_keep_limit_bytes` (int, absent for no limit, the default). See
  Storage limit.

### Where copies live

- A **kept pool**: new `MediaCacheKind.kept` and `MediaCacheKind.keptThumb`
  rows in the existing `media_cache_entries` index (local cache DB), whose
  files live under a separate root, `<application support>/Submersion/media_kept/`,
  never under `CacheLocation`'s OS cache directory.
- No cap and no eviction: `evictIfNeeded` skips both kinds; `clear` and the
  keeper's own removals are the only deletes.
- The root is excluded from device backups from the first file: the iOS and
  macOS `NSURLIsExcludedFromBackupKey` on the directory, and an `<exclude
  domain="file" path=...>` in Android's `data_extraction_rules.xml` and
  `backup_rules.xml`. The species pack already does both
  (`VisionEngine.excludeFromBackup`, `species_id/pack/`); move that native
  call to a general core service both use, rather than calling the vision
  engine from media code.
- File names follow the content-addressed layout of the other pools, with
  the extension the cached-original path already computes
  (`_cacheExtensionFor`), since AVFoundation needs it to play a video.
- `keptThumb` holds the store thumb of each kept item, so a dive's media grid
  shows posters offline. Video tiles never degrade to the full file
  (`tryResolveRemote` returns null for a video thumbnail), so without it an
  offline grid would be all placeholders. Thumbs are small (about 50 KB), so
  15,000 cost under 1 GB, counted in the page's size.

### What is kept (the wanted set)

An item is wanted when all hold:

- its type's switch is on (video or photo; documents never);
- it is not deleted and has a `contentHash`;
- the store this device reads from has a copy: `remoteUploadedAt` or
  `remoteCompressedUploadedAt` is set, and `remoteStoreId` is null or equals
  the attached store's id (the rule `media_backup_status.dart` and
  `media_repository.dart` already use for stamps);
- it is not local to this device (below).

**Local to this device** (builder's call, made in the design): the row's
`originDeviceId` equals this device's id, its source is `localFile` or
`platformGallery`, and it is not `isOrphaned`. So:

- An orphaned row on its own origin device (the diver deleted the uploaded
  video from the phone to free space) is kept, because it no longer plays
  any other way.
- A row with a null `originDeviceId` (linked before the column existed) is
  treated as not local and kept. The cost is one duplicate download on the
  device that linked a pre-origin row; the alternative strands legacy rows
  on every other device.
- A gallery photo linked on another device is kept even when this device's
  iCloud Photos library holds the same picture. iCloud Photos with
  "Optimize Storage" is itself not offline, so this is not a wasted copy.

Rows sharing a `contentHash` are one copy. The wanted set is computed by a
query, not by walking rows in Dart, so a 15,000-item library costs one
statement.

**No store, no reconcile.** While this device has no usable store (not
attached, account missing, credentials locked), the keeper computes no
wanted set and removes nothing: it says why it is waiting, and every copy
stays and plays.

### The keeper

A long-lived service in `lib/features/media_store/data/` with providers in
`presentation/providers/`. It is started at app start-up, not with the media
store runtime: that runtime is lazy (built by the first media view or the
settings page) and absent with no store attached, so a keeper tied to it
would not keep newly synced items until a media screen opened, and could
not report "store not connected". While a switch is on, the keeper holds the
runtime alive and rebuilds its view when the runtime changes.

- **Triggers**, coalesced into one single-flight reconcile: start-up; either
  switch or the mobile-data switch changing; the eligible set changing (a
  debounced Drift watch of a cheap signature, such as count and latest
  stamp of eligible rows, not of every row); connectivity changing; the app
  returning to the foreground; the store runtime becoming available; a
  retry tap.
- **Order:** newest first by the item's taken time (falling back to
  created time), so the latest trip is usable soonest.
- **Each item:** gates, then download, then file into the pool.
  1. Gates, re-checked per item: switch still on; store runtime present;
     network Wi-Fi or Ethernet, or mobile with `media_keep_on_cellular` on
     (reuse `NetworkStatusService`); free space after this item at least the
     floor (below). A failing gate stops the pass and records why, for the
     page's status line.
  2. Promote before downloading: if the originals or renditions cache
     already holds the same version, move it into the kept pool (rename on
     the same volume, copy across volumes).
  3. Download with progress into a partial file under the kept root
     (`media_kept/.partial/<hash>`), verify the original's hash, move into
     the pool, and index it with `sourceVersion` for a rendition. Then fetch
     the thumb into `keptThumb` (best-effort; a missing thumb never fails
     the item).
- **One item at a time.** The diver's bandwidth is shared with uploads and
  playback.
- **Only while the app runs** (Eric, 2026-12-06). The keeper works while the
  app's process is running and asks the OS for no background time: no
  background `URLSession`, WorkManager job or foreground service, and no
  `beginBackgroundTask` grace (the app has no such hook today). When the OS
  suspends the app mid-item, the partial file stays, and the next pass after
  the app returns resumes it. The Offline page says so while a large backlog
  remains ("Downloads run while Submersion is open. For a large first
  download, keep it open on Wi-Fi."). Downloading with the app closed was
  considered and declined: it needs OS-level transfers on iOS and Android and
  a headless isolate with database access (issue #1168 shows the cost), for
  a backfill the foreground keeper finishes anyway, a session at a time.
- **Resume and cancel.** A partial file survives a dropped connection and a
  restart, and the next attempt continues from its length. Nothing to build
  on exists: every adapter's `getFile` opens its destination with
  `FileMode.write` (truncating it) and takes no offset or cancel signal.
  S3, Dropbox and Google Drive already download in ranged chunks
  internally, and WebDAV has `RangeReadStore.readRange`, so a resumable,
  cancellable download is added for those four. iCloud, which the OS
  manages, starts over. A partial whose item is no longer wanted is deleted
  at the end of the pass.
- **Failures** are recorded in a new local-cache table (one row per content
  hash: media id, attempts, last error kind and message, next attempt time),
  local cache DB schema v28. Transient errors (network, timeout, 5xx) back
  off 1 min, 5 min, 30 min, 2 h, then 6 h. Permanent ones (object not found,
  hash mismatch) wait for a retry tap, or for the row's store stamps to
  change. A failure row is removed when the item is kept or no longer
  wanted.
- **Removal.** At the end of each pass, kept entries whose hash no longer
  belongs to any wanted item are removed (the item was deleted, unlinked,
  became local, or its switch went off). A rendition whose stamp is newer
  than the kept `sourceVersion` is replaced. Removing is only ever of the
  keeper's own files.

### Free-space floor

Downloads continue only while the volume holding the kept root would keep at
least **max(2 GB, 5% of the volume)** free after the item. The app has no
free-space call today: add one to the core platform layer (iOS and macOS
`volumeAvailableCapacityForImportantUsage`, Android `StatFs`, Linux
`statvfs` and Windows `GetDiskFreeSpaceExW` through `dart:ffi`). A write that
fails for lack of space anyway stops the pass the same way.

### Storage limit

Added after the diver's follow-up (2026-12-07), for phones with less room: an
optional cap on what the kept copies may take, so the newest stay offline and
older ones play from the store as before.

- **One limit over videos and photos together**, typed by the diver in whole
  GB (1 to 100,000), or no limit (the default). Decided: typed, not presets.
- **Strictly the newest.** Every hash a kept copy may stay for (the
  keepable set, wanted or not) is ranked newest first by its newest row's
  `COALESCE(taken_at, created_at)`, then `created_at`, then hash. The keeper
  walks that order adding each item's size (its kept copy's, else the row's
  `content_size_bytes` for an original or `compressed_size_bytes` for a
  rendition, else the store's HEAD) and stops at the first item that does
  not fit. Everything before it is within the limit, everything from it on
  is outside. Decided: no filling the gap with smaller older items, so what
  is kept always reads as "everything back to a date". One exception,
  decided 2026-12-07: an item larger than the whole limit on its own is
  skipped and the walk goes on, since it could never fit; stopping there
  would keep nothing at all. The status line counts such items ("2 items
  are larger than the whole limit. They play from <store>.").
- **Outside the limit** is not downloaded, and a kept copy outside it is
  removed by the tail, so new dives push the oldest copies out by
  themselves. When a size cannot be found (no row size, HEAD failed) the
  walk stops there and the tail removes nothing outside the limit that
  pass: a wrong size must never cost a copy.
- **Lowering the limit** asks first when it would remove copies ("Removes
  N copies, X GB, to fit the limit. They stay in <store>."), then removes the
  oldest. Raising it, or removing it, asks nothing.
- **Screens:** a "Storage limit" row on the Offline page under Use mobile
  data, subtitle "No limit" or the size, opening a dialog with a GB field and
  No limit, Cancel and Save. When the walk stopped at the limit, the status
  line says "Storage limit reached: copies back to <date>. Older ones play
  from <store>." The keep-open hint counts only what is within the limit.
- The free-space floor still applies within the limit.
- Refinements from review: a kept copy whose newer version (an original
  for a kept rendition, a newer rendition) does not fit stays as it is
  rather than being evicted; an item whose download failed for good takes
  no room; the store is asked a size only when the network lets the keeper
  download; and the lower-limit question counts kept copies even with no
  store or an unknown size, as a lower bound, so the diver is always asked
  before a kept copy goes.

### Playback and every other reader

Kept copies must play with no store runtime at all (store detached, account
missing). Today video playback (`resolvedFilePathProvider`,
`video_playback_providers.dart`) and `MediaItemView` reach the cache only
through `mediaStoreRuntimeProvider`'s resolver, which is null in those
cases, so the kept pool gets a reader of its own:

- A **kept-copy lookup**, built from the local cache DB and the kept root
  alone (no store, no runtime), answers "file for this item's hash, of this
  tier" in one index read and one stat. A dangling kept row is dropped and
  reads as a miss.
- It sits **after** local resolution and **before** the store fallback in
  `MediaItemView`, in `resolvedFilePathProvider`, and for thumbnails in the
  tile path, so a local file or gallery asset still wins and this device's
  own media never reads the kept pool.
- `DiskMediaStoreFetches` consults it before its own cache and network
  fetch, and so do the species-identification paths that read originals
  from the cache (`carry_on_providers.dart`, `dive_species_run_providers.dart`,
  `transient_downloads.dart`).
- A rendition's freshness check (`remoteCompressedUploadedAt` against the
  kept `sourceVersion`) applies to the kept copy too.

**The kept pool is its own store class**, sharing the `media_cache_entries`
table under its own kinds and owning its own root. `MediaCacheStore` has a
single `_root` that every `relativePath`, `_forgetPoolIfGone`,
`dropMissingEntries` and `clear` resolves against, and it is built in about
ten places; threading a second root through all of them is more change and
more risk than a sibling class. `MediaCacheStore`'s eviction, totals and
sweeps filter by kind, so they never see the kept kinds.

The missing-file sweep for kept kinds runs on every platform.
`MediaCacheIndexSweep` today runs only where `osManagesCaches` (phones), so
the kept store's sweep is scheduled by the keeper itself.

### Screens

The approved layout (option B): a summary row on **Photos and videos**, under
Cloud copies, opening its own page.

- **Row:** "Offline on this device", subtitle summarising the state ("Off",
  "Videos and photos, 412 of 1,137 videos", "Videos, all 1,137 kept").
  Shown on every platform except the web, whether or not a store is
  attached here (unattached, the page explains that copies need the store).
- **Page** `/settings/photos-media/offline`:
  - Keep videos on this device: switch, "412 of 1,137 kept, 96.2 GB" and a
    progress bar while downloading.
  - Keep photos on this device: switch, the same line.
  - Use mobile data: switch, "Off: downloads wait for Wi-Fi".
  - One status line naming what holds the keeper back, when something does:
    waiting for Wi-Fi; paused, low storage (with the free space); store not
    connected on this device; or "Downloading <file name>, 340 of 900 MB".
  - "N couldn't download": opens a list, each with its dive, file name and
    reason, a Retry per item and a Retry all.
  - Remove offline copies: confirms, then removes every kept copy and turns
    both switches off.
  - Turning a switch off confirms first ("Remove the 1,137 kept videos, 96.2
    GB? They stay in Google Drive."), then removes that type's copies.
- **Storage page:** a new category, "Offline copies", measured from the kept
  kinds, in the media group.
- Sizes and counts use the app's existing byte and number formatting and the
  diver's locale. All strings in all 11 locales.

## Edge cases the builder must cover

- 0 eligible items: the page says there is nothing to keep yet.
- The store is detached on this device while copies exist: copies stay and
  keep playing; the keeper waits and says so.
- The store is switched to another account or store: items whose hash and
  version are unchanged stay kept; others are wanted again from the new
  store.
- A video edited and re-uploaded (new hash) gets a new copy, and the old one
  is removed in the same pass's tail.
- The OS cannot purge the kept root, but a diver can delete the app's data.
  A kept row whose file is gone is dropped on read, and the next pass
  downloads it again (a periodic pass of `dropMissingEntries` covers the
  kept kinds too).
- Two devices editing at once, sync delivering hundreds of rows: the
  debounced trigger runs one reconcile, not hundreds.
- A switch turned off mid-download: the current download is cancelled at its
  next chunk and its partial deleted.

## Left to the builder

- Class and file names, provider wiring, and how the keeper is started and
  stopped within the existing runtime lifecycle.
- The exact eligible-set signature for the Drift watch, as long as it is
  cheap at 15,000 rows and changes whenever the wanted set can.
- How the per-adapter ranged download is exposed (an optional interface like
  `RangeReadStore`, or a resume offset on `getFile`), and the chunk size.
- Copy for the status lines and confirmations, within the app's voice.
- Test seams: fake store, fake network, fake free space, fake clock.
