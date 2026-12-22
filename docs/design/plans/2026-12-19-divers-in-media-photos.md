# Divers in media, slice 3 (photos) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task (inline, in this session; never subagent-driven). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Mark the divers the pack's people detector finds on a photo as person dots, let the diver name each one as a people tag or dismiss it for every device, check already-scanned photos with a diver-only engine call, and let an installed pack take the diver model in place when the diver asks.

**Architecture:** A per-photo diver check (cache database) beside the fish run, decided and filled inside `MediaIdentificationService` (a new part file); a diver-only `VisionEngine.detectPeople` call in both engines; a synced `media_diver_dismissals` table; a person-dot layer beside `PhotoIdentificationLayer` whose taps open the existing people picker; a same-version adoption path for the people model offered on the Marine life page.

**Tech Stack:** Flutter, Riverpod, Drift (logbook and cache databases), Swift (Core ML engine), ONNX Runtime (Dart engine).

**Spec:** `docs/design/specs/2026-12-19-divers-in-media-photos-design.md`, within `docs/design/specs/2026-12-18-divers-in-media-design.md`.

## Global Constraints

- Worktree `/Users/ericgriffin/repos/submersion-app/submersion/.claude/worktrees/track-divers-in-media-033da7`, branch `ericgriffin/divers-photos-5887`. PR body: `Refs #5887` (a part, not the whole).
- Box convention everywhere: normalised 0 to 1 against the full image, as `IdentificationBox` and `FaceBox`.
- Matching numbers from the spec: a dismissal hides a mark at IoU >= 0.5; a person dot hides an unnamed fish dot at IoU >= 0.5; a people tag hides a mark when their intersection covers more than half of the smaller box; at most 12 marks (the pack's `maxBoxes`).
- A failed (`peopleFailure`) or absent (`people == null`) result stores no check; an empty list stores a check with no marks.
- Fish runs, fish rows and `upToDate` / dive card / batch planner / Home hint counts do not change.
- The diver model downloads only when the diver accepts the offer; the background check never downloads it.
- Memory bar: iPhone photo stage leaves at least 512 MiB at its peak; Android adds about the model's size and the app is not stopped during a 20+ photo Find species run; Windows the same. A failing side keeps its engine off and the numbers go to the maintainer.
- New strings in all 25 `lib/l10n/arb/app_*.arb` files, then `flutter gen-l10n`.
- UI from `docs/developer/ui-conventions.md`: theme colours, spacing and icons, no literals.
- New files 200 to 400 lines, 800 max; the service is past 800, so its new code goes in a part file.
- Tests: only the files written or changed, by path; background runs wrapped in `timeout 900`. `dart format .` before each commit. No em-dashes or en-dashes as punctuation anywhere; no mention of the assistant or its maker in any commit, PR or file.

## Review Focus

1. A pack whose manifest has a people block but whose model was never downloaded (offer not taken): photos open normally, no diver call, no check written. Test in Task 3.
2. The people model fails on this device: no check stored, the photo is tried again next open, its fish results unchanged. Test in Task 3.
3. The people block changes after a model was taken (new id or file): the old model is never run with the new numbers, and the offer comes back. Test in Task 7.
4. Naming a mark as someone already tagged elsewhere on the photo: the tag moves to the mark, the mark hides, no duplicate tag. Test in Task 6.
5. A photo deleted while its diver call runs: no marks left behind for it. Test in Task 3.

---

### Task 1: The diver-only engine call

**Files:**
- Modify: `lib/features/species_id/domain/services/vision_engine.dart`, `lib/features/species_id/domain/entities/vision_analysis.dart` (add `PeopleAnalysis`)
- Modify: `lib/features/species_id/data/engines/channel_vision_engine.dart`, `packages/submersion_vision/lib/submersion_vision.dart`, `packages/submersion_vision/darwin/Classes/SubmersionVisionPlugin.swift`, `packages/submersion_vision/darwin/Classes/VisionPipeline.swift`
- Modify: `lib/features/species_id/data/engines/onnx/onnx_vision_engine.dart`, `onnx_worker.dart`, `onnx_worker_core.dart`, `pipeline/onnx_pipeline.dart`
- Modify: `test/features/species_id/data/fake_vision_engine.dart`
- Test: `test/features/species_id/data/channel_vision_engine_people_test.dart`, `test/features/species_id/data/onnx/onnx_pipeline_people_test.dart`, `test/features/species_id/data/onnx/onnx_worker_core_people_test.dart`

**Interfaces:**
- Produces: `class PeopleAnalysis { final int imageWidth; final int imageHeight; final List<DetectedBox>? people; final String? peopleFailure; }` (Equatable, `copyWith`); `Future<PeopleAnalysis> VisionEngine.detectPeople({required String path})`, throwing `VisionEngineException(notLoaded)` when no models are loaded; channel method `'detectPeople'` with `{'path'}` replying `{imageWidth, imageHeight, people?, peopleFailure?}`; `OnnxWorkerHandle.detectPeople(RgbaImage) -> Future<PeopleAnalysis>`; `OnnxPipeline.detectPeopleOnly(RgbaImage photo) -> PeopleAnalysis`.

- [ ] **Step 1: Failing tests.** `onnx_pipeline_people_test.dart`: `detectPeopleOnly gives the boxes analyze gives` (same fixture photo and models as the file's existing people test: `expect(pipeline.detectPeopleOnly(photo).people, pipeline.analyze(photo).analysis.people)`), and `detectPeopleOnly with no people detector gives null people`. `channel_vision_engine_people_test.dart`: `detectPeople decodes people and failure` (mock channel reply `{'imageWidth': 4000, 'imageHeight': 3000, 'people': [{x,y,width,height,score}]}` → one `DetectedBox`; reply with `'peopleFailure': 'x'` and no list → `people` null, failure `'x'`). `onnx_worker_core_people_test.dart`: the worker's `detectPeople` message returns the pipeline's result.
- [ ] **Step 2: Run them.** `timeout 900 flutter test <the three files>`. Expected: compile errors (no `detectPeople`).
- [ ] **Step 3: Implement.** ONNX: `detectPeopleOnly` applies `inSrgb`, builds the people input as `_detectEach` does for the people model, and calls `_detectPeople`. Swift: `func detectPeopleOnly(_ args:) throws -> [String: Any]` decodes as `analyze` does, throws `notLoaded` without settings, returns the reply keys above using `detectPeople(in:)` and `peopleFailure`; plugin `case "detectPeople"`. Channel engine notes the failure with `_notePeopleFailure`. `FakeEngine` gains a settable `peopleReply` and a `detectPeopleCalls` counter.
- [ ] **Step 4: Run them.** Expected: PASS. Compile the Swift: `SUBMERSION_APP=$PWD /Users/ericgriffin/repos/submersion-app/species-pack/vision_cli/build.sh /private/tmp/claude-501/s/288123263656/scratchpad/sv`. Expected: exit 0.
- [ ] **Step 5: Commit.** `feat(species-id): a diver-only call in both vision engines`

### Task 2: The diver check, stored per device

**Files:**
- Create: `lib/core/database/local_cache_diver_tables.dart` (`DiverChecks`, `DiverMarks`, and their `CREATE TABLE IF NOT EXISTS` constants)
- Modify: `lib/core/database/local_cache_database.dart` (tables list, `schemaVersion` 29, `if (from < 29)` creating both, `beforeOpen` backstop statements)
- Create: `lib/features/species_id/domain/entities/diver_check.dart`, `lib/features/species_id/domain/services/diver_rules.dart`, `lib/features/species_id/data/repositories/diver_mark_repository.dart`
- Modify: `lib/features/species_id/presentation/providers/species_id_providers.dart` (repository provider)
- Test: `test/features/species_id/domain/diver_rules_test.dart`, `test/features/species_id/data/diver_mark_repository_test.dart`

**Interfaces:**
- Produces: tables `diver_checks (media_id PK, people_detector_id, checked_at)` and `diver_marks (id PK, media_id, rank, box_x, box_y, box_width, box_height, score)`; `class DiverCheck { String mediaId; String peopleDetectorId; DateTime checkedAt; List<DetectedBox> marks; }`; `bool needsDiverCheck({required DiverCheck? check, required String? peopleDetectorId})` (false when `peopleDetectorId` is null); `DiverMarkRepository`: `Future<DiverCheck?> checkFor(String mediaId)`, `Stream<DiverCheck?> watch(String mediaId)`, `Future<void> store(String mediaId, String peopleDetectorId, List<DetectedBox> marks)` (replaces the photo's check and marks in one transaction, marks best first, at most 12 kept), `Future<void> deleteForMedia(List<String> mediaIds)`; `diverMarkRepositoryProvider`.

- [ ] **Step 1: Failing tests.** `needsDiverCheck`: true with no check; true with a check of another id; false with the same id; false with a null id. Repository (in-memory cache db): store then `checkFor` round-trips boxes and order; storing an empty list gives a check with no marks; storing again replaces; `deleteForMedia` removes both; 13 boxes keep the best 12.
- [ ] **Step 2: Run.** Expected: compile errors.
- [ ] **Step 3: Implement** following `local_cache_identification_table.dart` and `identification_embedding_repository.dart` (`LocalCacheDatabaseService.instance.database`). Run build_runner unfiltered in the background, waiting on the task's exit.
- [ ] **Step 4: Run.** Expected: PASS.
- [ ] **Step 5: Commit.** `feat(species-id): store each photo's diver check on the device`

### Task 3: Checking photos for divers in the identification service

**Files:**
- Create: `lib/features/species_id/data/services/media_identification_divers.dart` (part of the service)
- Modify: `lib/features/species_id/data/services/media_identification_service.dart` (constructor takes `DiverMarkRepository`; `_processItem` photo branch; `_analyse` hands its `analysis.people` over), `lib/features/species_id/data/services/identification_cleanup.dart` (`deleteForMedia` on the marks), `species_id_providers.dart` (wiring)
- Test: `test/features/species_id/data/media_identification_service_divers_test.dart` (fixtures from `media_identification_service_fixtures.dart`)

**Interfaces:**
- Consumes: Task 1 `detectPeople`, Task 2 repository and `needsDiverCheck`.
- Produces: `extension on MediaIdentificationService`: `Future<void> _storeDiverCheck(String mediaId, LoadedPack pack, List<DetectedBox>? people, int generation)` (no write when `people` is null or the generation moved on) and `Future<void> _checkDivers(_Job job, LoadedPack pack, int generation)` (diver-only call when `needsDiverCheck`, the job is not `fromRun` or `carryOn`, and the loaded models carry a people detector). The people detector id is `pack.pack.manifest.peopleDetector?.detector.id`, and counts only when the installed pack has a people model path.

- [ ] **Step 1: Failing tests.** `a current fish run and no check run only the diver call` (`detectPeopleCalls` 1, analyze calls 0, fish rows and run unchanged, a check stored); `a fish analysis stores its people as the check` (`detectPeopleCalls` 0); `a failed people result stores no check and the next open tries again`; `an empty people list stores a check with no marks`; `a run job needing only a diver check makes no diver call`; `no people model installed: no diver call, no check` (Review Focus 1); `a photo deleted during the call leaves no marks` (Review Focus 5: bump the generation inside `peopleReply`); `a check made with another people id is redone`; `video items make no diver call`.
- [ ] **Step 2: Run.** Expected: failures.
- [ ] **Step 3: Implement.** In the photo branch, after the `switch (action)`: if the action was `analyse`, `_analyse` has already stored the check from its `analysis.people`; otherwise call `_checkDivers`. `IdentificationCleanup` deletes marks with the embeddings.
- [ ] **Step 4: Run** the new file and `media_identification_service_people_test.dart`. Expected: PASS.
- [ ] **Step 5: Commit.** `feat(species-id): check photos for divers without scanning them for fish again`

### Task 4: Dismissals, synced

**Files:**
- Create: `lib/core/database/tables/media_diver_dismissal_tables.dart` (`MediaDiverDismissals`), a rung in `lib/core/database/migrations/ladder/rungs_v340_onward.dart` with its helper under `migrations/helpers/`, a backstop in `migrations/before_open_table_backstops.dart`, the table in `database.dart`'s table list and `currentSchemaVersion` bumped by one
- Modify: every sync touch point the buddy tags table got in commit `1e84ddf632a` (`sync_repository.dart`, `change_log_policy.dart`, `sync_service.dart`, `sync_data_serializer.dart`, `sync_fact_groups.dart`, `held_media_export.dart` and `held_media_releaser.dart` as `mediaPeople` has them), backups, `sql_column_notes.generated.dart` via `tool/generate_sql_column_notes.dart`
- Create: `lib/features/media/data/repositories/media_diver_dismissal_repository.dart`, `lib/features/media/domain/entities/diver_dismissal.dart`
- Test: `test/features/media/data/media_diver_dismissal_repository_test.dart`, the serializer's round-trip test file for media tables

**Interfaces:**
- Produces: table `media_diver_dismissals (id PK, media_id FK media cascade, box_x, box_y, box_width, box_height, created_at, updated_at, hlc)`, entity type `'mediaDiverDismissals'`; `class DiverDismissal { String id; String mediaId; IdentificationBox box; }`; repository `Future<List<DiverDismissal>> forMedia(String mediaId)`, `Stream<List<DiverDismissal>> watch(String mediaId)`, `Future<void> add(String mediaId, IdentificationBox box, {String? id})` (marks pending, notifies the sync bus); provider `mediaDiverDismissalRepositoryProvider`.

- [ ] **Step 1: Failing tests.** Repository: add then `forMedia`; deleting the media removes it; `add` marks the record pending. Serializer: a dismissal exports and imports unchanged; a deleted media's dismissal goes with it.
- [ ] **Step 2: Run.** Expected: failures.
- [ ] **Step 3: Implement**, mirroring `MediaPeople` and `media_people_repository.dart`; build_runner; regenerate the column notes.
- [ ] **Step 4: Run** the new tests and the migration test for the new rung. Expected: PASS.
- [ ] **Step 5: Commit.** `feat(media): synced dismissals of diver marks`

### Task 5: Person dots on the photo

**Files:**
- Modify: `lib/features/species_id/domain/services/diver_rules.dart` (visibility)
- Create: `lib/features/species_id/presentation/widgets/photo_diver_layer.dart`, `lib/features/species_id/presentation/providers/diver_providers.dart`
- Modify: `track_label_view.dart` (`TrackDot` takes an optional icon), `photo_identification_layer.dart` (hides covered unnamed fish dots), `lib/features/media/presentation/pages/media_viewer_gallery.dart` (mount the layer under the same condition as `PhotoIdentificationLayer`), arb files
- Test: `test/features/species_id/domain/diver_rules_test.dart`, `test/features/species_id/presentation/photo_diver_layer_test.dart`

**Interfaces:**
- Produces: `List<DetectedBox> visibleDiverMarks(List<DetectedBox> marks, {required List<FaceBox> tags, required List<IdentificationBox> dismissals})`; `bool fishDotHiddenBy(IdentificationBox fish, List<DetectedBox> visibleMarks)`; `diverMarksProvider(String mediaId)` (the stored check's marks) and `diverDismissalsProvider(String mediaId)` (stored dismissals); the layer applies `visibleDiverMarks` to them with the sitting's current people tags and held dismissals, listening to the sitting as `PhotoIdentificationLayer` does; `PhotoDiverLayer(item, imageSize, zoom, sitting, editable, bottomInset)` drawing a person dot per visible mark with a `LabelTap`; l10n `media_species_unnamedDiver` "Unnamed diver, tap to name", `media_species_unnamedDiverLocked` "Unnamed diver".

- [ ] **Step 1: Failing tests.** Rules: a tag covering 0.6 of the smaller box hides the mark, 0.4 does not; a dismissal at IoU 0.5 hides it, 0.49 does not; `fishDotHiddenBy` at 0.5 and 0.49. Widget: two marks draw two person dots with the unnamed-diver semantics; labels hidden (`LabelMode.off`) draws none; a locked photo's dot takes no tap; an unnamed fish dot over a mark is not drawn while a named fish pill is.
- [ ] **Step 2: Run.** Expected: failures.
- [ ] **Step 3: Implement.** The dot reuses `TrackLabelGeometry` and `TrackDot` with a person icon from the app's icon set; colours from the theme.
- [ ] **Step 4: Run.** Expected: PASS.
- [ ] **Step 5: Commit.** `feat(species-id): mark the divers found on a photo`

### Task 6: Naming or dismissing a mark

**Files:**
- Modify: `lib/features/media/presentation/widgets/people_tags/person_picker_sheet.dart` (`DismissChoice`, `allowDismiss`), `lib/features/media/domain/entities/photo_record.dart` (`diverDismissals`), `lib/features/media/domain/value_objects/photo_tag_edits.dart` (`DiverDismissalEdits`), `lib/features/media/presentation/editing/photo_edit_fields.dart` (`photoDiverDismissalsField`), `lib/features/media/data/services/photo_record_reader.dart`, `lib/features/media/data/services/photo_edit_save_service.dart`, `photo_diver_layer.dart` (tap), arb files
- Test: `test/features/media/presentation/person_picker_sheet_test.dart`, `test/features/media/data/photo_edit_save_service_test.dart`, `test/features/species_id/presentation/photo_diver_layer_test.dart`

**Interfaces:**
- Consumes: Task 4 repository, Task 5 layer.
- Produces: `class DismissChoice extends PersonChoice`; `showPersonPickerSheet(context, {required String? diveId, bool allowDismiss = false})`; `PhotoRecord.diverDismissals: List<DiverDismissal>`; `DiverDismissalEdits { List<DiverDismissal> added; DiverDismissalEdits add(DiverDismissal d); List<DiverDismissal> applyTo(List<DiverDismissal> stored); }`; l10n `media_people_dismissMark` "Don't ask about this one".

- [ ] **Step 1: Failing tests.** Picker: with `allowDismiss` the action shows and returns `DismissChoice`; without it, it does not. Layer: tapping a dot and picking a buddy holds a `PersonTagEdits.add` with the mark's box as a `FaceBox` and shows the add-to-dive offer; picking `DismissChoice` holds a dismissal; Cancel holds nothing. Save: a held dismissal is written through the repository; a held tag through `addTag`. Review Focus 4: picking a person already tagged on the photo moves that tag to the mark's box and leaves one tag.
- [ ] **Step 2: Run.** Expected: failures.
- [ ] **Step 3: Implement**, reusing `PeopleTagViewerMixin._tagWith`'s hold-and-offer path rather than copying it (extract a shared function if it is private).
- [ ] **Step 4: Run.** Expected: PASS.
- [ ] **Step 5: Commit.** `feat(media): name a found diver or stop asking about them`

### Task 7: Taking the diver model into an installed pack

**Files:**
- Modify: `lib/features/species_id/domain/entities/species_pack_manifest_adoption.dart`, `lib/features/species_id/data/pack/species_pack_store.dart`
- Create: `lib/features/species_id/presentation/providers/diver_model_controller.dart`, `lib/features/species_id/presentation/widgets/diver_model_offer_row.dart`
- Modify: `species_pack_controller.dart` (expose `published`), `marine_life_identification_page.dart` (the row under the pack), arb files
- Test: `test/features/species_id/domain/species_pack_manifest_adoption_test.dart`, `test/features/species_id/data/species_pack_store_people_test.dart`, `test/features/species_id/presentation/diver_model_controller_test.dart`, `test/features/species_id/presentation/diver_model_offer_row_test.dart`

**Interfaces:**
- Produces: `adoptableFrom` also ignores the people block and this engine's people model file; `bool SpeciesPackManifest.offersPeopleModel(SpeciesPackManifest published, {required String engine, required String? installedPeopleSha})` (same version, published has a people detector for the engine, its file's SHA-256 differs from `installedPeopleSha`); `SpeciesPackStore.adoptManifest` drops `peopleDetectorPath` when the people file entry changed; `SpeciesPackStore.installedPeopleSha(InstalledPack) -> Future<String?>` (recorded beside the model whenever it is unpacked: a full install, `_repairPeople` and `adoptPeopleModel`, so a fresh install is never offered the model it has); `SpeciesPackStore.adoptPeopleModel(InstalledPack installed, SpeciesPackManifest published, File zip) -> Future<InstalledPack>` (check size and SHA-256, unpack, record the SHA, write the manifest atomically, re-read); `sealed class DiverModelState` with `DiverModelNotOffered`, `DiverModelOffered(int bytes)`, `DiverModelDownloading(int received, int total)`, `DiverModelFailed(PackDownloadFailure reason, int bytes)`; `DiverModelController extends Notifier<DiverModelState>` with `download()` and `cancel()`, offering only with `diverDetectionEnabled`; after a download it calls `mediaIdentificationServiceProvider`'s `changePack` and invalidates `installedSpeciesPackProvider`; l10n `settings_speciesId_diverModel` "Find divers in photos", `settings_speciesId_diverModelDownload` "Download ({size})", `settings_speciesId_diverModelFailed` "Couldn't download. Try again."

- [ ] **Step 1: Failing tests.** Adoption: a manifest adding the people block and file is adoptable as a names change and offers the model; one also changing a fish file is neither; a changed people block after a model was taken drops the old path and offers again (Review Focus 3). Store: a full install records the people SHA, so no offer follows it; `adoptPeopleModel` refuses a wrong SHA and keeps the old manifest; a partial file never counts in `sizeBytes`. Controller: the background check never starts a download; `download` moves through downloading to not offered with the pack re-read; cancel and failure keep the offer; no offer with the flag off. Row: offered shows the title and size; downloading shows progress and cancel; failed shows the retry text.
- [ ] **Step 2: Run.** Expected: failures.
- [ ] **Step 3: Implement**, downloading through `speciesPackDownloaderProvider.downloadFile` to a `.download` name in the pack's staging area, as names are fetched.
- [ ] **Step 4: Run** the four files and `species_pack_controller_test.dart`. Expected: PASS.
- [ ] **Step 5: Commit.** `feat(species-id): take the diver model into an installed pack when asked`

### Task 8: Turning it on, measured, and the records

**Files:**
- Modify: `lib/core/constants/feature_flags.dart` (`bool.fromEnvironment('DIVER_DETECTION', defaultValue: true)` and its doc comment), `docs/developer/species-identification.md` (people detector section: marks, checks, dismissals, the offer, the flag), `docs/design/findings/2026-11-17-marine-life-phone-memory.md` (the new figures)

- [ ] **Step 1: Mac measurement** with the memory readout in a profile build, the photo stage with and without the people model. Record footprint and peak.
- [ ] **Step 2: Stop for the maintainer.** Ask which Android phone and Windows PC to use, and for his hands to install the iPhone Memtest build (own bundle id, stripped entitlements, never replacing his app; method in the phone memory note). Run the photo stage and a 20+ photo Find species run on each. Compare against the Global Constraints' memory bar.
- [ ] **Step 3: Flip the flag** for every engine that met its bar; for one that did not, make the flag per engine with that engine off, and take the numbers to the maintainer.
- [ ] **Step 4: Update the developer guide and the findings**, then run the flag's test file and the docs link check (`python3.14 scripts/checks/check_docs_links.py`).
- [ ] **Step 5: Screenshots** as widget goldens (never a dev build launched on his data): a photo with person dots beside a fish dot, the picker with the dismiss action, a named diver, the offer row and its progress, light and dark, phone and desktop widths. Attach through the project's secret gist.
- [ ] **Step 6: Commit.** `feat(species-id): find divers on photos by default`
