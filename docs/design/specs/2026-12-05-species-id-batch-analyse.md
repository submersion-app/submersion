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
   is scheduled. A manual "Sync now" is never held. A sync already waiting
   out its 5 s, or an auto sync queued behind one in flight, is deferred when
   the hold is taken. Coming back to the app while held defers the library's
   sync the same way, and still syncs shared libraries, which the run does
   not write. An automatic sync's follow-up (run when the sync left changes
   behind) is deferred to the hold too, or it would run after every held
   sync.
   The logbook-wide run and a dive's own run take a hold while active, but
   not while a run waits for the device to cool down: that wait lasts until
   the diver carries on and writes nothing.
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
- *How is the progress counted with two passes?* In dives, as before: a
  dive counts as done once its last step is. The bar follows the photos and
  videos, which stay the same total. A dive whose photos are done is no
  longer "waiting its turn": its card shows the photos' result and can start
  a run of its own; when such a run (or one started before the batch got
  there) looked at the videos too, the batch passes over the dive's video
  step instead of counting them twice.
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

1. **Missing rows are not looked at.** Neither the logbook-wide run nor a
   dive's run analyses a missing row. The dive page still shows it, under
   "Missing files" as before.
2. **Duplicates are merged on the poll.** After a poll's re-keys and missing
   marks, `findManifestDuplicates` pairs each item with exactly one missing
   and exactly one active row in the subscription, leaving out a pair
   whose file name or pixel size disagree as the re-keying does
   (`manifestFilesDisagree`, a turned photo allowed).
   `ManifestDuplicateMerger` carries over, never overwriting the twin:
   - species tags; a confirmed tag confirms the twin's app tag of the same
     species; the sighting link only when both rows are on the same dive,
     filling a twin's tag that has none and never replacing its own. On
     another dive a confirmed tag links that dive's sighting, found or
     logged as tagging by hand does, and the sighting an app tag created on
     the missing row's dive goes as dismissing the tag would take it;
   - people by the rule every writer keeps (`isDuplicatePersonTag`): a
     person or video moment the twin lacks is added, and a box only fills a
     tag of the twin's that has none; tags and gear;
   - the caption when the twin has none, the favourite when either is;
   - the site and gear item the row stands for when the twin has none, and
     the species covers (crop moved to the same animal) and gear covers
     that name the missing row;
   - species ID decisions onto the twin's identification of the same animal
     (boxes overlapping by at least half) that the diver has not decided:
     undecided, or accepted only through the app's own tag. A rejection of a
     species the app tagged on the twin takes that tag, as dismissing it on
     Species to review does. Another name for an animal the app accepted
     takes the app's tag once nothing on the twin is still accepted as that
     species. The crops of identifications named now are moved to sync.
   Each pair is read again and merged in its own transaction, only while
   both rows are still in the poll's subscription and name the same item,
   the missing row removed through Unlink's path as a held delete (a final
   one waits for a running species analysis, which writes outside the
   transaction), all as one History entry "Repaired media links". The held deletes are
   drained once the merges commit.

### Decisions

- *Trigger?* Every poll, by the device that polls the subscription. The
  rows are already read for the poll, a pair is found in memory, and a
  logbook whose duplicates came before the update is cleaned on its first
  poll with no step for the diver. A migration would run on every device,
  including those that do not poll the share.
- *Two devices polling at once?* Each merges its own copy; the carried rows
  are deduplicated by species, person, tag and gear, the species and
  person tags it writes have ids derived from the twin and what they name,
  as has a sighting it logs (from the dive and species), so both devices
  write the same rows, and the delete of the missing row
  syncs as a tombstone, so the second merge finds nothing.
- *Conflicts?* The twin wins: it is the row the share lists now. The
  missing row only fills what the twin lacks. A decision goes only to an
  identification the diver has not decided; one the diver confirmed on the
  twin stays.
- *Which dive?* The twin's: it follows the corrected capture time. Nobody is
  asked, since the poll runs in the background.
- *A pair that fails to carry?* Its transaction rolls back: both rows stay
  as they were, so nothing the diver gave it is lost; the next poll tries
  again. A pair that changed since the poll read it merges as it is now,
  and one whose missing row came back is left alone.
- *Undo?* The History entry restores the missing row with its tags, people,
  tags and gear. Its identifications are not in the change log and do not
  come back, but their decisions live on in the twin.
- *Keep every missing row out of "Species to review", as #5404 proposed?*
  No. A row can be missing with no twin (deleted from the share, a local file
  moved away); its app tags and the sightings they created would then stay
  on the dive with nowhere left to confirm or reject them. The duplicates
  leave the review by being merged, which is what made a third of it.
- *A new History label?* No: "Repaired media links" says what happened and
  needs no new text in every language.
