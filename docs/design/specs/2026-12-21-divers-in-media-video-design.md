# Divers in media, slice 4: divers in video

Slice 4 of issue #5887. Programme spec:
[2026-12-18-divers-in-media-design.md](2026-12-18-divers-in-media-design.md).
Slice 3 (photos, PR #5963):
[2026-12-19-divers-in-media-photos-design.md](2026-12-19-divers-in-media-photos-design.md).

## Intent

A dive library is mostly video. Today a video's people tag is one frozen
moment that shows only when paused, and the video scan throws away every
diver box it could find. This slice finds the divers in a video, follows
each one as a track, and lets the diver name a track once so the name stays
with that diver while the video plays.

The diver also asked for a way to find divers across many videos at once,
alongside finding species, rather than only one video at a time as it plays.

## Goals

- A video's divers are found by the same scan that finds its fish, in the
  same pass over the same decoded frames.
- Each diver found shows on the video as a dot that follows them while the
  video plays and while it is paused.
- Naming a dot creates an ordinary people tag, and from then on the name
  follows that diver for the rest of the track, on every device.
- "Find species" also finds divers, on videos and photos, including media
  whose fish are already current. Fish are never found again for this.
- A diver the user does not want to name can be dismissed once, on every
  device.

## Non-goals

- Exporting names in clips (slice 5).
- Telling divers apart automatically or suggesting names (programme
  non-goals).
- Syncing diver tracks. They are derived data, as photo marks are in slice 3.
- Showing each diver's time on screen as spans on the scrub bar. The existing
  amber mark per people tag stays as it is.
- A library sweep nobody started. Divers are found as a video plays, when it
  is analysed again, or when the user starts "Find species".

## Anti-goals

From the programme, all of which apply here:

- Diver finding changes animal identification. A video whose fish run is
  current keeps every fish row and decision; its fish are not scanned again
  because divers are being found.
- A name shown on someone the diver did not name. A name never crosses a
  gap of more than 3 seconds, and never jumps to another diver where two
  divers cross (section 3).

## Approaches considered

1. **Extend the existing video scan (chosen).** `VideoIdentificationScan`
   already decodes each sampled frame once and runs the fish detector on it.
   The diver detector runs on the same frame in the same engine call. Diver
   boxes go to a second `VideoTracker`, and the tracks are stored in the
   device cache. A video whose fish are current gets a divers-only mode of
   the same scan. Playhead following, chunking and resuming are shared. The
   cost: the scan file is 819 lines, over the 800 limit, so it is split
   before diver code is added.
2. **A separate diver scan service.** This would keep diver code out of a
   large file. But a video never scanned before would be decoded twice, and
   decoding is a large share of the 1.1 to 1.6 s per 10 s of 4K measured on
   iPhone. Two scans would also each follow the playhead and could compete
   for the same stretch. Rejected.
3. **Diver tracks as unsynced rows beside the fish run.** The programme
   spec puts unnamed marks in the device cache, not the logbook. Rejected.

## The design

### 1. What is stored

All of this lives in the device cache database (`LocalCacheDatabase`, version
30), never synced, never backed up, and removed with the media, next to the
removal of slice 3's checks and marks.

- **A video's diver check:** one row per video. It records the media id, the
  people detector's id, a diver tracker version, the video's length, and the
  stretches scanned for divers (the same `ScannedRanges` form a fish run
  keeps). This can be the existing `diver_checks` table with nullable video
  columns or a table of its own (builder's call).
- **Diver tracks:** one row per track. It records the media id, start and end
  in milliseconds, the detector score, and the path: a box per sample, in the
  compact form fish track paths use.

A video needs diver finding when the pack has a diver detector this device
can run, diver finding is on, and the video's check is missing, was made with
another people detector id or tracker version, or does not cover the whole
video. A changed id or version throws away the video's diver tracks and its
check, and only divers are scanned again. The fish run is not touched, and
`videoTrackerVersion` is not bumped.

### 2. The scan

`VideoIdentificationScan` gains diver finding. Its frame pass moves out of
the main file first, so that no file passes 800 lines.

- **The engine call.** `VisionEngine.detectVideo` takes which detectors to
  run: animals, people, or both. Both engines honour it. `VideoScanner.swift`
  runs the people model on the same decoded frame when asked; today it never
  does. The ONNX pipeline runs `_detectPeople` on the frame. `FrameDetections.people`
  and `VideoDetections.peopleFailure` already carry the result.
- **Each chunk** runs the fish detector only where fish are not scanned yet,
  and the diver detector only where divers are not scanned yet. Nothing is
  scanned again for a kind that already covers it. A chunk is picked
  from video that either kind still lacks, using the same playhead rules
  (`nextVideoChunk`, `PlayheadReport`).
- **Divers-only mode** is that rule on a video whose fish already cover it
  all. It runs no fish detector, no cropping, no naming, and writes nothing to
  the fish run.
- **Diver tracks** come from a second `VideoTracker`, fed only diver boxes,
  carried across consecutive chunks, across a seam with a stretch scanned
  earlier, and across a gap of up to 3 seconds (`LostTrackLink`), under the
  same rules fish tracks follow. A diver whose track was split only because
  the scan was split keeps one track, so a name is not lost at a chunk seam.
- **Storing** happens with the chunk. A chunk's diver stretches are recorded
  only if the people detector ran. A `peopleFailure` stores the chunk's fish
  as today and leaves its diver stretch unscanned, so it is tried again. A
  chunk with no divers records the stretch with no tracks.
- **Cost.** The diver model's cost per video frame has not been measured.
  The engine call that runs people on video is built first, sampling at
  250 ms. The maintainer then runs it once on their iPhone over a 4K clip,
  with buddy clips among the videos, as slice 3 did for photos. If divers
  add more than 25% to pass 1's time, the diver detector runs on every
  second sample (500 ms) while fish stay at 250 ms, and the diver tracker's
  gap settings follow its own interval. Everything after the engine call
  waits for this run, so only one sampling path is built. The measurement
  and the choice go in the PR.

### 3. Tracks and names

A people tag on a video already has a moment (`media_people.videoPositionMs`)
and a box.

- **A tag names a track** when, at the sample nearest the tag's moment, the
  track's box and the tag's box overlap by most of the smaller box (slice 3's
  "a tag covers a mark" rule, which also covers only the one track it overlaps
  most). The tag then names that whole track.
- **Tags made before this slice** name their tracks the same way once the
  video is scanned for divers. Nothing is written for that.
- **A tag that names no track** (hand-placed where nothing was found) shows
  as a frozen moment, as today.
- **One track, two tags** (the diver named the same track twice, with
  different people): at each moment the track shows the name of the tag
  nearest in time (builder's call).
- **Crossing divers (decided: split only when unsure).** The tracker links
  by overlap and distance, and where two divers cross it can swap them,
  which would carry a name onto someone else. Two divers side by side or one
  behind the other keep their tracks for as long as each box clearly
  follows its own diver from sample to sample. Both tracks end only where
  the app cannot tell which box continues which track: the boxes merge, or
  the links are close enough to swap. The new pieces after that come back as
  dots, to be named again. A name is never guessed across such a moment
  (anti-goal). "Clearly" is a margin between the best and second-best link
  that the tracker sets and tests (builder's call), checked on buddy clips
  in the maintainer's iPhone run (section 2).
- **Where a moment falls between samples** (a tag, a dismissal, or the
  playhead), the track's box is interpolated between its two nearest
  samples. A track not in view at that moment (before its start, after its
  end, or in a gap) matches nothing (builder's call).

### 4. On the video

A new layer beside `VideoIdentificationLayer` and `VideoPeopleLayer`, shown
under the same conditions (labels shown, tag mode off):

- **Playing and paused**, each diver track in view at the playhead shows. An
  unnamed track is a person dot. A named track is the person's name, drawn as
  people tags are drawn. Both follow the track's box from sample to sample,
  using the geometry the fish labels use (`TrackLabelGeometry`, `TrackDot`).
- A track that is dismissed (section 5) shows nothing.
- A named track hides the frozen-moment box of the tag that names it, so one
  diver never shows twice.
- A person dot hides an unnamed fish dot whose box overlaps it at an IoU of
  0.5 or more at that moment (slice 3's rule). A named fish's pill is never
  hidden.
- **Tapping a dot while playing** pauses the video on that frame, then opens
  the picker as tapping a dot on a paused frame does. Fish labels on video
  take taps only while paused; diver dots are the exception, because a
  moving dot is the thing the diver wants to name.
- **The picker** is slice 3's ("Who is this?", `showPersonPickerSheet`, with
  "Don't ask about this one"). Picking a person holds a people tag at the
  paused moment on the track's box at that sample, through `PersonTagEdits.add`,
  written on Save with the same "add this buddy to the dive" offer.

### 5. Dismissals

`media_diver_dismissals` gains a nullable `video_position_ms` column (logbook
schema 463, or the next free number when this lands). A photo dismissal
leaves it null.

"Don't ask about this one" on a video stores the paused moment and the
track's box at that sample. On any device a track is dismissed when, at the
sample nearest a dismissal's moment, its box overlaps the dismissal's box at
an IoU of 0.5 or more. The dismissal hides that whole track, not one frame.
A new piece after a gap or a crossing is a new track and is asked about
again.

The column goes through the serializer, the change log, backups and every
place that lists synced columns, as the table did in slice 3.

### 6. Finding divers across many videos

Both "Find species" runs find divers (decided): the library run
(`SpeciesBatchPlanner`, `SpeciesBatchRun`) and the run from one dive's page
(`DiveSpeciesRun` and its panel). Each treats an item as work when its fish
are not current, or when it needs diver finding (section 1 for video, slice
3's check for a photo). A dive whose fish are all current but whose divers
are not offers a run, counted the same way with the divers line.

- A video or photo whose fish are not current gets fish and divers in one
  pass, as now plus the diver boxes.
- A video whose fish are current gets the divers-only scan. A photo whose
  fish are current gets slice 3's diver-only engine call.
- The confirmation keeps its count, and adds a line when some items need only
  divers. The line counts those items, for example "310 of them are only
  checked for divers."
- "Download, check, then delete again" covers the divers-only pass. Cloud
  media is downloaded for it and deleted afterwards, as for a fish pass.

What counts as checked elsewhere stays fish-only: `upToDate`, a dive's "all
checked", and Home's new-media hint. Otherwise the whole library would read
as unchecked when the diver model arrives (builder's call, carried over from
slice 3).

### 7. When a single video is scanned

- **Playing or opening a video** with "identify on open" runs the scan as
  today. `decideVideoRefresh` gains the diver side, so a video whose fish are
  current but whose divers are not resumes in divers-only mode instead of
  doing nothing.
- **"Analyse again"** redoes both.

## Range of divers

- **A video with no divers:** a check covering it all with no tracks, never
  scanned for divers again.
- **A crowded frame:** at most 12 diver boxes per frame (the pack's
  `maxBoxes`).
- **A one-hour video:** 14,400 samples at 250 ms. Diver paths use the
  compact form fish paths use, and are read by video, not loaded for the
  whole library.
- **A library of thousands of clips:** the first "Find species" after this
  ships counts most of it as divers-only, which the confirmation line
  explains. Nothing runs without the user starting it.
- **A short clip** under one chunk: one chunk, as today.
- **No diver detector, diver finding off, or no pack:** nothing changes, and
  the confirmation shows no divers line.
- **Phone and desktop widths:** dots and names scale with the video's frame
  as the fish labels do; the picker is the existing sheet.

## Platforms

Every platform with an engine: Core ML on iPhone, iPad and Mac; ONNX on
Android, Windows and Linux. Diver finding follows slice 3's memory floor and
its default (on for every engine above the floor). The
`--dart-define=DIVER_DETECTION=false` switch turns it off for a build.

## Testing

TDD, as the app tests today; only the changed test files run locally.

- The decision: a video needs diver finding with no check, another detector
  id, another tracker version, a partial check, diver finding off, or no
  detector.
- The scan: a fresh video runs both detectors in one call per chunk. A video
  whose fish are current runs people only, and leaves every fish row
  untouched. A partly fish-scanned video runs each detector only where its
  kind is missing. A `peopleFailure` stores the fish and leaves the diver
  stretch unscanned.
- Diver tracks continue across a chunk seam, across a seam with an earlier
  stretch, and across a 3 s gap; they keep through two divers side by side
  whose links are clear, and end across a longer gap and where two links
  are too close to tell apart.
- Names: a tag names the track it covers at its moment; a tag older than the
  scan names its track; an uncovered tag stays a frozen moment; two tags on
  one track show the nearer in time.
- Dismissals: a dismissal hides the track it overlaps at its moment (0.5
  hides, 0.49 does not); a later piece is not hidden; the column's serializer
  round trip, change log and backup.
- The layer: dots and names follow while playing; a named track hides its
  tag's frozen box; tapping a dot while playing pauses and opens the picker.
- The batch: counts and the divers line, divers-only items for both kinds,
  and download-and-discard for a divers-only video.
- Both engines' `detectVideo` with people asked returns per-frame people
  matching the photo call on the same frame (ONNX in a Dart test; Swift
  through the vision tool, as slice 2 measured).

## Left to the builder

- Whether a video's check extends `diver_checks` or has its own table.
- The link margin under which two diver tracks count as unsure and end.
- How the frame pass is split out of the scan file, and how a chunk is
  divided when only part of it needs fish.
- Short flicker tracks, and a `peopleFailure` part-way through a chunk.

Decided with the maintainer after the builder check: crossings split only
when unsure (section 3); both "Find species" runs find divers (section 6).
Calls made in writing: the 25% rule and the measure-first order (section
2), interpolation between samples (section 3), and "checked" staying
fish-only (section 6).
