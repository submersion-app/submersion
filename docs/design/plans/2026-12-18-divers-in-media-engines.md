# Divers in media, slice 1: the engines. Implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, in this session. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Given a pack that carries a diver detector, both vision engines can load it, run it on the image or frame the animal detectors already see, and return diver boxes as a separate list, with nothing in a release build asking for it yet.

**Architecture:** The pack manifest gains an optional `peopleDetector` block that never fails the pack. The pack store unpacks its model and exposes a path. `VisionModels` carries an optional people detector to each engine; each engine reads one class of the RF-DETR output, suppresses overlaps, and returns `people` beside the animal result, null when it did not look. A build flag, off by default, decides whether the two production callers hand the engines a people detector at all.

**Tech Stack:** Dart and Flutter (Equatable entities, `flutter_test`), Swift with Core ML in `packages/submersion_vision`, ONNX Runtime through the existing worker isolate.

**Spec:** `docs/design/specs/2026-12-18-divers-in-media-design.md`, section "Slice 1: the engines". Issue #5887.

## Global Constraints

- Animal detection, merging, cropping, naming, tracking and stored rows do not change. `detectorSetId` does not include the people detector's id.
- No pack format bump: `supportedFormatVersions` stays `{1, 2}`.
- A `peopleDetector` block this build cannot read never fails the pack. A people detector that fails never costs the animal result.
- `people` is null when no people detector ran (none loaded, or it failed) and an empty list when one ran and found nobody.
- After a failure the people detector stays off until the models are loaded again. No separate device fallback on Windows.
- The flag `diverDetectionEnabled` is off by default, on with `--dart-define=DIVER_DETECTION=true`. With it off no people model is loaded.
- Every piece of new Swift the pipeline uses lives in `VisionPipeline.swift`.
- No source file over 800 lines. `species_pack_manifest.dart` is at 787, so its additions go in a `part` file.
- Paths are built with `p.join` and temporary space comes from `Directory.systemTemp`. A test that replaces process-wide state puts it back.
- Run only the test files written or changed, by path. Before each commit: `dart format .` and `flutter analyze`.
- Commits are `feat(species-id): <summary>` (or `docs`, `test`), with no attribution lines. No em-dashes anywhere.
- If a generated mock (`@GenerateMocks`) of an interface this plan changes exists, regenerate with `dart run build_runner build --delete-conflicting-outputs`, never with a build filter.

## Review Focus

1. A `peopleDetector` value that is not an object (null, a string, a list): the pack parses, people detection is absent, the reason is kept. Test in Task 1.
2. A people logit that is NaN: that query is dropped, the others are kept. Test in Task 4.
3. Two `installed()` calls while a leftover people zip is being unpacked: one unpacking, both callers get the same path. Test in Task 2.
4. The people model failing partway through a video chunk: frames before it carry lists, frames after carry null, the chunk carries the reason, and every frame keeps its animal boxes. Test in Task 6.
5. `load` called again with the same models after a people failure stays off; `load` with different models tries again. Test in Task 6.

---

### Task 1: The manifest block

**Files:**
- Create: `lib/features/species_id/domain/entities/species_pack_manifest_people.dart` (a `part of` the manifest library)
- Modify: `lib/features/species_id/domain/entities/species_pack_manifest.dart` (the `part` line, two fields, `parse`, `copyWith`, `props`)
- Test: `test/features/species_id/domain/species_pack_manifest_people_test.dart`

**Interfaces:**
- Produces:
  - `class PeopleDetectorConfig extends Equatable { final DetectorConfig detector; final int classIndex; final double suppressIoU; String get id => detector.id; copyWith(...) }`
  - `SpeciesPackManifest.peopleDetector` (`PeopleDetectorConfig?`) and `SpeciesPackManifest.peopleDetectorProblem` (`String?`, why a block that was present could not be read; not part of equality).
  - `PeopleDetectorConfig? SpeciesPackManifest.peopleDetectorFor(String engine)`: the config when it was read and `modelFile(detector.file, engine)` is among `filesFor(engine)`, else null.
  - `static const String SpeciesPackManifest.peopleDetectorKey = 'peopleDetector'`.

- [ ] **Step 1: Write the failing tests.** Build manifests from `test/features/species_id/domain/manifest_fixture.dart`, adding the block and a `detector-people.coreml.zip` file entry. Tests and their assertions:
  - `reads a people detector block`: `peopleDetector` has `id`, `format == DetectorFormat.rfdetr`, `file == 'detector-people'`, `inputSize == 384`, `scoreThreshold == 0.5`, `maxBoxes == 12`, `classIndex == 1`, `suppressIoU == 0.7`; `peopleDetectorProblem` is null.
  - `a pack without the block has none`: both null.
  - `the block never changes detectorSetId`: equal with and without the block.
  - `a block this build cannot read leaves the pack usable`, one case each, asserting `peopleDetector == null`, `peopleDetectorProblem` is not empty, and `detectors`, `classifier` and `files` equal the manifest's without the block: value `null`; a string; a list; `format: 'yolo'`; an unknown format; a missing `classIndex`; `classIndex: -1`; `classIndex: 1.5`; `suppressIoU: 0`; `suppressIoU: 1.2`; a missing `inputSize`; `file: 'Detector'` (collides with the fish detector ignoring case); `file: 'CLASSIFIER'`; `file: '../x'`.
  - `peopleDetectorFor`: the config for `coreml` when its zip is listed; null for `onnx` when only the Core ML zip is listed; null when the block is absent.
  - `supportsEngine does not need the people model`: true for an engine whose people zip is not listed.
- [ ] **Step 2: Run** `flutter test test/features/species_id/domain/species_pack_manifest_people_test.dart`. Expected: fails to compile, `peopleDetector` is not defined.
- [ ] **Step 3: Implement.** In the part file, `PeopleDetectorConfig` and `(PeopleDetectorConfig?, String?) _peopleDetector(Map<String, Object?> root, List<DetectorConfig> detectors)`. It returns `(null, null)` when the key is absent, reads the detector fields with the existing `_detector`, accepts only `DetectorFormat.rfdetr`, and turns any `PackManifestException` into `(null, <its detail>)`. `classIndex` is a whole number of 0 or more; `suppressIoU` is above 0 and at most 1; the file must differ, ignoring case, from every detector's file and from `classifierStem`.
- [ ] **Step 4: Run the test file.** Expected: all pass. Also run `flutter test test/features/species_id/domain/species_pack_manifest_test.dart test/features/species_id/domain/entity_copy_with_test.dart`. Expected: pass unchanged.
- [ ] **Step 5: Commit** `feat(species-id): read an optional people detector from the pack manifest`.

### Task 2: The pack store

**Files:**
- Modify: `lib/features/species_id/data/pack/species_pack_store.dart`
- Test: `test/features/species_id/data/species_pack_store_people_test.dart`

**Interfaces:**
- Consumes: `SpeciesPackManifest.peopleDetectorFor(engine)`, `fileNamed`.
- Produces: `InstalledPack.peopleDetectorPath` (`String?`, in `props`, an optional constructor argument so existing constructions compile).

- [ ] **Step 1: Write the failing tests** against a store rooted in `Directory.systemTemp.createTemp`, with small real zips (see how `species_pack_store_test.dart` makes them):
  - `install unpacks the people model and exposes its path`: the path is inside `<pack>/detector-people/`, and the zip is gone.
  - `a pack without the block installs as before`: `peopleDetectorPath == null`.
  - `a people zip that will not unpack leaves the pack installed`: a corrupt zip; `install` returns a pack with `peopleDetectorPath == null` and its animal paths set.
  - `a pack installed by an older app is repaired on read`: write the pack folder by hand with the animal model folders unpacked and `detector-people.coreml.zip` still zipped; `installed()` returns a path, and the zip is gone.
  - `a leftover zip that does not match the manifest is not unpacked`: wrong SHA-256; path null; the pack is still returned.
  - `two reads while repairing unpack once` (Review Focus 3): `await Future.wait([store.installed(), store.installed()])`; both have the same non-null path.
  - `a repair that fails is not tried again in this store`: a corrupt leftover zip; two `installed()` calls; the second does not throw and returns null for the path.
  - `adoptManifest keeps the people path when the block stays, and drops it when the new manifest has none`.
- [ ] **Step 2: Run** the new test file. Expected: fails to compile, `peopleDetectorPath` is not defined.
- [ ] **Step 3: Implement.**
  - `install`: after the animal models and the classifier, unpack the people model when `peopleDetectorFor(engine)` is set, inside its own try: a failure is logged with `_log.warning`, removes the partial folder, and does not rethrow.
  - `_read`: `peopleDetectorPath` from `_model(Directory(p.join(dir.path, config.detector.file)))`.
  - `installed()`: when the pack read has a people config for this engine, no path, and the zip is on disk, call a private `_repairPeople(Directory dir, PeopleDetectorConfig config)` once per store (hold its `Future` in a field so concurrent callers share it), then read the pack again. `_repairPeople` checks the zip's size and SHA-256 against the manifest's entry before unpacking with `Isolate.run(() => unpackModelZip(...))`, deletes the zip after a good unpack, and never throws.
  - `adoptManifest`: derive the path again from the new manifest instead of copying it.
- [ ] **Step 4: Run** the new file and `flutter test test/features/species_id/data/species_pack_store_test.dart`. Expected: pass.
- [ ] **Step 5: Commit** `feat(species-id): unpack the people detector and repair a pack an older app installed`.

### Task 3: Models and result types

**Files:**
- Modify: `lib/features/species_id/domain/entities/vision_analysis.dart`, `lib/features/species_id/domain/entities/video_detections.dart`
- Test: `test/features/species_id/domain/vision_people_models_test.dart`

**Interfaces:**
- Produces:
  - `class VisionPeopleDetector extends Equatable { final VisionDetector detector; final int classIndex; final double suppressIoU; factory VisionPeopleDetector.fromConfig(PeopleDetectorConfig config, String path); Map<String, Object?> toChannel(); copyWith(...) }`. `toChannel()` is the detector's map plus `classIndex` and `suppressIoU`.
  - `VisionModels.peopleDetector` (`VisionPeopleDetector?`, in `props`); `VisionModels.fromManifest(..., String? peopleDetectorPath)` sets it when both the path and `manifest.peopleDetector` are present; `VisionModels withPeopleDetector(VisionPeopleDetector? value)`; `copyWith` keeps it; `toChannel()` has the key `peopleDetector` only when set.
  - `VisionAnalysis.people` (`List<DetectedBox>?`) and `VisionAnalysis.peopleFailure` (`String?`), both in `props`.
  - `FrameDetections.people` (`List<DetectedBox>?`, in `props`); `VideoDetections.peopleFailure` (`String?`, in `props`).

- [ ] **Step 1: Write the failing tests:** `fromManifest` with and without a path, and with a path but no block (null); `toChannel` with it (the nested map has `classIndex: 1`, `suppressIoU: 0.7`, `path`) and without it (no `peopleDetector` key); `withBoxLimit(1)` leaves `peopleDetector.detector.maxBoxes` at the pack's 12; two models differing only in `suppressIoU` are not equal; `copyWith()` keeps the people detector and `withPeopleDetector(null)` drops it; `VisionAnalysis` and `FrameDetections` default `people` to null and distinguish it from `const []` in equality.
- [ ] **Step 2: Run** the new file. Expected: fails to compile.
- [ ] **Step 3: Implement** the types above. `copyWith` on `VisionAnalysis`, `FrameDetections` and `VideoDetections` keeps the new fields; give each a `withPeople(...)` that can set null, as `withPeopleDetector` does.
- [ ] **Step 4: Run** the new file, `test/features/species_id/domain/vision_models_test.dart` and `test/features/species_id/domain/entity_copy_with_test.dart`. Expected: pass. If `entity_copy_with_test.dart` enumerates entity fields, add the new ones there.
- [ ] **Step 5: Commit** `feat(species-id): carry a people detector and its boxes in the engine types`.

### Task 4: Reading one class

**Files:**
- Modify: `lib/features/species_id/data/engines/onnx/pipeline/detector_reading.dart`
- Test: `test/features/species_id/data/onnx/people_reading_test.dart`

**Interfaces:**
- Produces: `List<PipelineBox> readPeople({required Float32List boxes, required Float32List logits, required int queries, required int classes, required int classIndex, required double scoreThreshold, required double suppressIoU, required int maxBoxes})`. Throws `RangeError` when `classIndex >= classes`.

The order is the spec's: score each query as the 32-bit sigmoid of its logit at `classIndex`, keep those at or over the threshold, clamp, best first, then `suppress(found, iou: suppressIoU, limit: maxBoxes)`.

- [ ] **Step 1: Write the failing tests,** with scores computed in the test as `1 / (1 + exp(-logit))` narrowed through a `Float32List`:
  - `scores the chosen class, not the best one`: three classes, a query whose logits are `[5, -2, 4]` with `classIndex: 1` scores `sigmoid(-2)` and is dropped at threshold 0.5; with `classIndex: 0` it is kept at `sigmoid(5)`.
  - `keeps a box at exactly the threshold`.
  - `clamps to the image and drops an empty box`.
  - `drops the weaker of two overlapping boxes at or over suppressIoU, and keeps both under it`.
  - `suppresses before it caps`: three boxes, the best two overlapping, `maxBoxes: 2` returns the first and the third.
  - `a NaN logit drops only that query` (Review Focus 2).
  - `an out-of-range classIndex throws RangeError`.
  - `readRfdetr is unchanged`: the existing best-over-classes result for the same input.
- [ ] **Step 2: Run** the new file. Expected: fails to compile, `readPeople` is not defined.
- [ ] **Step 3: Implement** `readPeople`, reusing `_float32`, `_clamped`, `_bestFirst` and `suppress`.
- [ ] **Step 4: Run** the new file and `test/features/species_id/data/onnx/detector_reading_test.dart`. Expected: pass.
- [ ] **Step 5: Commit** `feat(species-id): read one class of an RF-DETR output, for people`.

### Task 5: The ONNX pipeline

**Files:**
- Modify: `lib/features/species_id/data/engines/onnx/pipeline/onnx_pipeline.dart`
- Test: `test/features/species_id/data/onnx/onnx_pipeline_people_test.dart`

**Interfaces:**
- Consumes: `readPeople`, `VisionModels.peopleDetector`.
- Produces:
  - `OnnxPipeline({required models, required detectors, required classifier, ModelRunner? people, String? peopleFailure})`. `people` is the opened people model; `peopleFailure` is why it could not be opened.
  - `PipelineResult.people` (`List<PipelineBox>?`) and `PipelineResult.peopleFailure` (`String?`); `analysis.people` and `analysis.peopleFailure` carry the same, mapped to `DetectedBox`.
  - `class FrameBoxes { final List<PipelineBox> boxes; final List<PipelineBox>? people; final String? peopleFailure; }` and `FrameBoxes detectFrame(RgbaImage frame)` (it returned `List<PipelineBox>`).
  - `String? get peopleFailure` on the pipeline.

- [ ] **Step 1: Write the failing tests** with stand-in `ModelRunner`s, as `onnx_pipeline_test.dart` does:
  - `people are returned beside the animals for a photo`, and `for a frame`.
  - `the animal result is identical with and without a people runner`: `detections`, `detectorBoxes` and `mergedBoxes` equal.
  - `no people detector gives null, not empty`.
  - `a people runner that finds nobody gives an empty list`.
  - `a people runner that throws leaves the animals intact`: `people == null`, `peopleFailure` is not empty, `detections` as without it.
  - `a failed people runner is not run again`: the runner counts its calls; after one failure, two more `analyze` calls leave the count at 1.
  - `a people runner that could not be opened is never run`: constructed with `people: null, peopleFailure: 'will not open'`; the result carries that reason.
  - `a classIndex outside the model's classes is a failure, not a crash`.
- [ ] **Step 2: Run** the new file. Expected: fails to compile.
- [ ] **Step 3: Implement.** Draw the people input with the same `CanvasDrawer` (the square, no letterbox). Run people after the animal detectors; catch every failure of the people run (`on Object`), record its text once in a field and return null from then on.
- [ ] **Step 4: Run** the new file and `test/features/species_id/data/onnx/onnx_pipeline_test.dart`, fixing that file's `detectFrame` uses for the new return type. Expected: pass.
- [ ] **Step 5: Commit** `feat(species-id): run a people detector in the ONNX pipeline`.

### Task 6: The ONNX worker and engine

**Files:**
- Modify: `lib/features/species_id/data/engines/onnx/onnx_worker_core.dart`, `onnx_worker.dart`, `onnx_vision_engine.dart`
- Test: `test/features/species_id/data/onnx/onnx_worker_core_people_test.dart`, `test/features/species_id/data/onnx/onnx_vision_engine_people_test.dart`

**Interfaces:**
- Consumes: `OnnxPipeline(... people, peopleFailure)`, `FrameBoxes`.
- Produces: `OnnxWorkerCore.detect` and `OnnxWorkerHandle.detect` return `FrameBoxes`; the engine fills `VisionAnalysis.people`, `FrameDetections.people` and `VideoDetections.peopleFailure`, and logs a people failure once per load.

- [ ] **Step 1: Write the failing tests.**
  - Worker core, with a stand-in `ModelOpener`: `opens the people model after the detectors and the classifier`; `the classifier is the classifier when a people model is open` (`deviceDescription` is the classifier's device, and an embed runs on the classifier runner); `a people model that will not open leaves the animals running` (`load` does not throw, `analyze` works, `peopleFailure` is set); `unload closes the people model`; `the same models after a people failure stay off` and `different models try again` (Review Focus 5).
  - Engine, with a stand-in worker: `a photo's people reach VisionAnalysis`; `a video's people reach each frame`; `a failure partway through a chunk` (Review Focus 4): frames before carry lists, frames after carry null, `peopleFailure` is set, every frame keeps its `boxes`; `the failure is logged once per load` (capture with the logger hook the existing engine tests use).
- [ ] **Step 2: Run** both new files. Expected: fail to compile.
- [ ] **Step 3: Implement.** In `_openOn`, open the detectors, then the classifier, then the people model inside its own try that turns an `OrtException` into `peopleFailure` instead of rethrowing. Build the pipeline from `opened.sublist(0, detectors)` and `opened[detectors]` rather than "the last one". `deviceDescription` reads the classifier's device.
- [ ] **Step 4: Run** both new files plus `onnx_worker_core_test.dart`, `onnx_vision_engine_test.dart` and `onnx_vision_engine_video_test.dart` in that folder, fixing their stand-in workers for the new `detect` type. Expected: pass.
- [ ] **Step 5: Commit** `feat(species-id): report people from the ONNX engine for photos and video frames`.

### Task 7: The channel engine

**Files:**
- Modify: `lib/features/species_id/data/engines/channel_vision_engine.dart`
- Test: `test/features/species_id/data/channel_vision_engine_people_test.dart`

**Interfaces:**
- Consumes: the reply keys Task 8 sends: `people` (a list of `{x, y, width, height, score}`) and `peopleFailure` (text), on the `analyze` reply, on each `detectVideo` frame (`people`) and on the `detectVideo` reply (`peopleFailure`).

- [ ] **Step 1: Write the failing tests** with the mock method channel `channel_vision_engine_test.dart` sets up: `load sends the people detector`; `load without one sends no peopleDetector key`; `a photo's people are decoded`; `an absent people key reads as null and an empty list as empty`; `a video frame's people are decoded`; `peopleFailure is decoded and logged once per load`.
- [ ] **Step 2: Run** the new file. Expected: fails.
- [ ] **Step 3: Implement** the decoding and the once-per-load log (reset in `load`).
- [ ] **Step 4: Run** the new file and `test/features/species_id/data/channel_vision_engine_test.dart`. Expected: pass.
- [ ] **Step 5: Commit** `feat(species-id): decode people from the Core ML engine's replies`.

### Task 8: The Core ML engine

**Files:**
- Modify: `packages/submersion_vision/darwin/Classes/VisionPipeline.swift`, `packages/submersion_vision/darwin/Classes/VideoScanner.swift`

**Interfaces:**
- Consumes: the `peopleDetector` map from `VisionModels.toChannel()`.
- Produces, in `VisionPipeline.swift`:
  - `struct PeopleDetectorSettings: Equatable { let detector: DetectorSettings; let classIndex: Int; let suppressIoU: Double }`, and `VisionModelSettings.people: PeopleDetectorSettings?` with `peopleProblem: String?` for a map that cannot be read (it does not throw).
  - `func detectPeople(in image: CGImage) -> [Box]?`: nil when no people model is loaded or it has failed; never throws.
  - `var peopleFailure: String?` (read-only outside).
  - `analyze` adds `people` (when looked) and `peopleFailure` (when set) to its reply.
- `VideoScanner.swift`: each frame map gains `people` when `detectPeople` returned a list; the reply gains `peopleFailure`.

- [ ] **Step 1: Implement.** The one-class read mirrors Task 4 exactly: `classIndex < classes` or fail; `score = 1 / (1 + exp(-scoreValues[q * classes + classIndex]))` as `Float`; threshold; clamp; best first; then the existing `Self.merge([found], iou: suppressIoU, limit: maxBoxes)`, which drops a box overlapping a kept one by `iou` or more. Share the output-finding and box-decoding code with `detect` rather than copying it. `load` opens the people model after the classifier inside `do/catch`; a failure sets `peopleFailure` and leaves `people` nil. `unload` clears both.
- [ ] **Step 2: Compile the file alone,** as the pack pipeline does. Copy `~/repos/submersion-app/species-pack/vision_cli` to the scratchpad and build it against this branch's `VisionPipeline.swift` (read its build script for the exact `swiftc` line). Expected: it builds.
- [ ] **Step 3: Build the plugin in the app,** which also compiles `VideoScanner.swift`: `flutter build macos --debug` in the background under `timeout 1800`. Expected: `Built build/macos/Build/Products/Debug/Submersion.app`. Do not launch it.
- [ ] **Step 4: Commit** `feat(species-id): run a people detector in the Core ML pipeline`.

The behavioural check of this task is Task 10.

### Task 9: The flag, the callers and the scoring tool

**Files:**
- Modify: `lib/core/constants/feature_flags.dart`, `lib/features/species_id/data/services/media_identification_service.dart` (`_ensureLoaded`), `lib/features/species_id/presentation/providers/species_pack_controller.dart` (`_prepare`), `lib/features/species_id/data/engines/onnx/scoring_line.dart`, `tool/species_vision_onnx/species_vision_onnx_test.dart`
- Test: `test/core/constants/diver_detection_flag_test.dart`, `test/features/species_id/data/media_identification_service_people_test.dart`, `test/features/species_id/data/onnx/scoring_line_test.dart` (add cases)

**Interfaces:**
- Produces: `bool get diverDetectionEnabled`, its test setter and `resetDiverDetectionEnabled()`, following `marineLifeIdEnabled`'s pattern in the same file; default from `bool.fromEnvironment('DIVER_DETECTION')`.
- The scoring line gains `people` (a list of `{x, y, w, h, score}`, present when the pipeline looked) and `peopleFailure`.
- The tool's request gains an optional `peopleDetector` path.

- [ ] **Step 1: Write the failing tests:** `the flag is off by default`; `with the flag off the service loads no people detector` and `with it on it loads the pack's` (assert on `FakeEngine.loads.last.peopleDetector`, with a pack fixture that has `peopleDetectorPath`; put the override back in `addTearDown`); `the scoring line carries people when looked`, `omits them when not`, and `carries the failure`.
- [ ] **Step 2: Run** the three files. Expected: fail.
- [ ] **Step 3: Implement.** Both callers pass `peopleDetectorPath: diverDetectionEnabled ? pack.peopleDetectorPath : null`. Add the people path to the service's load key, so turning the flag in a test reloads.
- [ ] **Step 4: Run** the three files, `test/features/species_id/data/media_identification_service_test.dart` and `test/features/species_id/presentation/species_pack_controller_test.dart`. Expected: pass.
- [ ] **Step 5: Commit** `feat(species-id): gate diver detection behind a build flag, off by default`.

### Task 10: The cross-engine check

Scratch work only; nothing from it is committed except the numbers, which go in the pull request.

- [ ] **Step 1: Convert the weights** already in the scratchpad (`weights/checkpoint_best_regular.pth`) to Core ML and ONNX with the pack pipeline's own exporters (`models.py`: `model.export(format="coreml", coreml_precision="float16")` and the ONNX path with `weights_to_float16`), loading the model as `RFDETRNano(pretrain_weights=...)`.
- [ ] **Step 2: Write a scratch manifest** that is a copy of the installed pack's with the `peopleDetector` block added: `inputSize` 384, the model's `mean` and `std`, `scoreThreshold` 0.3, `maxBoxes` 12, `classIndex` 1, `suppressIoU` 0.7.
- [ ] **Step 3: Run the three** over the 78 photos in `~/repos/submersion-app/species-pack/build/species_accuracy_work/photos/commons_*.jpg`: the scratch copy of the Swift vision tool (taught to pass the block through and print `people`), the Dart tool from Task 9, and the original model in PyTorch with the same threshold and no suppression.
- [ ] **Step 4: Compare** with a scratch script, at the spec's bar: against the original model, each engine's boxes with `suppressIoU: 1` (no suppression short of identical boxes) are the same boxes matched at IoU 0.9 or more, with the largest score difference reported; Swift against Dart at `suppressIoU: 0.7` are the same boxes by the same measure. Expected: every photo passes. A photo that fails is investigated and fixed in Tasks 4 to 8 before going on.
- [ ] **Step 5: Record** the counts and the largest score difference for the pull request.

### Task 11: The developer guide and final checks

**Files:**
- Modify: `docs/developer/species-identification.md`

- [ ] **Step 1: Document** in "The manifest": the `peopleDetector` block, its fields, that it never fails the pack, that it is outside `detectorSetId`, and the leftover-zip repair. In "Where it is on": the `DIVER_DETECTION` flag and that it is off. In "How it fits together": the one-class reading and where it lives on each engine, and that `people` null means did not look.
- [ ] **Step 2: Run** `python3.14 scripts/checks/check_docs_links.py`, `dart format .` and `flutter analyze`. Expected: clean.
- [ ] **Step 3: Commit** `docs(species-id): document the people detector block and its flag`.
