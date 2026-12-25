# Diver names in exports Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline in one session. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The Export with overlays sheet gains a "Diver names" switch (off by default, remembered) that burns the names of named divers into exported clips and photos, drawn as the player draws them.

**Architecture:** `readOverlaySources` gathers each item's named divers into plain, isolate-safe values (a track's path with its name moments, or a photo mark's box with its name), using slice 4's pure naming rules. A new runs module keys them every 100 ms with the species geometry; the timeline builder and the preview draw a person marker, a line and a pill from the same pieces the player uses.

**Tech Stack:** Flutter, Riverpod, flutter_test, ARB localization.

**Spec:** `docs/design/specs/2026-12-23-divers-in-media-export-design.md`

## Global Constraints

- The switch starts off the first time and is remembered on the device (preference key `overlay_export_divers`).
- One switch covers photos and videos.
- Saved tags only: an open sitting's held tags never reach an export.
- A video's named divers need `marineLifeLabelsShown`, `diverDetectionEnabled` and a diver model (`peopleDetectorPath` non-null); a photo's need only the first two. Label mode is not a condition.
- Diver names never fade; species names keep their fades unchanged.
- Drawing order: species names, then diver names, then the profile, then the face.
- Pills are never moved apart; nothing new is drawn inside a pill.
- Strings go in every ARB file (12 locales); plurals use CLDR categories (`one`, `other`, plus `zero`, `two`, `few`, `many` in Arabic), never `=1`.
- No em-dashes anywhere; no emojis; files under 800 lines.
- Run only the test files written or changed, by path; never a folder.

## Review Focus

1. A video tag that names no track (frozen moment) or a photo tag covering no mark must not appear: tested in Task 2.
2. A track named by two tags must switch names at the midpoint and start a new run there, not slide one pill's text into the other: tested in Task 3.
3. A named diver walking out of frame and back (a gap in the path) must close the run and reopen it, never draw a pill across the gap: tested in Task 3.
4. A selection where only some items have named divers must keep the switch enabled and count only those: tested in Task 6.
5. An item whose diver read throws must still export its species and face: tested in Task 2 (`readExportedDivers` catches, so `readOverlaySources` goes on).

---

### Task 1: The choice, its preference and its reason

**Files:**
- Modify: `lib/features/media/domain/overlay_export/overlay_export_choices.dart`
- Modify: `lib/features/media/domain/overlay_export/layer_availability.dart`
- Modify: `lib/features/settings/presentation/providers/settings_providers.dart` (beside `overlayExportSpecies`)
- Modify: `lib/features/media/presentation/providers/overlay_export_choices_provider.dart`
- Test: `test/features/media/domain/overlay_export/overlay_export_choices_test.dart` (create), `test/features/media/domain/overlay_export/layer_availability_test.dart`, `test/features/media/presentation/providers/overlay_export_choices_provider_test.dart`

**Interfaces:**
- Produces: `OverlayExportChoices.divers` (bool, default `false`, in `copyWith` and `props`); `SettingsKeys.overlayExportDivers = 'overlay_export_divers'`; `LayerUnavailable.noNamedDivers`; `LayerUnavailable? diverLayerReason({required int namedDivers})` (null when `namedDivers > 0`).

- [ ] **Step 1: Write the failing tests**
  - `divers defaults off and copies`: `const OverlayExportChoices().divers` is false; `copyWith(divers: true).divers` is true; two choices differing only in `divers` are not equal.
  - `diver reason`: `diverLayerReason(namedDivers: 0)` is `LayerUnavailable.noNamedDivers`; `diverLayerReason(namedDivers: 2)` is null.
  - Provider: with no stored value the notifier reads `divers == false`; after `set(choices.copyWith(divers: true))` the prefs hold `overlay_export_divers == true`, and a fresh notifier over the same prefs reads `divers == true`.
- [ ] **Step 2: Run them to see them fail**
  Run: `flutter test test/features/media/domain/overlay_export/overlay_export_choices_test.dart test/features/media/domain/overlay_export/layer_availability_test.dart test/features/media/presentation/providers/overlay_export_choices_provider_test.dart`
  Expected: compile errors on `divers`, `noNamedDivers`, `diverLayerReason`.
- [ ] **Step 3: Implement** the field, the key, the enum value (doc: no selected item has a diver the export can name), `diverLayerReason`, and the read and write in the notifier.
- [ ] **Step 4: Run the tests to see them pass** (same command). Expected: all pass.
- [ ] **Step 5: Commit** `feat(media): remember a Diver names export choice`

### Task 2: Gathering an item's named divers

**Files:**
- Create: `lib/features/media/domain/overlay_export/exported_divers.dart`
- Create: `lib/features/media/presentation/export/exported_diver_reading.dart`
- Modify: `lib/features/species_id/domain/services/video_diver_rules.dart` (`nameAt` delegates to a generic helper)
- Modify: `lib/features/media/presentation/export/overlay_timeline_builder.dart` (`OverlaySources` fields only)
- Modify: `lib/features/media/presentation/export/overlay_sources.dart`
- Test: `test/features/media/presentation/export/exported_diver_reading_test.dart`, `test/features/species_id/domain/video_diver_names_test.dart`

**Interfaces:**
- Produces, in `exported_divers.dart` (pure Dart, no Flutter widgets, sendable to an isolate):
  - `class DiverNameMoment { const DiverNameMoment({required this.ms, required this.name}); final int ms; final String name; }`
  - `class ExportedDiverTrack { const ExportedDiverTrack({required this.trackId, required this.path, required this.names}); final String trackId; final List<TrackSample> path; final List<DiverNameMoment> names; String nameAt(int ms); }` where `nameAt` picks the moment nearest `ms`, the earlier on a tie (the same rule as `video_diver_rules.dart`'s `nameAt`).
  - `class ExportedDiverMark { const ExportedDiverMark({required this.box, required this.name}); final IdentificationBox box; final String name; }`
- Produces, in `video_diver_rules.dart`: `T? nearestInTime<T>(Iterable<T> items, int? Function(T) msOf, int ms)`; `nameAt` and `ExportedDiverTrack.nameAt` both use it.
- Produces, in `exported_diver_reading.dart`:
  - `List<ExportedDiverTrack> exportedDiverTracks(List<DiverTrack> tracks, List<MediaPersonChip> chips, {required String me})`: `tagsNamingTracks` over the chips' tags; each named track becomes one entry whose `names` are its tags' moments with the name `me` for an `isMe` tag, else the chip's `buddyName`; a tag whose resolved name is empty is dropped, and a track left with no names is dropped.
  - `List<ExportedDiverMark> exportedDiverMarks(List<DetectedBox> marks, List<MediaPersonChip> chips, {required String me})`: `diverPillTags(marks, boxes)` over the chips that have a box, names resolved as above.
  - `class ExportedDiverRead { const ExportedDiverRead({this.tracks = const [], this.marks = const []}); final List<ExportedDiverTrack> tracks; final List<ExportedDiverMark> marks; }`
  - `Future<ExportedDiverRead> readExportedDivers({required bool video, required bool shown, required Future<String?> Function() peopleDetectorPath, required Future<List<MediaPersonChip>?> Function() chips, required Future<List<DiverTrack>?> Function() tracks, required Future<List<DetectedBox>?> Function() marks, required String me})`: with callbacks, as `resolveEnrichment` is, so it is tested without a `WidgetRef`. Nothing is read when `shown` is false; a video's tracks are read only with a diver model; any read that throws is logged and gives an empty read.
- Produces, on `OverlaySources`: `final List<ExportedDiverTrack> diverTracks` (default `const []`), `final List<ExportedDiverMark> diverMarks` (default `const []`), `final LayerUnavailable? diverReason`, and `int get namedDiverCount => diverTracks.length + diverMarks.length`.

- [ ] **Step 1: Write the failing tests**
  - `nearestInTime` picks the nearer, the earlier on a tie, and skips a null moment; the existing `nameAt` tests still pass unchanged.
  - `exportedDiverTracks`: a track a tag covers at its moment gives one entry named "Me" for an `isMe` tag and "Sam" for a buddy chip; an unnamed track gives none; a tag whose box covers no track (IoU under 0.5) gives none; two tags on one track give one entry with two moments, and `nameAt` returns the first name before their midpoint and the second after it; a buddy chip with an empty `buddyName` gives none.
  - `exportedDiverMarks`: a mark a tag covers gives one entry with its box and name; a tag covering no mark gives none; a chip with no box is ignored.
  - `readExportedDivers`: a video's named track from the saved chips; a photo's named mark; with no diver model a video reads none (its tracks callback never runs) while a photo still reads its mark; with `shown` false nothing is read; a tracks read that throws gives an empty read. (`overlay_sources_test.dart` tests only pure helpers, so `readOverlaySources` itself stays untested there; it passes the saved `mediaPeopleChipsProvider` value, never a sitting's, and `shown: marineLifeLabelsShown && diverDetectionEnabled`.)
- [ ] **Step 2: Run them to see them fail**
  Run: `flutter test test/features/media/presentation/export/exported_diver_reading_test.dart test/features/species_id/domain/video_diver_names_test.dart`
  Expected: compile errors on the new names.
- [ ] **Step 3: Implement.** `readOverlaySources` reads, through its existing `_readOnce`, `mediaPeopleChipsProvider(item.id)`, then `videoDiverTracksProvider(item.id)` (video, gated on `installedSpeciesPackProvider`'s `peopleDetectorPath`) or `diverMarksProvider(item.id)` (photo), inside its own try so a failure is logged and leaves the lists empty. `me` is `l10n.media_people_me`. `diverReason` is `diverLayerReason(namedDivers: ...)` when the flags allow, else `LayerUnavailable.noNamedDivers`.
- [ ] **Step 4: Run the tests to see them pass** (same command).
- [ ] **Step 5: Commit** `feat(media): gather an export's named divers`

### Task 3: Where a diver's name is over time

**Files:**
- Create: `lib/features/media/presentation/export/diver_label_runs.dart`
- Modify: `lib/features/media/presentation/export/species_label_runs.dart` (expose the key geometry)
- Test: `test/features/media/presentation/export/diver_label_runs_test.dart`, `test/features/media/presentation/export/species_label_runs_test.dart` (unchanged expectations must still pass)

**Interfaces:**
- Consumes: `ExportedDiverTrack`, `ExportedDiverMark` (Task 2).
- Produces, in `species_label_runs.dart`: `LabelKey labelKeyFor(IdentificationBox box, int ms, {required Size frame, required double scale})`, which `_keyAt` now calls (same output as today).
- Produces, in `diver_label_runs.dart`:
  - `class DiverLabelRun { const DiverLabelRun({required this.name, required this.keys, required this.startMs, required this.endMs}); final String name; final List<LabelKey> keys; final int startMs; final int endMs; }`
  - `List<(String, LabelKey)> diverKeysAt({required List<ExportedDiverTrack> tracks, required int ms, required Size frame, required double scale})`: for each track with `smoothedPathBoxAt(path, ms)` non-null, its `nameAt(ms)` and `labelKeyFor` that box.
  - `List<DiverLabelRun> diverLabelRuns({required List<ExportedDiverTrack> tracks, required int clipMs, required Size frame, required double scale, int stepMs = 100})`
  - `List<DiverLabelRun> photoDiverRuns({required List<ExportedDiverMark> marks, required Size frame, required double scale})`: one run per mark, one key at ms 0, `startMs: 0`, `endMs: 1`.

- [ ] **Step 1: Write the failing tests**
  - `labelKeyFor` equals the key `labelKeysAt` gives for the same box (species unchanged).
  - `diverLabelRuns` over a 2 s track with one name, `clipMs: 4000`: one run, keys every 100 ms from the track's first in-view step, `startMs` the first key's ms, `endMs` the last key's ms plus 100 clamped to `clipMs`.
  - A track whose path has a gap longer than `smoothedPathBoxAt` bridges (out of view): two runs, none with a key inside the gap.
  - A track moving from the frame's middle to its top edge, so the pill goes from above to below: a new run starts at the step the side changes.
  - Two names on one track with moments at 1000 and 3000: a run named by the first ends at 2000 or before, and the next run, named by the second, starts at the following step.
  - `photoDiverRuns` with two marks: two runs, each with one key at its box.
- [ ] **Step 2: Run them to see them fail**
  Run: `flutter test test/features/media/presentation/export/diver_label_runs_test.dart test/features/media/presentation/export/species_label_runs_test.dart`
- [ ] **Step 3: Implement**, closing a run when the track leaves view, the pill changes side, or the name changes, as `speciesLabelRuns` closes on side and kind.
- [ ] **Step 4: Run the tests to see them pass** (same command).
- [ ] **Step 5: Commit** `feat(media): key diver names through an exported clip`

### Task 4: Drawing diver names into the export

**Files:**
- Modify: `lib/features/media/presentation/export/overlay_timeline_builder.dart`
- Test: `test/features/media/presentation/export/overlay_timeline_builder_test.dart`

**Interfaces:**
- Consumes: `diverLabelRuns`, `photoDiverRuns`, `DiverLabelRun` (Task 3); `OverlaySources.diverTracks`, `diverMarks` (Task 2); `OverlayExportChoices.divers` (Task 1).
- Produces: no new public API. Inside the file, a private helper shared by species and divers that turns one `LabelKey`, the pill's size and the marker's size into the line, marker and pill rects (the arithmetic the species loop has today).

- [ ] **Step 1: Write the failing tests** (inside `runAsync`, as the file's tests are)
  - With `divers: true`, one named track and `clipMs: 4000`: exactly three placements (line, marker, pill) sharing the run's `startMs` and `endMs`; the marker's sprite is wider than the species dot's (the person icon's size, `TrackDot.iconSize`); the pill's first key rect lies inside the frame.
  - With `divers: false` and the same sources: no diver placements.
  - Species placements are identical (same count, rects and times) with and without a named diver present.
  - Diver placements come after species placements and before profile and face placements in `timeline.placements`.
  - A photo (`clipMs: 0`) with one named mark: three placements with one key each.
- [ ] **Step 2: Run them to see them fail**
  Run: `flutter test test/features/media/presentation/export/overlay_timeline_builder_test.dart`
- [ ] **Step 3: Implement.** Diver runs off the UI isolate for a clip, through a top-level function as `_speciesLabelRunsOffThread` is. Sprites: the existing `TrackLine`; the marker `Padding(padding: EdgeInsets.all(shadowRoom), child: TrackDot(icon: Icons.person))`; the pill `TrackPill(name: run.name, kind: TrackLabelKind.accepted)`, each drawn once per distinct key at full strength (no fade levels), kept inside the frame with `_keptInside`. Progress counts diver runs.
- [ ] **Step 4: Run the tests to see them pass** (same command).
- [ ] **Step 5: Commit** `feat(media): draw named divers into exported clips and photos`

### Task 5: The preview

**Files:**
- Modify: `lib/features/media/presentation/export/overlay_export_preview.dart`
- Test: `test/features/media/presentation/export/overlay_export_preview_test.dart`

**Interfaces:**
- Consumes: `diverKeysAt`, `photoDiverRuns` (Task 3).
- Produces: no new public API. A private `_labelParts(LabelKey key, double scale, double opacity, Widget marker, Widget pill)` replaces the body of `_species`'s loop; species call it with `TrackDot()` and their pill, divers with `TrackDot(icon: Icons.person)` and `TrackPill(name: name, kind: TrackLabelKind.accepted)` at opacity 1.

- [ ] **Step 1: Write the failing tests**
  - A video item at `positionMs` inside a named track, `divers: true`: a `TrackPill` whose name is the track's name and a `TrackDot` with `icon == Icons.person` are found.
  - Same with `divers: false`: neither is found.
  - A photo with one named mark and `divers: true`: its pill is found.
  - Species pills are found as before with `divers` either way.
- [ ] **Step 2: Run them to see them fail**
  Run: `flutter test test/features/media/presentation/export/overlay_export_preview_test.dart`
- [ ] **Step 3: Implement** `_divers(frame, layout)`, drawn after `_species` and before the profile in the stack.
- [ ] **Step 4: Run the tests to see them pass** (same command).
- [ ] **Step 5: Commit** `feat(media): preview diver names in the export sheet`

### Task 6: The switch and its strings

**Files:**
- Modify: `lib/features/media/presentation/export/overlay_export_sheet.dart`
- Modify: all 12 `lib/l10n/arb/app_*.arb` files, then `flutter gen-l10n`
- Test: `test/features/media/presentation/export/overlay_export_sheet_test.dart`

**Interfaces:**
- Consumes: `OverlaySources.namedDiverCount`, `diverReason` (Task 2); `OverlayExportChoices.divers` (Task 1).
- Produces: ARB keys `media_overlayExport_layerDivers` ("Diver names"), `media_overlayExport_reasonNoNamedDivers` ("No divers named"), `media_overlayExport_namedDivers` (`{count, plural, one{{count} named diver} other{{count} named divers}}`), each placed beside its species neighbour in every ARB file.

- [ ] **Step 1: Write the failing tests**
  - With `diverDetectionEnabled = true` (reset in `addTearDown`) and an item whose sources have two named divers: a `SwitchListTile` titled "Diver names" shows, off (stored default), enabled, subtitled "2 named divers".
  - Two items, one with a named diver and one with none: the switch is enabled and subtitled "1 named diver".
  - No item with a named diver: the switch is off, disabled, subtitled "No divers named"; turning it on in stored choices still exports with `divers == false`.
  - With the switch turned on and Save tapped: the exported choices carry `divers == true`.
  - With `diverDetectionEnabled = false`: no "Diver names" switch.
  - A failed source read gives the item `diverReason: LayerUnavailable.noNamedDivers` (the fallback in `_readOne`).
- [ ] **Step 2: Run them to see them fail**
  Run: `flutter test test/features/media/presentation/export/overlay_export_sheet_test.dart`
- [ ] **Step 3: Implement** the switch under the species switch (shown when `marineLifeLabelsShown && diverDetectionEnabled`), its subtitle from the summed `namedDiverCount` passed as the `_LayerSwitch` note, the reason text in `_reasonText`, and `divers` in `_effective`. Add the strings with translations in every locale (Arabic plural branches `zero`, `one`, `two`, `few`, `many`, `other`), then run `flutter gen-l10n`.
- [ ] **Step 4: Run the tests to see them pass** (same command), then `dart format .` and `flutter analyze`.
- [ ] **Step 5: Commit** `feat(media): Diver names switch in the export sheet`

### Task 7: Developer guide

**Files:**
- Modify: `docs/developer/species-identification.md` (the divers section)

- [ ] **Step 1:** Add a short paragraph: exports carry named divers under their own switch, off by default; saved tags only; videos need the diver model, photos do not; no fade.
- [ ] **Step 2: Commit** `docs(media): note diver names in exports`
