# Resumable Media Analysis Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task (inline, in this session). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A video scan the viewer started carries on in the background after the diver leaves it, and unfinished scans carry on after the next launch.

**Architecture:** `MediaIdentificationService` gains a third queue, the carry-on lane, served after viewer requests and before Find species run items. A viewer video job that stops because the diver left becomes a carry-on job that reads the video through an on-device-only resolver. At launch (and on a logbook switch) a sweep queues the unfinished video runs this device stored since a cutoff written on first launch of this version.

**Tech Stack:** Flutter, Riverpod, Drift, shared_preferences, flutter_test.

**Spec:** `docs/design/specs/2026-12-04-resumable-media-analysis-design.md`

## Global Constraints

- Issue #5334, release v1.8.8. Commits `feat(species-id): ...` / `test(species-id): ...`.
- A carried-on scan never starts a download: only a local file, a Photos original held here, or a copy already cached.
- Viewer requests always come first; the carry-on lane comes before Find species run items.
- Only runs made on this device (`MediaIdentificationRun.madeOn`) are carried on.
- Only runs whose `analysedAt` is at or after the on-device cutoff are swept at launch.
- No new screens, settings, l10n strings or schema changes.
- Every new or changed file stays under 800 lines; `media_identification_service.dart` is already 876, so new service code goes in a new part file, not that file.
- Run only the test files you add or change, by path. Never a folder.
- `dart format .` and `flutter analyze` before each commit.

## Review Focus

1. **Diver leaves, comes back before the carry-on starts.** Expect one scan, run as the viewer's (following the playhead), not a second queued carry-on. Test in Task 2.
2. **Logbook switched while carry-ons wait.** Expect them dropped by the generation check, and the new logbook's sweep queued. Test in Task 2 (generation) and Task 4 (sweep per generation).
3. **Media deleted while queued as carry-on.** Expect `settle` to drop it like any queued job. Test in Task 2.
4. **The pack is changed or removed mid-carry-on.** Expect `changePack` to pause the lane and the job to go back at the head of the carry-on lane. Test in Task 2.
5. **Identify on opening turned off.** Expect a carry-on that already started to finish, and nothing new to start. Test in Task 2.

---

### Task 1: Repository query for unfinished video runs

**Files:**
- Modify: `lib/features/species_id/data/repositories/media_identification_repository.dart` (add one method near `runsFor`)
- Test: `test/features/species_id/data/media_identification_repository_unfinished_test.dart` (new)

**Interfaces:**
- Produces: `Future<List<String>> unfinishedVideoMediaIds({required String? deviceId, required DateTime since})`. Returns media ids, oldest `analysedAt` first.

- [ ] **Step 1: Write failing tests.** Seed runs with `storeRun` (follow `media_identification_repository_test.dart` setup). Cases and expected inclusion:
  - video run (`detectorId: videoRunDetectorId('d1')`), `videoDurationMs: 60000`, ranges `0..20000`, `analysedBy: 'dev-a'`, `analysedAt` after `since`: **included**
  - same, but ranges `0..60000` (complete): excluded
  - same, but `videoDurationMs: null`, ranges empty: **included**
  - same, but `analysedBy: 'dev-b'`: excluded
  - same, but `analysedBy: null`: **included** (`madeOn` treats null as here)
  - same, but `analysedAt` before `since`: excluded
  - photo run (`detectorId: 'd1'`, no `#tracker`): excluded
  - ordering: two included runs come back oldest `analysedAt` first
  - `deviceId: null`: only runs with `analysedBy IS NULL` are included
- [ ] **Step 2: Run them to see them fail.** `flutter test test/features/species_id/data/media_identification_repository_unfinished_test.dart` (FAIL: method not defined)
- [ ] **Step 3: Implement.** SQL filter on `detector_id LIKE '%#tracker%'`, `analysed_at >= since` (same unit `_time` reads: check `media_identification_rows.dart`), and `analysed_by IS NULL OR analysed_by = deviceId`, ordered by `analysed_at`. Then map with `_runFromRow` and keep `!run.scanComplete` in Dart.
- [ ] **Step 4: Run the tests (PASS), format, analyze, commit** `feat(species-id): find unfinished video scans made on this device`.

### Task 2: The carry-on lane in the service

**Files:**
- Create: `lib/features/species_id/data/services/media_identification_carry_on.dart` (`part of 'media_identification_service.dart'`, extension `CarryOnLane`)
- Modify: `lib/features/species_id/data/services/media_identification_service.dart` (constructor param, `_carryOnWaiting` field, `request`, `cancelPending`, `isBusy`, `settleAll`, `dispose`, `_process` gate; keep the additions small)
- Modify: `lib/features/species_id/data/services/media_identification_queue.dart` (`_pump` pick order and hand-off)
- Modify: `lib/features/species_id/data/services/media_identification_run_lane.dart` (`_Job.carryOn`, `_Job.started`)
- Modify: `lib/features/species_id/data/services/media_identification_video.dart` (`_otherWaiting` unchanged; resolver choice; carry-on outcome handling hook)
- Test: `test/features/species_id/data/media_identification_service_carry_on_test.dart` (new; set up like `media_identification_service_revive_test.dart`, with `FakeEngine.videoGate` to hold a chunk)

**Interfaces:**
- Produces:
  - constructor param `Future<VideoFileReader?> Function(MediaItem item)? resolveStoredVideo`. Null means no carry-on at all, and every existing caller and test keeps today's behaviour. The Identify session (`scratch_scope.dart`) passes none.
  - `void carryOn(Iterable<MediaItem> items)`: queues carry-on jobs at the tail of the carry-on lane, skipping items already busy. Used by Task 4.
  - `_Job.carryOn` (bool) and `_Job.started` (set in `_pump` when a job is taken).
- Rules:
  - Pick order in `_pump`: `_waiting` (newest first), then `_carryOnWaiting` (oldest first), then `_runWaiting` (oldest first).
  - **Hand-off.** When `_process` ends for a viewer video job (`!fromRun && !carryOn`) with `stopSeen && cancelled && outcome == done`, and `resolveStoredVideo != null`, complete the viewer's `done` and queue a carry-on job for the same item, location and generation at the **head** of the carry-on lane. `cancelPending` on a waiting viewer video job with `started == true` (put back earlier) does the same instead of dropping it. A job never started is dropped as today.
  - A carry-on job resolves through `resolveStoredVideo`, is gated by `_runEnabled()` (not `_enabled()`), is never cancelled by `cancelPending`, and settles through `_onItemSettled` like a viewer job.
  - A carry-on job stops between chunks (put back at the head of the carry-on lane) when a viewer request waits, using the existing `_otherWaiting` / `keepGoing` path.
  - `request(item)` for an item queued in `_carryOnWaiting` removes it there and queues the viewer job. For a running carry-on of the same item, it joins it (returns its `done`), as it joins any running job.
  - `isBusy`, `settle`, `settleAll` and `dispose` cover `_carryOnWaiting`.

- [ ] **Step 1: Write failing tests** (each: one video `v1`, a fish as in the revive test, `resolveStoredVideo` reading `/stored/<id>.mp4` and recording calls):
  - `leaving a video mid-scan carries the scan on to the end`: request, wait for detect call 1, `cancelPending('v1')` returns true, release gate; `waitUntil(!isBusy('v1'))`; run `scanComplete` is true; `resolveStoredVideo` was called for `v1`.
  - `without a stored-video resolver, leaving stops the scan as before`: run not complete, `isBusy` false.
  - `a video with no copy on this device stays unfinished`: resolver returns null; run not complete; `isBusy` false.
  - `a request never started is dropped on leaving`: request `v1` and `v2` while `v2` runs gated; cancel `v1`; nothing queued for `v1`, no run for `v1`.
  - `a viewer request comes before a carry-on`: carry on `v1`; request photo `p1`; `p1` analysed before `v1` scan completes (check order of `engine` calls).
  - `coming back to a queued carry-on runs it as the viewer's scan, once`: one run row, one complete scan, `resolveStoredVideo` not called after the viewer request.
  - `a Find species item waits behind a carry-on`: `requestFromRun(v2)` queued while carry-on `v1` waits; `v1` completes before `v2` starts.
  - `identify on opening off still finishes a started scan`: `enabled: false`, `runEnabled: true`, request with `byHand: true`, leave; scan completes.
  - `another logbook drops queued carry-ons`: generation moves while carried-on `v1` waits; no further engine calls for `v1`.
  - `settle drops a queued carry-on`: `settle(['v1'])` completes and `isBusy('v1')` is false.
  - `a pack change puts a running carry-on back and it carries on after`: `changePack` mid-scan; scan completes after.
- [ ] **Step 2: Run them to see them fail.** `flutter test test/features/species_id/data/media_identification_service_carry_on_test.dart`
- [ ] **Step 3: Implement per the rules above.**
- [ ] **Step 4: Run the new test file plus the existing service files that exercise leaving and the run lane, by path:** `media_identification_service_revive_test.dart`, `media_identification_service_video_test.dart`, `media_identification_service_run_lane_test.dart`, `media_identification_service_test.dart` (all PASS, unchanged).
- [ ] **Step 5: Format, analyze, commit** `feat(species-id): carry a left video's scan on in the background`.

### Task 3: Holding back, the background, heat, and Find species joining

**Files:**
- Create: `lib/features/species_id/data/services/background_holds.dart`
- Modify: `media_identification_carry_on.dart`, `media_identification_service.dart` (constructor param), `media_identification_run_lane.dart` (`requestFromRun`, `cancelRun`)
- Test: `test/features/species_id/data/background_holds_test.dart` (new), and add cases to `media_identification_service_carry_on_test.dart`

**Interfaces:**
- Produces:
  - `class BackgroundHolds extends ChangeNotifier { void Function() hold(); bool get held; }`. Each `hold()` returns a release that is safe to call twice; `held` is true while any hold is open; it notifies when `held` changes.
  - service constructor param `BackgroundHolds? holds`. The service listens and pumps when released, and removes its listener in `dispose`.
  - `void appResumed()`: the app is in the foreground again.
- Rules:
  - While `holds.held`: `_pump` skips the carry-on lane (Find species items are still served), and a running carry-on stops between batches and goes back to the head.
  - A carry-on ending with `notForeground`: put back at the head; the lane waits until `appResumed()`.
  - A carry-on ending with `tooHot`: put back; no carry-on runs again for the life of this service. Find species items are still served.
  - A carry-on ending `failed` or `unreadable`: dropped for this session.
  - `liveNaming()` takes a hold while `_liveHolds > 0` and releases it in `releaseLiveNaming()`.
  - `requestFromRun` for an item queued as a carry-on removes the carry-on and queues the run's job with `wasCarriedOn = true`. `cancelRun` of such a job, queued or running, queues a carry-on for it again (at the head). A run asking for a running carry-on joins it; if that ends `unreadable`, the run queues its own job.

- [ ] **Step 1: Write failing tests.**
  - `background_holds_test.dart`: `held` false at first; true after `hold()`; false after release; a double release does not underflow (two holds, release one twice: still held); notifies only on change.
  - carry-on cases: `a hold keeps the carry-on from starting and it starts on release`; `a hold mid-scan stops it after the batch and it carries on after release`; `in the background the carry-on waits for appResumed` (engine throws `VisionEngineException(code: notForeground)` once); `too hot stops carry-ons for the session but a Find species item still runs`; `a Find species run takes over a queued carry-on and cancelling it hands it back`; `live naming holds the carry-on lane`.
- [ ] **Step 2: Run them to see them fail.**
- [ ] **Step 3: Implement per the rules above.**
- [ ] **Step 4: Run both test files (PASS), plus `media_identification_service_live_test.dart` and `media_identification_service_run_lane_test.dart`.**
- [ ] **Step 5: Format, analyze, commit** `feat(species-id): hold background scans for playback, the camera and heat`.

### Task 4: The launch sweep and its cutoff

**Files:**
- Create: `lib/features/species_id/data/services/unfinished_scan_sweep.dart`
- Test: `test/features/species_id/data/unfinished_scan_sweep_test.dart` (new)

**Interfaces:**
- Consumes: Task 1 `unfinishedVideoMediaIds`, Task 2 `carryOn`.
- Produces:
  - `const carryOnCutoffKey = 'species_id_carry_on_cutoff_ms';`
  - `Future<DateTime> carryOnCutoff(SharedPreferences prefs, DateTime Function() now)`: reads the key; when absent, writes `now().toUtc()` in ms and returns it. Never rewrites an existing value.
  - `Future<int> resumeUnfinishedScans({required Future<bool> Function() available, required Future<String?> Function() deviceId, required Future<DateTime> Function() cutoff, required Future<List<String>> Function({required String? deviceId, required DateTime since}) unfinished, required Future<List<MediaItem>> Function(List<String> ids) mediaByIds, required void Function(Iterable<MediaItem> items) carryOn})`: returns how many it queued; 0 without calling anything else when `available()` is false. Keeps the `unfinished` order (ids missing from `mediaByIds` are skipped).

- [ ] **Step 1: Write failing tests.** `cutoff written once`: first call with an empty `SharedPreferences.setMockInitialValues({})` stores `now`, second call with a later `now` returns the first value. `first launch after the upgrade queues nothing older`: the `unfinished` fake receives `since` equal to the cutoff. `queues in the order found, skipping deleted media`. `does nothing when not available`.
- [ ] **Step 2: Run to see them fail.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run (PASS), format, analyze, commit** `feat(species-id): carry unfinished scans on after a restart`.

### Task 5: Wiring: resolver, holds, lifecycle and launch

**Files:**
- Modify: `lib/features/species_id/presentation/providers/species_id_providers.dart` (service provider: `resolveStoredVideo`, `holds`, lifecycle listener; new `backgroundHoldsProvider`, `unfinishedScanResumerProvider`)
- Modify: `lib/features/species_id/presentation/widgets/video_playhead_reporter.dart` (hold while playing)
- Modify: `lib/features/species_id/presentation/scratch/scratch_scope.dart` (the Identify session holds while its service lives)
- Modify: `lib/app.dart` (call the resumer after the first frame, next to `_speciesBatchNotices.resume()`, and on each `DatabaseService.instance.generationChanges` event; cancel the subscription in `dispose`)
- Modify: `lib/features/species_id/presentation/widgets/identification_trigger.dart` (doc comment only: leaving no longer stops the scan, it carries on in the background)
- Test: `test/features/species_id/presentation/stored_video_reader_test.dart` (new), and `video_playhead_reporter` widget test (add to the existing file if there is one, else new `test/features/species_id/presentation/video_playhead_reporter_hold_test.dart`)

**Interfaces:**
- Produces:
  - `final backgroundHoldsProvider = Provider<BackgroundHolds>(...)` (disposed with `ref.onDispose`); the scratch override of the service reads the same provider, so the app's service sees the session's hold.
  - `Future<VideoFileReader?> storedVideoReaderOf(MediaItem item, {required Future<bool> Function(MediaItem) onDevice, required Future<VideoFileReader?> Function(MediaItem) open})` (in `dive_species_run_providers.dart` next to `runVideoFileOf`): returns `open(item)` only when `onDevice(item)` is true, else null. Wired with `isOnDevice(item, libraryOriginalHere: ..., cachedHere: ...)` and `runVideoFileOf`.
  - `final unfinishedScanResumerProvider = Provider<Future<int> Function()>(...)`: wires Task 4 with `available` = `marineLifeIdEnabled && visionVideoRuns(defaultTargetPlatform) && installed pack != null`, `deviceId` = `syncDeviceIdOrNull`, prefs from the app's shared preferences provider, `mediaByIds` = `MediaRepository.getMediaByIds`, `carryOn` = the service's `carryOn`.
  - The service provider adds an `AppLifecycleListener(onResume: service.appResumed)` disposed with the service.

- [ ] **Step 1: Write failing tests.** `storedVideoReaderOf`: not on device returns null and `open` is never called; on device returns the reader from `open`. Playhead reporter: pumping a fake playback that turns `isPlaying` true makes `holds.held` true; pausing or disposing the widget makes it false.
- [ ] **Step 2: Run to see them fail.**
- [ ] **Step 3: Implement the wiring.**
- [ ] **Step 4: Run the new test files plus `identification_trigger` and `video_playhead_reporter` tests that exist, by path (PASS). `flutter analyze` clean.**
- [ ] **Step 5: Format, commit** `feat(species-id): wire background scans into the app`.

### Task 6: Developer doc

**Files:**
- Modify: `docs/developer/species-identification.md` (the queue section): the three lanes and their order, the hand-off on leaving, the on-device-only resolver, the holds, and the launch sweep with its cutoff.

- [ ] **Step 1: Write the section, commit** `docs(species-id): describe the carry-on lane`.

## Notes for the builder

- The spec says a video with pending tracks also qualifies. `decideVideoRefresh` only resumes a run that is not `scanComplete`, and pending tracks only remain on a scan that stopped part-way (so it is incomplete anyway). Task 1 therefore keys on `!scanComplete` alone.
- A Find species run's scan that is running is not preempted by a carry-on waiting; the order applies when the next job is picked.
