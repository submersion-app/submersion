# Find species across the logbook: speed, confidence and duplicated Synology rows

Covers #5406 (speed), #5404 (merge rows earlier polls duplicated) and the
review-effort findings of the same investigation. Written from one real
logbook-wide run on Windows (v1.8.8.9903) and a Windows debug build of the
same code measuring every step.

## 1. Speed (#5406)

### Measurements

Real run, release build, auto sync on, auto-apply on:

- about 13 photos per minute (4.5 s per photo), steady for the whole run
- Task Manager: CPU about 13 %, GPU about 1 %, one short network spike per
  photo, then 4 to 5 s of nothing; the app used less than one core in total
- downloading an original from the same share in a browser: 0.16 to 0.26 s

Debug build of the same code, no sync provider, auto-apply on, same photos
("Check again" over the logbook), per-step timing:

| Step per photo | Time |
|---|---|
| fetch from the share (`resolve`) | ~0.25 s |
| decode a 12 MP photo (`decode`) | ~0.18 s |
| detectors in the worker (`detect`) | ~0.44 s |
| crop, JPEG-encode and embed each animal (`embed`) | 0.1 to 0.3 s per animal |
| naming, rows, embeddings, crops written | ~0.1 s |
| gap between two photos | ~0 |
| **total (median)** | **~1.2 s** |

A debug build is slower than a release build, so the 3 s per photo the real
run lost are spent on something the debug run did not have. Auto-apply and the
number of animals per photo were ruled out (same setting; 2.8 against 1.75
animals per photo on average, worth ~0.3 s). What is left is auto sync:
`SyncNotifier._scheduleAutoSync` runs a sync 5 s after every local change, and
a change during a sync queues the next one. A logbook-wide run writes rows for
every photo, so the device syncs without pause for the whole run, reading and
uploading changes of a large logbook next to the analysis.

Videos: a run takes every dive in turn, its photos first and then its videos
(`DiveSpeciesRun._run`). A video is scanned at roughly real time, so a dive
with a few minutes of video holds back the photos of every dive after it.

### Changes

1. **Hold auto sync while a species run is going.** A small, generic
   `AutoSyncHolds` (core sync): anything doing bulk work takes a hold and
   releases it when done. While held, a change does not schedule the 5 s sync;
   it is remembered, and at most one auto sync runs per hold interval
   (10 minutes), so other devices still see progress on a long run. When the
   last hold is released and changes were remembered, the normal 5 s auto sync
   is scheduled. A manual "Sync now" is never held.
   The logbook-wide run and a dive's own run take a hold while active.
2. **Photos of every dive first, then the videos.** The logbook-wide run runs
   in two passes over its dives: photos, then videos. Applying, History entry,
   resume and progress keep working per pass.
3. **Fetch and decode the next photo while the current one is analysed.** One
   photo ahead, photos only: at most one extra decoded photo in memory (12 MP
   RGBA is about 48 MB). A prefetched photo that is not used (the run stopped,
   another logbook opened) is dropped; a download taken only to look is
   deleted as before.
4. **Per-step timing in the debug log**, one line per item and a summary per
   run, so a slow run can be diagnosed from a log instead of a profiler.

### Decisions

- *Hold or turn auto sync off during a run?* Hold with a 10-minute cap.
  Turning it off would leave other devices without any progress on a run of
  hours; syncing after every change is what costs the time.
- *Throttle inside SyncNotifier or in the species run?* A generic hold in the
  sync layer. Other bulk work (imports, repairs) has the same pattern and can
  take a hold later; the species code does not learn about sync internals.
- *Parallel analysis of several photos?* No. The worker serves one call at a
  time and the detectors already use several threads; overlapping the
  fetch/decode of the next photo with the analysis of the current one takes
  the idle time out without holding several decoded photos.
- *Videos in the prefetch?* No. A video is read frame by frame by its own
  scanner; nothing to fetch ahead.

## 2. Review effort and confidence

### Findings

- Pack bars: suggest from 0.47, confident from 0.93 (precision 0.865 at the
  suggest bar). Of all identifications in the logbook, about 2 % were
  confident; most media with a suggestion had none confident.
- Auto-applied tags are unconfirmed and still listed in "Species to review".
- No suggestion shows how sure the app is; the only percentages are per naming
  level in Settings.

### Changes

To be specified after part 1 lands: a coarse confidence band per suggestion
derived from the pack's own bars (no new thresholds), and confirming all open
suggestions of one species on a dive at once.

## 3. Duplicated Synology rows (#5404)

### Findings

- In an affected logbook every missing row (`isOrphaned`) had an active row in
  the same subscription with the same Synology item id; part of them with the
  same URL, the rest differing only in `cache_key`.
- The new row's capture time was shifted by 1 to 2 hours, and many pairs sit on
  different dives; the new time matched the dive's window far more often.
- Both rows were analysed; "Species to review" lists suggestions of missing
  rows too. A few species tags existed only on the missing row.

### Changes

To be specified after part 1 lands, following #5404: pair a missing row with
the single active row of the same item id, carry its tags, people, gear,
caption and species decisions over, remove it as Unlink does, and keep missing
rows out of "Species to review" and the logbook-wide run.
