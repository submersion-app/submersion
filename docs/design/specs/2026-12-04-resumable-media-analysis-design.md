# Resumable media analysis

Release: v1.8.8. Area: marine life identification (`lib/features/species_id`),
media viewer.

## Intent

A diver left a long video part way through its marine life scan and it never
finished. A diver who glances at a video for a few seconds should not have to
start its analysis over on the next visit. Once analysis of a piece of media
has started, it should finish, even if the diver leaves the viewer or closes
the app, carrying on from where it stopped.

## How it works today

- **Videos** are scanned a chunk at a time (`VideoIdentificationScan`); each
  chunk's stretches are stored on the media's run row
  (`media_identification_runs.scanned_ranges`), with tracks still to be named
  kept as pending rows (`MediaIdentification.isPending`). Opening a video
  again resumes from those stretches (`VideoRefreshAction.resume`), also
  after a restart.
- **Leaving stops the scan.** `IdentificationTrigger` calls
  `MediaIdentificationService.cancelPending` when the diver swipes away,
  closes the viewer or a full page covers it; the scan stops after its chunk
  and nothing carries it on until the diver opens that video again.
- **The scan reads the file through the player on screen**
  (`videoFileReaderProvider`), on purpose, so a scan never downloads. Once the
  player is gone, that reader returns null.
- **Photos** are one pass. A photo already being analysed finishes when the
  diver swipes away; one only queued is dropped.
- **The models do not run in the background** (`RunItemOutcome.notForeground`).
- **Find species runs** (#4727, #5127) already have their own lane in the
  service's queue (`_runWaiting`), served when no viewer request waits.

## Goals

- A video scan the viewer started and did not finish carries on by itself
  after the diver leaves it, until the whole video is scanned.
- A scan that was unfinished when the app closed carries on after the next
  launch, without the diver opening the video.
- Nothing already scanned is ever scanned again because the diver left or the
  app closed. At most the chunk in progress at a hard quit (about 10 s of
  video) is redone.
- Whatever the diver is looking at keeps first call on the models.

## Non-goals

- Running analysis while the app is in the background or closed. The models
  cannot; work continues when the app is in the foreground again.
- Analysing media the diver only swiped past. A queued request that never
  started is still dropped when the diver leaves it, as today (the diver's
  choice: only analysis that actually started is finished).
- Persisting photo analyses across a quit. A photo pass takes seconds; a
  photo interrupted by a quit is analysed again the next time it is opened,
  as today.
- New settings.

## Anti-goals

- Downloading originals in the background. A carried-on scan reads only a
  copy already on this device; it never starts a download.
- Slowing the viewer: a carried-on scan never delays the media on screen.
- Taking over a scan another device made: runs made elsewhere are never
  resumed here (`decideVideoRefresh` already refuses, issue #4876).

## Approaches considered

- **A. Hand the scan to the background lane, find unfinished scans from the
  database at launch (chosen).** On leaving, the viewer's running video job
  becomes a background job in the lane Find species runs use; at launch, the
  stored runs say which scans are unfinished. No new storage beyond one
  cutoff time; deleted media and logbook switches drop out by themselves.
- **B. A separate on-device list of unfinished media with its own lane.** An
  explicit order across launches, but it duplicates what the run rows already
  record and can drift from them (deletes, logbook switches). Not chosen.
- **C. Never stop the viewer's scan.** Smallest change, but it does not
  survive a quit, so it still needs A's launch step or B. Dropped.

## Design

### What qualifies

A video qualifies for carrying on when its scan **started**: it has a run row
whose stored stretches do not yet cover the whole video
(`!ScannedRanges.isComplete(videoDurationMs)`), or it has pending tracks, and
that run was made on this device (`MediaIdentificationRun.madeOn`). A video
whose request was queued but never ran has no run row, and does not qualify.

A video run with no length stored yet (the app quit during the first chunk,
before `videoDurationMs` was written) counts as unfinished; it is told apart
from a photo run by its video detector id (`videoRunDetectorId`). (Builder's
call, settled in review.)

**Only scans worked on since this release (the diver's decision).** A run is
stored the moment a scan starts, so every video opened before v1.8.8 already
has an unfinished run on record. That backlog is not carried on. On its first
launch, v1.8.8 records a cutoff time on this device (a single on-device
preference, not synced). The launch step queues only unfinished runs whose
scan stored work after the cutoff. An older unfinished scan still resumes when
the diver opens the video, as today, and once a chunk of it is stored on
v1.8.8 it counts as new and carries on like any other.

### Leaving a video mid-scan

When the viewer leaves a video whose scan is running (swipe, close, a full
page covering the viewer), the scan is not cancelled. The job stops following
the playhead and moves to the background lane, where it carries on chunk by
chunk, in time order from the first unscanned gap.

- Viewer requests still come first: a viewer request arriving stops a
  background scan after its current chunk, as a run's scan stops today, and
  the scan goes back to the head of the background lane.
- Order in the background lane: carried-on videos first, in the order they
  were left; Find species run items after them.
- Coming back to the video while it is queued or running in the background
  turns it back into the viewer's scan, following the playhead, from the
  stretches already stored. Nothing restarts.
- A Find species run asking for the same video takes the background job over
  rather than queuing a second one, with the run's own file rules (a run may
  fetch a copy, as it does today). If the run is cancelled, the scan goes on
  as a background scan again, refusing downloads. (My call, settled in
  review.)
- The background lane also holds back while the diver is using the models or
  a video directly: while a video is playing in the viewer (so two videos are
  never decoded at once), and while the Identify camera's live naming or an
  Identify session holds the vision engine. It carries on when they end. The
  viewer's own scan of the video on screen is unaffected. (My call, settled
  in review.)

### File access without the player

A background scan resolves the video with an on-device-only resolver: a local
file, a Photos library original held on this device, or a copy already in the
app's media cache, reusing `isOnDevice` / the Find species run's resolver with
downloads refused. A video with no copy here is skipped for this session
(outcome `unreadable`) and stays unfinished; the viewer's next opening of it
resumes it, and the next launch tries again.

### Across a quit or crash

When the identification service starts for a logbook (app launch, and a
logbook switch, keyed by the database generation), it reads the unfinished
runs made on this device and queues each in the background lane, oldest
`analysedAt` first. Each request runs through the same resume path as
today (`VideoRefreshAction.resume`), so a pack or place change since is
handled as it is on opening.

The launch step waits for the app to settle (the first frame and the
species pack load) and does nothing when the feature is off, the pack is
not installed, or the platform does not scan video (Linux, web).

### App in the background, heat, failures

- App to the background: a background scan stops after its chunk and goes
  back to the head of the lane; it carries on when the app is in the
  foreground again. This moves the lifecycle handling the trigger widget does
  today for the on-screen video into the service, for background jobs.
- Device too warm (`tooHot`): carried-on scans stop for this session;
  unfinished ones carry on at the next launch or when the diver opens one.
  Find species runs keep their own heat handling and are still served.
  (My call, settled in review.)
- An engine failure on one video skips that video for the session; it stays
  unfinished and is tried again at the next launch.

### Settings

- Media identification on opening turned off: scans already started still
  finish (the diver started them, by opening or by hand); nothing new is
  started. Turning the whole feature off, or removing the pack, stops the
  lane (pack changes already pause the queue via `changePack`).

### What the diver sees

No new screens or controls. Reopening a video whose scan is running in the
background shows its live progress in the labels menu, as the viewer does for
its own scan today (`progressOf`). Stretches and labels found in the
background appear when the video is next opened.

## Left to the builder

- How the job changes lanes inside `MediaIdentificationService` (a flag on
  `_Job` versus moving it between `_waiting` and `_runWaiting`), keeping the
  existing guarantees: the generation check, `settle`/`settleAll`,
  `changePack` and `dispose`.
- The repository query for unfinished runs (filter in SQL on video runs, this
  device and the cutoff, finish the `isComplete` check in Dart), and how the
  launch step finds each `MediaItem`.
- Where the cutoff lives (a shared preference is fine) and which run field
  marks "work stored after the cutoff" (`analysedAt` if each chunk restamps
  it, otherwise a field the chunk write already touches).
- Where the launch step is wired (a provider that runs once per database
  generation) and how it waits for the pack.
- Auto-apply (`onItemSettled`) runs for a background-finished video as it
  does for one the viewer finished.
- Tests: service-level tests for leave-then-continue, preemption by a viewer
  request, return to the viewer, background-to-foreground, launch sweep
  (made here vs elsewhere, complete vs not, deleted media, other logbook),
  and the on-device-only resolver refusing downloads.
