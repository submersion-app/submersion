# Divers in media, slice 4: divers in video, Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline in this session (never subagents). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Find the divers in a video with the scan that finds its fish, follow each one as a track whose dot or name moves while the video plays, and let both "Find species" runs find divers in videos and photos.

**Architecture:** The video scan gains a diver collaborator (`VideoDiverTracking`) that feeds the people boxes of each chunk to a second `VideoTracker` and stores tracks and stretches in the device cache (v30). Each chunk runs each detector only where its kind is missing. Names and dismissals are matched to tracks at their moment on every device; nothing about tracks syncs. Runs treat an item needing divers as work, while "checked" elsewhere stays fish-only.

**Tech Stack:** Flutter, Riverpod, Drift (logbook DB and `LocalCacheDatabase`), Swift (Core ML engine), Dart ONNX engine.

**Spec:** `docs/design/specs/2026-12-21-divers-in-media-video-design.md`

## Global Constraints

- Issue #5887; every commit and the PR say `Refs #5887`. No em-dashes anywhere; no AI attribution anywhere.
- Diver finding runs only when `_peopleDetectorId(pack)` is non-null (diver finding on, a people detector for this engine, its model on disk); with it null every path behaves exactly as before this slice.
- Fish never change because of divers: no fish row, run, decision, crop or embedding is written by a divers-only pass, and `videoTrackerVersion` stays 6.
- Unnamed tracks and video diver checks live only in `LocalCacheDatabase` (version 30): no HLC, never synced, never backed up, removed with the media.
- A name never crosses a gap of more than 3 s (`VideoTracker.defaultMaxLostSamples` at 250 ms) nor an unsure link (Task 3).
- The match overlap is `diverMatchOverlap` (0.5) for dismissals and fish-dot hiding; "a tag covers a track" is slice 3's rule (more than half of the smaller box, the one it overlaps most by IoU).
- Most diver boxes per frame: `maxDiverMarks` (12).
- Logbook schema: the dismissal column takes the next free number after 462 on main and open PRs (check both before writing the rung).
- Local test runs: only the test files a task writes or changes, by path; never a folder. Background runs under `timeout 900`.
- `dart format .` and `flutter analyze` before each commit. Stage explicit paths. Never stage the libdivecomputer submodule.
- New user-facing strings go in all 25 ARB files under `lib/l10n/arb/`, then regenerate l10n.

## Review Focus

1. A video whose fish run came from another device: divers are still found here, and the fish run is never resumed or rewritten (Task 7 test `divers-only leaves another device's run untouched`).
2. Diver finding turned off, or the diver model deleted, after tracks were stored: no dots, no names via tracks, every tag back to a frozen moment, no batch line (Task 10 test `no detector shows no dots` and Task 12 test `planner counts no divers without a detector`).
3. A logbook switched mid-chunk: nothing of that chunk's divers stored (Task 6 test `another logbook stores no divers`).
4. A video deleted while its divers-only scan runs: its diver rows removed, never orphaned (Task 7 test `deleted during a divers-only scan leaves no rows`).
5. A tag placed by hand on a moment where a track exists but on a different diver: it names nothing and stays a frozen moment (Task 9 test `tag on another diver names nothing`).

---

### Task 1: Split the scan's track handling out of the scan file

**Files:**
- Create: `lib/features/species_id/data/services/video_identification_scan_tracks.dart` (a `part of 'video_identification_scan.dart'`)
- Modify: `lib/features/species_id/data/services/video_identification_scan.dart`
- Test: `test/features/species_id/data/video_identification_scan_test.dart` (unchanged; run only)

**Interfaces:**
- Produces: `extension _ScanTracks on VideoIdentificationScan` holding `_feed`, `_joinSeam`, `_startRun` unchanged in behaviour. The main file ends under 650 lines.

- [ ] **Step 1:** Move `_feed`, `_joinSeam` and `_startRun` (with their doc comments) into the part file as an extension; fields they write become package-private only if Dart requires it (it does not for a part).
- [ ] **Step 2:** Run `timeout 900 flutter test test/features/species_id/data/video_identification_scan_test.dart`. Expected: all pass, same count as before the move.
- [ ] **Step 3:** Commit `refactor(species-id): move the video scan's track handling to its own part`.

### Task 2: Engines run people on video frames when asked

**Files:**
- Modify: `lib/features/species_id/domain/services/vision_engine.dart`, `lib/features/species_id/data/engines/channel_vision_engine.dart`, `lib/features/species_id/data/engines/onnx/onnx_vision_engine.dart`, `lib/features/species_id/data/engines/onnx/onnx_worker.dart`, `lib/features/species_id/data/engines/onnx/onnx_worker_core.dart`, `lib/features/species_id/data/engines/onnx/pipeline/onnx_pipeline.dart`, `packages/submersion_vision/darwin/Classes/VideoScanner.swift`, `test/features/species_id/data/fake_vision_engine.dart`
- Test: `test/features/species_id/data/channel_vision_engine_test.dart`, `test/features/species_id/data/onnx/onnx_pipeline_test.dart` (existing files; add cases)

**Interfaces:**
- Produces: `Future<VideoDetections> detectVideo({required String path, required int startMs, required int endMs, required int sampleIntervalMs, bool animals = true, bool people = false, void Function(int ms)? onFrame})`. With `animals` false a frame's `boxes` is empty and no animal detector runs. With `people` true each frame carries `people` (null where the detector failed; `peopleFailure` set). Channel args gain `'animals'` and `'people'` booleans.
- Produces (ONNX): `FrameBoxes detectFrame(RgbaImage frame, {bool animals = true, bool people = false})` and `Future<FrameBoxes> detect(RgbaImage frame, {bool animals = true, bool people = false})` on the worker.

- [ ] **Step 1: Failing tests.**
  - Channel: `detectVideo sends the detectors asked` (args contain `'animals': false, 'people': true`) and `detectVideo reads each frame's people` (reply frame `people: [{x,y,width,height,score}]` becomes `FrameDetections.people` with one `DetectedBox`).
  - ONNX pipeline: `detectFrame with people returns the people detector's boxes` (with the test people model loaded, `people` non-null and equal to `detectPeopleOnly` on the same image's `people`); `detectFrame without animals runs no animal detector` (`boxes` empty).
- [ ] **Step 2:** Run both test files by path. Expected: FAIL (unknown named parameter / null people).
- [ ] **Step 3:** Implement. Swift: read `args["animals"] as? Bool ?? true` and `args["people"] as? Bool ?? false`; skip `detectBoxes` when animals is false; when people is true set `frame["people"]` from `pipeline.detectPeople(in: image)` when it returns non-nil; replace the "No people detector over a video frame" comment. ONNX: thread the two flags through engine, worker message and core into `_detectEach(frame, withPeople: people)` and skip the animal inputs when `animals` is false. Fake engine records the flags it was called with in `videoCalls`.
- [ ] **Step 4:** Run both test files. Expected: PASS.
- [ ] **Step 5:** Commit `feat(species-id): engines find divers in video frames when asked`.

### Task 3: Diver track entities, the decision, and the unsure link

**Files:**
- Create: `lib/features/species_id/domain/entities/diver_track.dart`, `lib/features/species_id/domain/entities/video_diver_check.dart`, `lib/features/species_id/domain/services/video_diver_rules.dart`
- Modify: `lib/features/species_id/domain/services/video_tracker.dart`
- Test: `test/features/species_id/domain/video_diver_rules_test.dart`, `test/features/species_id/domain/video_tracker_unsure_test.dart`

**Interfaces:**
- Produces: `class DiverTrack extends Equatable { String id; String mediaId; int startMs; int endMs; double score; List<TrackSample> path; copyWith }`.
- Produces: `class VideoDiverCheck extends Equatable { String mediaId; String peopleDetectorId; int trackerVersion; int durationMs; ScannedRanges scanned; DateTime checkedAt; copyWith }`.
- Produces: `const int diverTrackerVersion = 1;` and `bool needsVideoDiverScan({required VideoDiverCheck? check, required String? peopleDetectorId})`: false with no id; true with no check, another id, another `trackerVersion`, or `!check.scanned.isComplete(check.durationMs)`.
- Produces: `VideoTracker({..., double? unsureMargin})`. Null keeps today's behaviour exactly. When set, in `add`, a pair `(t, b)` made by `matchLinksLiveFirst` is unsure when another live link from `t` to some box, or from some track to `b`, scores within `unsureMargin` of the pair's score. Every track in an unsure pair is closed in that frame (flicker rules unchanged) and its box opens a new track. Produces `const double diverUnsureMargin = 0.15;` in `video_diver_rules.dart`, tuned in Task 8.

- [ ] **Step 1: Failing tests.**
  - `needsVideoDiverScan`: no id gives false; null check true; other id true; `trackerVersion: 0` true; scanned `[0, 5000)` of 10000 true; scanned `[0, 10000)` with the same id and version false.
  - Tracker with `unsureMargin: 0.15`: `two divers side by side keep their tracks` (boxes A at x 0.10 and B at x 0.40, width 0.2, moving right 0.01 per frame for 8 frames: 2 open tracks, each 8 points, none closed); `two divers crossing end both tracks` (A and B move towards each other until their boxes overlap at IoU 0.6, then apart: the tracks before the crossing are closed and two new tracks open after it, so no track holds points from both sides); `a merged box ends both tracks` (one box overlapping both last boxes equally: both close).
  - Tracker with `unsureMargin: null`: `fish tracking is unchanged` (the same crossing input yields exactly what `VideoTracker()` yields today: compare `openTracks` and closed lists to a tracker built without the argument).
- [ ] **Step 2:** Run both files by path. Expected: FAIL (undefined names).
- [ ] **Step 3:** Implement the entities (with `copyWith`), the rule and the margin check inside `add` after the pairs are made and before points are appended.
- [ ] **Step 4:** Run both files. Expected: PASS.
- [ ] **Step 5:** Commit `feat(species-id): diver tracks, their decision, and ending tracks at unsure links`.

### Task 4: Chunks uniform for each kind

**Files:**
- Modify: `lib/features/species_id/domain/services/video_scan_order.dart`, `lib/features/species_id/domain/entities/scanned_ranges.dart`
- Test: `test/features/species_id/domain/video_scan_order_test.dart` (add cases), `test/features/species_id/domain/scanned_ranges_test.dart` (add cases)

**Interfaces:**
- Produces: `ScannedRanges intersection(ScannedRanges other)` and `int? nextChangeAfter(int ms)` (the first stretch start or end strictly after `ms`, or null).
- Produces: `VideoChunk clipToCoverage(VideoChunk chunk, {required ScannedRanges fish, required ScannedRanges? divers})`: ends the chunk at the first point after its start where `fish.covers` or `divers.covers` changes, so each kind is wholly scanned or wholly unscanned across it. With `divers` null it returns `chunk` unchanged.

- [ ] **Step 1: Failing tests.** `intersection of [0,10000) and [5000,20000) is [5000,10000)`; `nextChangeAfter(3000)` on `[0,5000),[8000,9000)` is 5000; `clipToCoverage` of chunk `[0,10000)` with fish `[0,4000)` and divers empty is `[0,4000)`; with fish `[0,10000)` and divers `[0,10000)` minus nothing is unchanged; with divers null unchanged.
- [ ] **Step 2:** Run both files by path. Expected: FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run. Expected: PASS.
- [ ] **Step 5:** Commit `feat(species-id): video chunks that are scanned or not for each kind`.

### Task 5: Diver tracks in the device cache (v30)

**Files:**
- Modify: `lib/core/database/local_cache_diver_tables.dart`, `lib/core/database/local_cache_database.dart`, `lib/core/services/storage/local_cache_sweep.dart`, `lib/features/species_id/data/repositories/diver_mark_repository.dart`
- Create: `lib/features/species_id/data/repositories/diver_track_repository.dart`
- Test: `test/features/species_id/data/diver_track_repository_test.dart`, `test/core/database/local_cache_migration_v30_diver_tracks_test.dart` (new, modelled on `local_cache_migration_v29_diver_checks_test.dart`), `test/core/services/storage/local_cache_sweep_test.dart` (add cases)

**Interfaces:**
- Produces tables: `diver_video_checks` (media_id PK, people_detector_id, tracker_version INTEGER, duration_ms INTEGER, scanned_ranges BLOB in the run's existing ranges encoding, checked_at INTEGER) and `diver_tracks` (id PK, media_id, start_ms, end_ms, score REAL, track_path BLOB via `encodeTrackPath`) with index on `diver_tracks(media_id)`. `kCreate...Sql` mirrors re-asserted in `beforeOpen`; schema version 30.
- Produces: `class DiverTrackRepository { Future<VideoDiverCheck?> checkFor(String mediaId); Future<List<DiverTrack>> tracksFor(String mediaId); Future<void> storeChunk(VideoDiverCheck check, {required List<DiverTrack> upsert, required List<String> deleteIds}); Future<void> clear(String mediaId); Stream<void> watchChanges(); }`. `storeChunk` writes in one transaction.
- Modifies: `DiverMarkRepository.deleteForMedia` also deletes both new tables' rows for those ids (the one removal path cleanup already calls). The sweep counts orphans of both new tables.

- [ ] **Step 1: Failing tests.** Repository: `storeChunk then reads back the check and tracks` (paths round-trip sample for sample); `storeChunk replaces and deletes by id`; `clear removes the video's rows only`; `deleteForMedia removes video diver rows`. Migration: a v29 database opens at v30 with both tables. Sweep: orphan rows of both tables are counted and removed.
- [ ] **Step 2:** Run the three files by path. Expected: FAIL.
- [ ] **Step 3:** Implement; run `dart run build_runner build --delete-conflicting-outputs` in the background (never `--build-filter`) and wait for "Built with build_runner".
- [ ] **Step 4:** Run. Expected: PASS.
- [ ] **Step 5:** Commit `feat(species-id): store video diver checks and tracks on the device`.

### Task 6: The scan finds divers

**Files:**
- Create: `lib/features/species_id/data/services/video_diver_tracking.dart`
- Modify: `lib/features/species_id/data/services/video_identification_scan.dart`, `lib/features/species_id/data/services/video_identification_scan_tracks.dart`
- Test: `test/features/species_id/data/video_identification_scan_divers_test.dart`

**Interfaces:**
- Consumes: Task 2 `detectVideo(animals:, people:)`, Task 3 entities and `VideoTracker(unsureMargin:)`, Task 4 `clipToCoverage`, Task 5 `DiverTrackRepository`.
- Produces: `class VideoDiverTracking { VideoDiverTracking({required DiverTrackRepository repository, required String mediaId, required String peopleDetectorId, required int sampleIntervalMs, VideoDiverCheck? resumeFrom, required List<DiverTrack> stored, required String Function() newId, required DateTime Function() now}); ScannedRanges get scanned; void startRun(int startMs); void feed(List<FrameDetections> frames, {required int to, required int duration}); Future<void> store(int from, int to, int duration); void restore(); void save(); Future<void> finish(); }`. It follows the fish scan's rules: tracks carried across consecutive chunks, joined to a stored track starting at a seam with an earlier stretch, and resumed at a run start for tracks ending up to `maxLostSamples` before it (only across scanned video).
- Produces: `VideoIdentificationScan(..., VideoDiverTracking? divers, bool fishWanted = true)`. Chunks are picked by `nextVideoChunk` over `fish.intersection(divers.scanned)` (fish alone when `divers` is null), then `clipToCoverage`. `animals = fishWanted && !fish.coversRange(chunk)`; `people = divers != null && !divers.scanned.coversRange(chunk)`. With `animals` false the chunk runs no `_feed`, no naming, and `_store` is not called. `progress` and "more remains" use the intersection. A `peopleFailure` leaves the chunk's diver stretch unstored; the fish part stores as today.

- [ ] **Step 1: Failing tests** (fake engine, in-memory repositories):
  - `a fresh video runs both detectors in one call per chunk` (each `videoCalls` entry has `animals: true, people: true`).
  - `divers only runs people and writes no fish` (complete fish run; calls have `animals: false`; `MediaIdentificationRepository` rows and run equal before and after; diver check complete).
  - `a partly scanned video runs each kind only where missing` (fish `[0,4000)` of 10000, no divers: first chunk `[0,4000)` people only, then `[4000, ...)` both).
  - `a people failure stores fish and leaves divers unscanned`.
  - `diver tracks continue across a chunk seam` (one diver across 0 to 14000 with chunk 10000 gives one stored track).
  - `diver tracks join a stretch scanned earlier`, `continue across a 3 s gap`, `end across a 4 s gap`.
  - `another logbook stores no divers` (generation changed mid-chunk).
  - `without divers the scan is unchanged` (`divers: null`: calls have `people: false`, results equal today's for the same input).
- [ ] **Step 2:** Run the file by path. Expected: FAIL.
- [ ] **Step 3:** Implement. Keep `video_identification_scan.dart` under 800 lines; diver logic lives in `video_diver_tracking.dart`.
- [ ] **Step 4:** Run the new file and `video_identification_scan_test.dart` by path. Expected: PASS.
- [ ] **Step 5:** Commit `feat(species-id): the video scan finds and follows divers`.

### Task 7: The service runs diver work on videos and in runs

**Files:**
- Create: `lib/features/species_id/data/services/media_identification_video_divers.dart` (part of the service)
- Modify: `lib/features/species_id/data/services/media_identification_service.dart`, `lib/features/species_id/data/services/media_identification_video.dart`, `lib/features/species_id/data/services/media_identification_divers.dart`, `lib/features/species_id/data/services/media_identification_readiness.dart`
- Test: `test/features/species_id/data/media_identification_service_video_divers_test.dart` (fixtures from `media_identification_service_fixtures.dart`)

**Interfaces:**
- Consumes: Task 6 scan, Task 5 repository, `needsVideoDiverScan`, `needsDiverCheck`.
- Produces: in `_refreshVideo`, when the fish action is `none` and `needsVideoDiverScan` is true, a divers-only scan (`fishWanted: false`, `divers` from the stored check and tracks). A fish `resume` or `rescan` passes `divers` too, so one pass covers both. `job.fresh` calls `DiverTrackRepository.clear` before scanning. A new id or tracker version clears the video's diver rows first.
- Produces: `_checkDivers` no longer skips `job.fromRun` (still skips `job.carryOn`).
- Produces: `extension Readiness`: `Future<Set<String>> diversNeeded(List<MediaItem> items, {required LoadedPack pack})`: the photo and video ids that need diver finding (empty when `_peopleDetectorId(pack)` is null).

- [ ] **Step 1: Failing tests.**
  - `a current video with no diver check gets a divers-only scan`.
  - `divers-only leaves another device's run untouched` (run `analysedBy` another device: no fish call, run unchanged, diver check stored).
  - `Analyse again clears and finds divers again`.
  - `a run job checks a current photo for divers` (job `fromRun`, photo fish current, no check: `detectPeople` called once).
  - `deleted during a divers-only scan leaves no rows` (media removed mid-scan: diver rows deleted).
  - `diversNeeded lists photos and videos needing divers` and `diversNeeded is empty without a detector`.
- [ ] **Step 2:** Run by path. Expected: FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run by path. Expected: PASS.
- [ ] **Step 5:** Commit `feat(species-id): find divers on videos whose fish are current, and in runs`.

### Task 8: Measurement on the maintainer's iPhone (gate)

- [ ] **Step 1:** If the debug log's `pass 1` entry (`MemoryReadout.recordLater`) carries no elapsed time, add the chunk's elapsed milliseconds to it in debug mode only, with a test in `test/features/species_id/data/memory_readout_test.dart`; commit `chore(species-id): log pass 1 time in debug`.
- [ ] **Step 2:** Ask the maintainer to run a debug build on their iPhone, play one 4K clip with divers twice (once with `--dart-define=DIVER_DETECTION=false`, once without) and two buddy clips with divers side by side and crossing, and paste the `pass 1` lines. Record per-chunk times in the ledger.
- [ ] **Step 3:** Decide: if divers add more than 25% to pass 1, do Task 9; otherwise record `Ruling: divers sampled at 250 ms` and skip Task 9. Tune `diverUnsureMargin` from the buddy clips (a side-by-side buddy should stay one track; a crossing should split); change the constant and its Task 3 tests if needed, commit `fix(species-id): tune the diver unsure margin from measured clips`.

### Task 9 (only if Task 8 says so): Divers on every second sample

**Files:** `vision_engine.dart`, both engines, `VideoScanner.swift`, `video_diver_tracking.dart`, `video_diver_rules.dart`; tests in the Task 2 and Task 6 files.

**Interfaces:**
- Produces: `detectVideo(..., int peopleEvery = 1)`: people run on every `peopleEvery`-th sampled frame of the chunk; frames between carry `people: null` with no failure. `const int diverSampleEvery = 2;`. The diver tracker's `maxGapSamples` and `maxLostSamples` are divided by 2 (rounded up), and the diver scan feeds only frames whose `people` is non-null.
- [ ] Steps as Task 2: failing tests `people on every second frame` (channel arg and ONNX), `a 3 s gap at 500 ms still continues`, run, implement, run, commit `feat(species-id): find divers on every second sampled frame`.

### Task 10: Names and dismissals on tracks

**Files:**
- Modify: `lib/features/species_id/domain/services/video_diver_rules.dart`, `lib/features/species_id/domain/services/track_labels.dart`
- Test: `test/features/species_id/domain/video_diver_rules_test.dart` (add), `test/features/species_id/domain/track_labels_test.dart` (add)

**Interfaces:**
- Produces in `track_labels.dart`: `IdentificationBox? pathBoxAt(List<TrackSample> path, int ms, {int maxGapMs = labelMaxGapMs})` and `IdentificationBox? smoothedPathBoxAt(List<TrackSample> path, int ms, {int radiusMs = labelSmoothingMs, int maxGapMs = labelMaxGapMs})`; `boxAt` and `smoothedBoxAt` delegate to them (behaviour unchanged).
- Produces in `video_diver_rules.dart`: `Map<String, List<MediaPersonTag>> tagsNamingTracks(List<DiverTrack> tracks, List<MediaPersonTag> tags)` (a tag with a box and a moment names the one track it covers at `pathBoxAt(track.path, moment)` by slice 3's cover rule, the most overlapping by IoU); `MediaPersonTag? nameAt(List<MediaPersonTag> trackTags, int ms)` (nearest moment, earlier on a tie); `Set<String> dismissedTracks(List<DiverTrack> tracks, List<DiverDismissal> dismissals)` (a dismissal with a moment hides the track whose box there has IoU >= `diverMatchOverlap`).
- [ ] **Step 1: Failing tests.** `a tag names the track it covers at its moment`; `tag on another diver names nothing`; `a tag between samples uses the interpolated box`; `a tag outside a track's time names nothing`; `two tags on one track show the nearer in time`; `a dismissal hides its track` with 0.5 hidden and 0.49 not; `a later piece is not hidden`; `pathBoxAt equals boxAt on the same path`.
- [ ] **Step 2:** Run by path. Expected: FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run. Expected: PASS.
- [ ] **Step 5:** Commit `feat(species-id): name and dismiss diver tracks at a moment`.

### Task 11: The dismissal's moment syncs

**Files:**
- Modify: `lib/core/database/tables/media_diver_dismissal_tables.dart`, `lib/core/database/database.dart` (`currentSchemaVersion`), `lib/core/database/migrations/ladder/rungs_v454_onward.dart`, `lib/core/database/migrations/helpers/media_diver_dismissal_migrations.dart`, `lib/core/database/migrations/before_open_table_backstops.dart`, `lib/features/media/domain/entities/diver_dismissal.dart`, `lib/features/media/data/repositories/media_diver_dismissal_repository.dart`, every other file that lists the table's columns (from `grep -rln mediaDiverDismissals lib`, which today returns 17 files), and the generated column notes (`dart run tool/generate_sql_column_notes.dart`).
- Test: `test/features/media/data/repositories/media_diver_dismissal_repository_test.dart` (add), `test/core/services/sync/sync_serializer_round_trip_test.dart` (add), the migration test that covers v462 (add the new rung).

**Interfaces:**
- Produces: nullable `IntColumn get videoPositionMs` on the table; `DiverDismissal.videoPosition` (`Duration?`) with `copyWith`; `MediaDiverDismissalRepository.add(..., Duration? videoPosition)`.
- [ ] **Step 1:** Check main and open PRs for the next free logbook schema number; record it as a ledger ruling.
- [ ] **Step 2: Failing tests.** `a video dismissal keeps its moment` (repository round trip); `the serializer round-trips videoPositionMs`; `a photo dismissal has no moment`; the database at the previous version upgrades with the column present.
- [ ] **Step 3:** Run by path. Expected: FAIL.
- [ ] **Step 4:** Implement (rung, backstop, entity, repository, every column list); run build_runner in the background; regenerate column notes.
- [ ] **Step 5:** Run by path. Expected: PASS.
- [ ] **Step 6:** Commit `feat(media): a video dismissal keeps its moment`.

### Task 12: Divers on the video

**Files:**
- Create: `lib/features/species_id/presentation/widgets/video_diver_layer.dart`, `lib/features/species_id/presentation/providers/video_diver_providers.dart`
- Modify: `lib/features/media/presentation/pages/media_viewer_video_item.dart`, `lib/features/media/presentation/widgets/people_tags/video_people_layer.dart`, `lib/features/media/presentation/widgets/people_tags/face_box_layer.dart`, `lib/features/media/presentation/widgets/people_tags/people_tag_viewer_mixin.dart`, `lib/features/species_id/presentation/widgets/video_identification_layer.dart`, the photo sitting's held dismissals (wherever `_holdDismissal` writes, to carry the moment)
- Test: `test/features/species_id/presentation/video_diver_layer_test.dart`, `test/features/media/presentation/widgets/people_tags/face_box_layer_test.dart` (add)

**Interfaces:**
- Consumes: Task 5 repository, Task 10 rules, Task 11 dismissal moment.
- Produces: `videoDiverTracksProvider` (`FutureProvider.autoDispose.family<List<DiverTrack>, String>`, refreshed by `watchChanges`) and `videoDiverLabelsAt(...)` giving, for a playhead ms, each visible track's smoothed box and its name (or null for a dot); dismissed tracks left out; empty with no people detector.
- Produces: `VideoDiverLayer({required ValueListenable<VideoPlayerValue> playback, required MediaItem item, EditSession<PhotoRecord>? sitting, required bool editable, double bottomInset = 0, required void Function(DiverTrack track, IdentificationBox box, Duration at) onTapDot, required Future<void> Function() pause})`. Shown with labels shown and tag mode off, playing and paused. A dot tap while playing awaits `pause()` first, then calls `onTapDot` with the box at the paused position.
- Produces: `FaceBoxLayer(..., Set<String> hiddenTagIds = const {})` (replacing the single `hiddenTagId`), fed the ids of tags that name a track so a named diver shows once; `nameDiverMark(MediaItem item, FaceBox box, {Duration? at})` holds the tag at `at` and a dismissal with `at`.
- Produces: `VideoIdentificationLayer` hides an unnamed fish dot whose box at that moment has IoU >= 0.5 with a shown diver track's box (`fishDotHiddenBy`).
- [ ] **Step 1: Failing widget tests.** `dots and names follow while playing` (pump positions 1000 and 2000: the dot moves with the path); `a named track shows its name and hides its tag's frozen box`; `tapping a dot while playing pauses and opens the picker`; `a dismissed track shows nothing`; `no detector shows no dots`; `an unnamed fish dot under a diver is hidden`; light and dark, phone and desktop widths render without overflow.
- [ ] **Step 2:** Run both files by path. Expected: FAIL.
- [ ] **Step 3:** Implement, following `PhotoDiverLayer` for dots (`TrackDot(icon: Icons.person)`, `LabelTap`, semantics labels `media_species_unnamedDiver` / `...Locked`) and people tag drawing for names.
- [ ] **Step 4:** Run. Expected: PASS.
- [ ] **Step 5:** Commit `feat(species-id): diver dots and names follow divers in video`.

### Task 13: Both Find species runs find divers

**Files:**
- Modify: `lib/features/species_id/data/services/species_batch_planner.dart`, `lib/features/species_id/domain/entities/species_batch.dart`, `lib/features/species_id/presentation/providers/species_batch_providers.dart`, `lib/features/species_id/presentation/providers/dive_species_run_providers.dart`, `lib/features/species_id/presentation/providers/species_review_providers.dart`, `lib/features/species_id/presentation/widgets/species_batch_confirm_dialog.dart`, `lib/features/species_id/presentation/widgets/dive_find_species_panel.dart`, Home's hint caller of `plan(...)`, all 25 `lib/l10n/arb/app_*.arb`
- Test: `test/features/species_id/data/species_batch_planner_test.dart` (add), `test/features/species_id/presentation/species_batch_confirm_dialog_test.dart` (new), `test/features/species_id/presentation/dive_find_species_panel_test.dart` (add)

**Interfaces:**
- Consumes: Task 7 `diversNeeded`.
- Produces: planner constructor arg `Future<Set<String>> Function(List<MediaItem> items)? diversNeeded` and `plan(..., bool withDivers = true)`. An item fish-current and in `diversNeeded` counts in `toLookAt` and in `PlannedDive.diversOnly`; `SpeciesBatchPlan.diversOnly` sums them; not-on-device counting includes them. Home's hint passes `withDivers: false`.
- Produces: runs' `upToDate` (both providers) is the fish set minus `diversNeeded`, so a divers-only item is asked and downloaded (and discarded) like any other.
- Produces: `diveDiversNeededProvider(diveId)` (`bool`); the panel shows "Find species" (not "Check again") when it is true, even if `diveSpeciesCheckedProvider` is true. `diveSpeciesCheckedProvider` itself stays fish-only.
- Ruling: the dive panel shows no counts dialog today, so it gets no divers line; its button offering Find is how a dive shows divers are left.
- Produces string `speciesBatch_diversOnly`: `"{count, plural, =1{1 of them is only checked for divers.} other{{count} of them are only checked for divers.}}"`, shown under the count line when `diversOnly > 0`.
- [ ] **Step 1: Failing tests.** Planner: `counts divers-only items`; `planner counts no divers without a detector`; `Home's hint counts no divers`. Dialog: `shows the divers line` with 310 and `no divers line at 0`. Panel: `offers Find when only divers are missing`.
- [ ] **Step 2:** Run by path. Expected: FAIL.
- [ ] **Step 3:** Implement; add the string to all 25 ARBs (translated), regenerate l10n.
- [ ] **Step 4:** Run by path. Expected: PASS.
- [ ] **Step 5:** Commit `feat(species-id): Find species finds divers too`.

### Task 14: Whole-branch checks

- [ ] `dart format .`, `flutter analyze` (whole repo) clean.
- [ ] Every test file touched by Tasks 1 to 13 run by path once more; all pass.
- [ ] Commit any formatting change as `chore: format`.
