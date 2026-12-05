# Species Pill Fade Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task (inline, never subagents). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Species labels over a playing video, and in exported videos, fade in and out over 150 ms at each real appearance and disappearance instead of blipping.

**Architecture:** One pure rule in the species-id domain gives each label an opacity from how close the playhead is to the edges of its track's unbroken stretch. The viewer and the export preview draw that opacity with `Opacity`. The export keeps the native compositors untouched: each run's fade windows are cut into short slices, each drawn with a sprite pre-rendered at a fixed opacity step.

**Tech Stack:** Flutter/Dart, flutter_test, the `submersion_transcoder` overlay timeline (unchanged).

**Spec:** `docs/design/specs/2026-12-05-species-pill-fade-design.md` (issue #5375)

## Global Constraints

- Fade length: `labelFadeMs = 150`, in video time, never wall-clock.
- Opacity at `ms` = `clamp(min(ms - start, end - ms) / 150, 0, 1)`, where `start`/`end` are the first and last sample of the unbroken stretch (gaps up to `labelMaxGapMs` bridge; a longer gap breaks it).
- The fade stays inside the track: a pill reaches 0 on the stretch's last sample.
- No native changes under `packages/submersion_transcoder/`.
- Photos: opacity is always 1.
- UI colours, spacing and type come from the existing widgets (`TrackPill`, `TrackDot`, `TrackLine`); add no literals.

## Review Focus

1. A gap the labels already bridge (up to `labelMaxGapMs`) must not dip the opacity mid-track: Task 1 test.
2. A stretch shorter than 300 ms peaks below 1 at its middle and never exceeds it: Task 1 test.
3. An export run split because the pill flipped sides keeps full strength at the split: Task 3 test.
4. A fish in view from the video's first frame fades in from 0 ms in the export, as the viewer draws it (an export always covers the whole video, so no clip starts mid-stretch): Task 3 test.
5. Paused exactly on a stretch's first sample, no invisible but tappable pill: a label at opacity 0 is not emitted (Task 1 test).

---

### Task 1: The fade rule in the domain

**Files:**
- Modify: `lib/features/species_id/domain/services/track_labels.dart`
- Test: `test/features/species_id/domain/track_labels_fade_test.dart` (new)

**Interfaces:**
- Produces:
  - `const int labelFadeMs = 150;`
  - `({int startMs, int endMs})? visibleStretchAt(MediaIdentification track, int ms, {int maxGapMs = labelMaxGapMs})`: the unbroken stretch of `track.path` holding `ms`; null when `ms` is outside the path or inside a gap longer than `maxGapMs`.
  - `double fadeOpacity(int ms, int startMs, int endMs, {int fadeMs = labelFadeMs})`: the formula above.
  - `TrackLabel.opacity` (`double`, default `1`), in `props` and `copyWith`.
  - `labelsAt` sets `opacity` from the stretch around `ms` and drops a label whose opacity is 0. `photoLabels` leaves it at 1.

- [ ] **Step 1: Write the failing tests** in `track_labels_fade_test.dart`, using `track()` from `test/features/species_id/data/identification_fixtures.dart` (samples every 250 ms):
  - `fadeOpacity(1000, 1000, 2000) == 0`, `fadeOpacity(1075, 1000, 2000) closeTo 0.5`, `fadeOpacity(1150, 1000, 2000) == 1`, `fadeOpacity(1500, 1000, 2000) == 1`, `fadeOpacity(1925, 1000, 2000) closeTo 0.5`, `fadeOpacity(2000, 1000, 2000) == 0`, `fadeOpacity(900, 1000, 2000) == 0`.
  - `visibleStretchAt(track('a', startMs: 1000, endMs: 2000), 1500) == (startMs: 1000, endMs: 2000)`; null at 999 and 2001.
  - Bridged gap: a track 0 to 4000 without the samples at 1750 and 2000 (a 750 ms step, within `labelMaxGapMs`) has one stretch `(0, 4000)` at 1800; `labelsAt` opacity at 1800 is 1.
  - Long gap: without the samples 1500 to 2500 (a 1250 ms step) the stretch at 1000 is `(0, 1250)` and at 3000 is `(2750, 4000)`; null at 2000.
  - Short stretch: `track('s', startMs: 1000, endMs: 1250)` gives opacity `closeTo(125 / 150)` at 1125, the peak, and no value above it from 1000 to 1250.
  - `labelsAt([track('a')], 1075, playing: true).single.opacity closeTo 0.5`; `labelsAt([track('a')], 1000, playing: false)` is empty (opacity 0 is dropped).
  - `photoLabels` of a still detection: `opacity == 1`.

- [ ] **Step 2: Run to verify they fail**

Run: `flutter test test/features/species_id/domain/track_labels_fade_test.dart`
Expected: compile errors for `labelFadeMs`, `visibleStretchAt`, `fadeOpacity`, `opacity`.

- [ ] **Step 3: Implement** in `track_labels.dart`. `visibleStretchAt` finds the sample with the existing `_lastAtOrBefore`, then walks out each way while the step is at most `maxGapMs`. In `labelsAt`, compute the stretch only for a label that is kept (after `labelKind` and `smoothedBoxAt` are non-null); `_label` gains an `opacity` argument. Keep the file under 800 lines.

- [ ] **Step 4: Run to verify they pass**, along with the existing label tests:

Run: `flutter test test/features/species_id/domain/track_labels_fade_test.dart test/features/species_id/domain/track_labels_test.dart test/features/species_id/domain/track_labels_smoothing_test.dart test/features/species_id/domain/track_labels_mode_test.dart test/features/species_id/domain/track_labels_unconfirmed_test.dart`
Expected: all pass.

- [ ] **Step 5: Commit** `feat(species-id): fade a track label in and out at its stretch's ends`

### Task 2: The viewer and the export preview draw the opacity

**Files:**
- Modify: `lib/features/species_id/presentation/widgets/identification_labels.dart` (`_parts`)
- Modify: `lib/features/media/presentation/export/overlay_export_preview.dart` (`_species`)
- Test: `test/features/species_id/presentation/video_identification_layer_test.dart`, `test/features/media/presentation/export/overlay_export_preview_test.dart`

**Interfaces:**
- Consumes: `TrackLabel.opacity` (Task 1).

- [ ] **Step 1: Write the failing tests.**
  - Viewer: with the existing harness, a playing video at 1075 ms over `track('a')` (stretch 1000 to 2000) has the pill keyed `video_label_pill_a` under an `Opacity` whose `opacity` is `closeTo(0.5, 0.01)`, and the line and dot under the same value. At 1500 ms there is no `Opacity` below 1 above the pill.
  - Export preview: at `positionMs: 1075` the preview's pill sits under an `Opacity` `closeTo(0.5, 0.01)`.

- [ ] **Step 2: Run to verify they fail**

Run: `flutter test test/features/species_id/presentation/video_identification_layer_test.dart test/features/media/presentation/export/overlay_export_preview_test.dart`
Expected: the new tests fail (no `Opacity` found).

- [ ] **Step 3: Implement.** Wrap each of a label's parts (line, dot, pill, or the lone dot) in `Opacity(opacity: label.opacity, ...)` only when it is below 1, so full-strength labels build as before. In the preview, the `(TrackLabel, LabelKey)` pairs already carry the label: wrap its three parts the same way.

- [ ] **Step 4: Run to verify they pass** (same command as Step 2, plus `test/features/species_id/presentation/photo_identification_layer_test.dart`).

- [ ] **Step 5: Commit** `feat(species-id): draw track labels at their fade opacity`

### Task 3: The export fades with pre-faded sprites

**Files:**
- Create: `lib/features/media/presentation/export/label_fade_slices.dart`
- Modify: `lib/features/media/presentation/export/species_label_runs.dart` (`LabelRun`, `speciesLabelRuns`, `_photoRun`)
- Modify: `lib/features/media/presentation/export/overlay_timeline_builder.dart` (species section)
- Test: `test/features/media/presentation/export/label_fade_slices_test.dart` (new), `species_label_runs_test.dart`, `overlay_timeline_builder_test.dart`

**Interfaces:**
- Consumes: `visibleStretchAt`, `fadeOpacity`, `labelFadeMs` (Task 1).
- Produces:
  - `LabelRun.stretchStartMs` and `LabelRun.stretchEndMs` (`int`): the edges of the track stretch the run lies in. A photo run gets `stretchStartMs: -labelFadeMs` and `stretchEndMs: 1 + labelFadeMs`, so it never fades.
  - `const int exportFadeSliceMs = 30;` and `const int exportFadeLevels = 5;`
  - `typedef FadeSlice = ({int startMs, int endMs, int level});`
  - `List<FadeSlice> labelFadeSlices({required int startMs, required int endMs, required int stretchStartMs, required int stretchEndMs, int sliceMs = exportFadeSliceMs, int levels = exportFadeLevels})`: covers `[startMs, endMs)`. Inside the fade windows (`stretchStartMs` to `+labelFadeMs`, and `stretchEndMs - labelFadeMs` to `stretchEndMs`, clipped to the run) it cuts slices of `sliceMs`; elsewhere one slice. Each slice's `level` is `(min(fadeOpacity(start), fadeOpacity(end)) * levels).round()`, the dimmer end, so nothing is drawn on the stretch's first or last moment; level 0 slices are dropped; adjacent slices of the same level merge. `level == levels` is full strength.

- [ ] **Step 1: Write the failing tests.**
  - `label_fade_slices_test.dart`:
    - A run 1000 to 3000 in stretch 1000 to 3000: first slice starts one `exportFadeSliceMs` in (nothing on the stretch's first moment), the levels rise to 5 by 1150, there is exactly one level-5 slice, from at most 1150 to at least 2850, the levels fall after it, and no slice ends after 3000. Slices are contiguous where non-zero.
    - A run 1500 to 2500 inside stretch 1000 to 3000 (a side-flip split or a clip starting mid-stretch): one slice `(1500, 2500, 6)`.
    - A stretch 1000 to 1200 (under 300 ms): no slice reaches level 5.
  - `species_label_runs_test.dart`: a run of `track('a')` (1000 to 2000) has `stretchStartMs 1000` and `stretchEndMs 2000`. Two runs split by a side flip share the same stretch edges. A fish in view from 0 ms has `stretchStartMs` 0 and a run starting at 0; a run that begins its stretch starts at the stretch's first sample.
  - `overlay_timeline_builder_test.dart`: update the "a named fish is a line, a dot and a pill" expectations: each sprite kind now has its full image plus up to `exportFadeLevels - 1` faded images, and every placement's `[startMs, endMs)` lies inside its run. Add: no two placements of one sprite kind for one run overlap in time.

- [ ] **Step 2: Run to verify they fail**

Run: `flutter test test/features/media/presentation/export/label_fade_slices_test.dart test/features/media/presentation/export/species_label_runs_test.dart test/features/media/presentation/export/overlay_timeline_builder_test.dart`
Expected: compile errors for the new names; the builder test fails on counts.

- [ ] **Step 3: Implement.**
  - `speciesLabelRuns`: when a run opens, look up its track in `shown` by `identificationId` and keep `visibleStretchAt(track, ms)`; `close` passes the edges to `LabelRun`. A run that begins its stretch starts at the stretch's first sample, its first key held, so the name fades in from nothing rather than on the 100 ms key grid.
  - `labelFadeSlices`: as specified under Interfaces.
  - Builder: for each run, call `labelFadeSlices` with the run's and stretch's edges, and for each slice add the line, dot and pill placements with `startMs`/`endMs` from the slice and the run's full key lists. Draw sprites through a cache keyed by sprite kind and level: level 5 is the existing image; a lower level draws the same widget inside `Opacity(opacity: level / exportFadeLevels)`. Keep progress counting one `step()` per run.

- [ ] **Step 4: Run to verify they pass** (same command as Step 2, plus `test/features/media/presentation/export/photo_overlay_export_test.dart` and `overlay_export_flow_test.dart`).

- [ ] **Step 5: Commit** `feat(media): fade exported species labels with pre-faded sprites`

### Task 4: Finish

- [ ] `dart format .`, then `flutter analyze` with no issues.
- [ ] Re-run every test file touched above, by path.
- [ ] After screenshots (headless throwaway goldens, as for the before shots): the viewer at 0, 50, 100 and 150 ms into a track, dark and light. Delete the throwaway test and its `goldens/` folder before committing.
