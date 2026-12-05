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
2. **Photos of every dive first, then the videos.** The logbook-wide run is
   split into steps (`speciesBatchSteps`): a photo step for every dive, then
   a video step for every dive with videos. A dive without videos stays one
   step for both kinds, as before. Each step is a dive run limited to one
   kind (`DiveSpeciesRun.start(only:)`), applied right after it under the
   batch's one History entry. The steps are what is kept for a restart, so a
   batch carries on in the pass it was in; a batch kept by an older build has
   no `only` and runs both kinds per dive, as it did.
3. **Per-step timing in the debug log** (`SpeciesItemTiming`): one line per
   photo or video with fetch, decode, the models, naming and the writes, and
   the idle gap since the item before. The timing rides in the item's zone,
   so the engine adds its steps without being handed it. Nothing is timed
   when the log would not keep a debug line (debug mode off).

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
- *Fetch and decode the next photo ahead?* Not in this change. The debug
  run measured no idle gap between photos, so overlapping would save at most
  the fetch and decode (~0.4 s of ~1.2 s), and only on a device with cores to
  spare. A photo that has to be downloaded first would be fetched before its
  download is noted, so "delete downloads again" could leave it behind, and
  a decoded 12 MP photo holds about 48 MB. Worth it only if the timing log
  of a release run shows fetch or decode as the larger share.
- *How is the progress counted with two passes?* Per step: a dive with
  photos and videos counts twice ("dive 130 of 150" over 120 dives). The bar
  follows the photos and videos, which stay the same total; a count of
  dives that restarts at 1 for the videos would read as the run starting
  over.
- *Which dive's run does the hold cover?* Both: the logbook-wide run holds
  for its whole length, across the hand-over between dives, and a dive's own
  run holds while any dive run is queued or going. A hold released between
  two dives would let a sync start each time.

## 2. Review effort and confidence

### Findings

- Pack bars: suggest from 0.47, confident from 0.93 (precision 0.865 at the
  suggest bar). Of all identifications in the logbook, about 2 % were
  confident; most media with a suggestion had none confident.
- Auto-applied tags are unconfirmed and still listed in "Species to review".
- No suggestion shows how sure the app is; the only percentages are per naming
  level in Settings.

### Decision: no change here

Checked against the current "Species to review" before building anything:

- What passes the confident bar is already told apart: auto-apply tags it,
  and the page lists it under "Tagged by the app", apart from "Suggested".
- Confirming at once already exists: Yes or No per species and dive for all
  its photos, "Yes to all" per dive, and "Yes to all" over every dive with
  app tags (#5340).
- Everything under "Suggested" is below the confident bar by definition. A
  band within it (for example "likely" against "possible") would add a label
  to each row but not take a single confirmation away, and it needs a bar
  the pack does not measure.

What did take confirmations away is part 3: about a third of the open
suggestions belonged to missing duplicates. Keeping missing rows out of the
review is in #5404; no separate issue for this part.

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
