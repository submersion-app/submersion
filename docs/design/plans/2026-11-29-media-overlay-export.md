# Export with Overlays Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task (inline, in this session). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** An Export with overlays sheet that writes a photo or video with the dive computer face, the mini dive profile and the species names drawn into its pixels, from the media viewer and the library selection.

**Architecture:** Dart renders every overlay piece with the viewer's own widgets into small PNG sprites and works out where each sits over time (an `OverlayTimeline`). Photos are composited in Dart (the existing corrected-photo isolate). Videos go through the existing `ColorEncoder.encodeWithColor`, which gains an overlay timeline and an output short side; each platform blends the sprites inside its existing colour stage, in the SDR-relative sRGB-encoded domain the colour matrix already works in, which puts an HDR overlay at reference white for free.

**Tech Stack:** Flutter/Dart (Riverpod, SharedPreferences, share_plus, gal, file_picker), Swift + Core Image (Apple), Kotlin + Media3 (Android), C++ + Media Foundation (Windows).

**Spec:** `docs/design/specs/2026-11-29-media-overlay-export-design.md`

## Global Constraints

- Never modify or delete the diver's original file; outputs go to the share temp folder (`shareTempFileFor` / `writeShareTempFile`).
- People face boxes and names are never exported.
- Species names exported: `TrackLabelKind.accepted` (confirmed and unconfirmed tags) and `TrackLabelKind.confident` only; never `suggestion`, never unnamed `dot`.
- The export's species rule ignores the viewer's `LabelMode` (including `off`); gated by `marineLifeLabelsShown` like the viewer.
- Resolution choices: Original, 1080p, 720p, matched on the short side, never upscaled, even dimensions.
- Overlay size factors: Small 0.75, Medium 1.0, Large 1.4, against a reference frame whose short side is 720 logical px (Task 5 ruling; the spec was updated to match).
- Positions are fractions of the movable range (0,0 top-left inset, 1,1 bottom-right inset), inset 12 reference px, as `DraggablePerdixOverlay`.
- Export choices are device-local SharedPreferences keys, separate from `perdix_overlay_x/y`; the viewer's position seeds the first export only.
- Linux: photos only; video export hidden there. Connector (Lightroom) videos cannot be exported.
- Output names: `<original basename>-overlay.jpg` / `<original basename>-overlay.mp4`.
- UI: tokens from `docs/developer/ui-conventions.md`, no literals; every string in `lib/l10n/arb/app_en.arb` (other ARBs per the l10n flow); units from the active diver.
- Never use the em-dash character anywhere (code, comments, docs, commits).
- Local test runs: only the test files written or changed, by path (the pre-push hook runs the rest).

## Review Focus

1. A 10 minute 4K clip: sprite memory stays bounded (native loads sprites lazily and drops those no longer active); the Dart side writes sprites to files rather than holding them. Test: the timeline builder for a 600 s clip produces at most one sprite per distinct face second and placements whose sprite files exist (Task 6).
2. A rotated (portrait phone) clip: the overlay lands upright where the preview put it. Test: the encode integration case "rotated 90 h264 overlay" checks the marker pixel at the display-space rect (Task 3).
3. An HDR (PQ, HLG) clip: the overlay's white comes out at SDR reference white, not 10,000 nits. Test: integration verify checks the overlay pixel's decoded luminance near 203 nits (Task 3).
4. A clip whose first seconds are before the dive starts or after it ends (capture time outside the profile): the face and profile sprites are simply absent for those seconds, never a crash or a frozen face. Test in Task 6.
5. A library selection mixing photos, videos, items without dives and connector videos: each item gets only the layers it has; skipped items are counted in the result message. Test in Task 9.

---

### Task 1: Overlay timeline in the transcoder package

**Files:**
- Create: `packages/submersion_transcoder/lib/src/overlay_timeline.dart`
- Create: `packages/submersion_transcoder/lib/src/mp4_display_size.dart`
- Modify: `packages/submersion_transcoder/lib/submersion_transcoder.dart` (exports)
- Modify: `packages/submersion_transcoder/lib/src/color_encoder.dart` (interface: optional `overlay`, `outputShortSide`)
- Modify: `packages/submersion_transcoder/lib/src/channel_transcode_engine.dart` (channel args)
- Test: `packages/submersion_transcoder/test/overlay_timeline_test.dart`, `packages/submersion_transcoder/test/mp4_display_size_test.dart`

**Interfaces:**
- Produces:
  - `class OverlayRect { const OverlayRect(this.left, this.top, this.width, this.height); final double left, top, width, height; OverlayRect lerp(OverlayRect to, double t); }`
  - `class OverlayKeyframe { const OverlayKeyframe(this.timeMs, this.rect); final int timeMs; final OverlayRect rect; }`
  - `class OverlaySprite { const OverlaySprite({required this.id, required this.path, required this.width, required this.height}); final int id; final String path; final int width, height; }` (path: a PNG with alpha at its final pixel size)
  - `class OverlayPlacement { OverlayPlacement({required this.spriteId, required this.startMs, required this.endMs, required List<OverlayKeyframe> keys}); OverlayRect rectAt(double ms); bool activeAt(double ms); }` (keys sorted; `activeAt` is `startMs <= ms < endMs`; `rectAt` interpolates linearly between keys around `ms`, holds the first before and the last after)
  - `class OverlayTimeline { OverlayTimeline({required this.sprites, required this.placements}); final List<OverlaySprite> sprites; final List<OverlayPlacement> placements; Map<String, Object> toChannel(); bool get isEmpty; }` channel shape: `{'sprites': [{'id','path','w','h'}], 'placements': [{'s': spriteId, 'a': startMs, 'b': endMs, 'k': [[t, l, top, w, h], ...]}]}`
  - `({int width, int height}) scaledOutputSize({required int width, required int height, int? shortSide})`: display size scaled so its short side is `shortSide` when smaller than the source's, rounded to even; otherwise the source size.
  - `Future<({int width, int height})?> readMp4DisplaySize(File file)`: tkhd width/height (16.16) of the first video track, swapped when the track matrix rotates by 90 or 270.
  - `ColorEncoder.encodeWithColor({..., OverlayTimeline? overlay, int? outputShortSide})`; the channel call adds `'overlay': overlay?.toChannel()` and `'shortSide': outputShortSide`.

- [ ] **Step 1: Write the failing tests**

```dart
test('rectAt interpolates between keys and holds at the ends', () {
  final p = OverlayPlacement(spriteId: 1, startMs: 0, endMs: 1000, keys: const [
    OverlayKeyframe(100, OverlayRect(0, 0, 10, 10)),
    OverlayKeyframe(300, OverlayRect(20, 40, 10, 10)),
  ]);
  expect(p.rectAt(50).left, 0);
  expect(p.rectAt(200).left, 10);
  expect(p.rectAt(200).top, 20);
  expect(p.rectAt(900).top, 40);
  expect(p.activeAt(1000), isFalse);
});
test('toChannel carries sprites and placements', () { /* shape above */ });
test('scaledOutputSize never upscales and keeps dimensions even', () {
  expect(scaledOutputSize(width: 3840, height: 2160, shortSide: 1080), (width: 1920, height: 1080));
  expect(scaledOutputSize(width: 1080, height: 1920, shortSide: 720), (width: 720, height: 1280));
  expect(scaledOutputSize(width: 1280, height: 720, shortSide: 1080), (width: 1280, height: 720));
  expect(scaledOutputSize(width: 1000, height: 563, shortSide: 360).height.isEven, isTrue);
});
test('readMp4DisplaySize swaps for a 90 degree matrix', () async { /* build a minimal moov with tkhd via the helpers the mp4_recording_info tests use, or a fixture in test/fixtures */ });
```

- [ ] **Step 2: Run them to see them fail**: `cd packages/submersion_transcoder && flutter test test/overlay_timeline_test.dart test/mp4_display_size_test.dart` (FAIL: undefined names)
- [ ] **Step 3: Implement** the types, `scaledOutputSize`, `readMp4DisplaySize` (reuse the moov walk in `mp4_recording_info.dart`), the interface and channel args. Engines that do not draw overlays (none after Tasks 2 to 4; Linux has no `ColorEncoder`) need nothing else.
- [ ] **Step 4: Run the tests**: same command, PASS
- [ ] **Step 5: Commit** `feat(transcoder): overlay timeline and output size for colour encodes`

### Task 2: Apple encoder draws the overlay and downscales

**Files:**
- Create: `packages/submersion_transcoder/darwin/Classes/OverlayCompositor.swift`
- Modify: `packages/submersion_transcoder/darwin/Classes/ColorEncoder.swift`, `SubmersionTranscoderPlugin.swift` (parse `overlay`, `shortSide`)

**Interfaces:**
- Consumes: the channel shape from Task 1.
- Produces: `final class OverlayCompositor { init(channel: [String: Any], displaySize: CGSize, storedSize: CGSize, transform: CGAffineTransform) throws; func image(atMs: Double) -> CIImage? }` returning one premultiplied RGBA `CIImage` with the stored frame's extent (sprites loaded with `CIImage(contentsOf:)` on first use, dropped when no active placement uses them; each rect mapped from display space into stored space through the inverse of the track's `preferredTransform`).

- [ ] **Step 1:** Extend the colour kernel with a second sampler: `kernel vec4 correct(__sample s, __sample ov, ...)`; in SDR mode `o = clamp(apply(c), 0, 1) * (1 - ov.a) + ov.rgb`; in PQ/HLG mode blend at the `k` stage (`k = k * (1 - ov.a) + ov.rgb`) before decoding back. With no overlay, pass a transparent image so the output is bit-identical to today (the existing integration cases prove it).
- [ ] **Step 2:** Downscale: when `shortSide` is set and smaller, the writer settings and the pixel buffer pool take `scaledOutputSize` (in stored orientation), and the source image is scaled with `CILanczosScaleTransform` before the kernel; the overlay compositor is built for the scaled sizes.
- [ ] **Step 3:** Verify with a scratch CLI as the video piece did (compile `ColorEncoder.swift` + `OverlayCompositor.swift` with `swiftc -O` and a FlutterStandardTypedData shim, run on a synthesized clip with one red 100x100 sprite at a known rect, extract a frame with ffmpeg, check the pixel). Record the command in the PR description.
- [ ] **Step 4: Commit** `feat(transcoder): Apple colour encoder draws overlays and downscales`

### Task 3: Encode integration cases for overlays and downscale

**Files:**
- Modify: `integration_test/helpers/color_encode_cases.dart`, `integration_test/helpers/color_encode_in_app.dart`, `tool/color_encode_it/prepare_test.dart`, `tool/color_encode_it/verify_test.dart`, `tool/color_encode_it/harness.dart`

**Interfaces:**
- Consumes: Task 1 types; the in-app test writes a solid white 64x64 PNG sprite and a solid red 64x64 sprite into the case folder.
- Produces: `overlayCases`: `h264 sdr overlay`, `hevc pq 10-bit overlay`, `hevc hlg 10-bit overlay`, `rotated 90 h264 overlay`, `h264 sdr 720p` (shortSide 720 on a 1920x1080 source). The overlay timeline: the white sprite fixed at display rect (32, 32, 64, 64) for the whole clip; the red sprite keyed from (200, 32) at 0 ms to (400, 32) at 2000 ms.

- [ ] **Step 1:** Add the cases and the verify checks: at 1000 ms the white sprite's centre pixel is white (SDR: Y within 3 of 235; PQ/HLG: decoded luminance within 10% of 203 nits); the red sprite's centre is at x = 300 +/- 2 display px; for the rotated case the checks run on the display-oriented frame (ffmpeg autorotate); the 720p case has 1280x720 and no overlay.
- [ ] **Step 2:** Run locally on macOS: `scripts/testing/run_color_encode_it.sh` (the integration target builds only the test entry point, not the app's startup, so it opens no database and starts no sync). Expected: all darwin cases PASS. Windows runs in CI (`color-encode-tests.yml`); Android by hand on an emulator (`scripts/testing/run_color_encode_it.sh android`).
- [ ] **Step 3: Commit** `test(transcoder): integration cases for overlays and downscaled encodes`

### Task 4: Android and Windows encoders draw the overlay and downscale

**Files:**
- Create: `packages/submersion_transcoder/android/src/main/kotlin/app/submersion/transcoder/OverlayTimeline.kt`
- Modify: `ColorTimelineEffect.kt`, `Media3ColorEncoder.kt`, `SubmersionTranscoderPlugin.kt`
- Create: `packages/submersion_transcoder/windows/overlay_blend.h`, `packages/submersion_transcoder/windows/overlay_blend.cpp`
- Modify: `packages/submersion_transcoder/windows/color_encoder.cpp`, `color_encoder.h`, `submersion_transcoder_plugin.cpp`, `CMakeLists.txt`

**Interfaces:**
- Consumes: the channel shape from Task 1.
- Android produces: `OverlayTimeline.parse(Map<*, *>)`, `activeAt(ms): List<Pair<Int, RectF>>`; the shader samples an overlay texture (a frame-sized RGBA FBO redrawn with textured quads only when the active set or any rect changed since the last frame) and blends it at the same stage as Apple (SDR: after `apply`; HDR: at `k`). Downscale with `Presentation.createForWidthAndHeight(w, h, LAYOUT_SCALE_TO_FIT)` from `scaledOutputSize` mirrored in Kotlin. The overlay is laid out in the frame orientation Media3 hands the effect (confirm rotation handling against the rotated case).
- Windows produces: `struct OverlaySprite { int id; std::wstring path; int w, h; }`, `struct OverlayPlacement { ... RectAt(double ms) const; }`, `void BlendOverlay(uint8_t* frame, int stride, int w, int h, bool tenBit, Transfer transfer, const std::vector<ActiveSprite>&)`: sprites decoded with WIC on first use (premultiplied BGRA), converted per pixel to the frame's encoded R'G'B' domain the matrix code already uses, blended per pixel for luma and per 2x2 block for chroma; rects rotated into stored orientation like Apple. Downscale through the source reader's advanced video processing (`MF_SOURCE_READER_ENABLE_ADVANCED_VIDEO_PROCESSING` with the output type's `MF_MT_FRAME_SIZE`), falling back to `TranscodeUnsupportedException` when the reader refuses.

- [ ] **Step 1:** Android: implement; run `scripts/testing/run_color_encode_it.sh android` on an emulator with the overlay cases. Expected: SDR cases PASS, HDR reported unsupported (as today).
- [ ] **Step 2:** Windows: implement; CI's `Colour encode (Windows)` job runs the same cases. Expected: PASS.
- [ ] **Step 3: Commit** `feat(transcoder): Android and Windows colour encoders draw overlays and downscale`

### Task 5: Export choices, layout maths and preferences

**Files:**
- Create: `lib/features/media/domain/overlay_export/overlay_export_choices.dart`
- Create: `lib/features/media/domain/overlay_export/overlay_layout.dart`
- Create: `lib/features/media/presentation/providers/overlay_export_choices_provider.dart`
- Modify: `lib/features/settings/presentation/providers/settings_providers.dart` (SettingsKeys only)
- Test: `test/features/media/domain/overlay_export/overlay_layout_test.dart`, `test/features/media/presentation/providers/overlay_export_choices_provider_test.dart`

**Interfaces:**
- Produces:
  - `enum OverlaySize { small(0.75), medium(1.0), large(1.4); final double factor; }`
  - `enum ExportResolution { original(null), p1080(1080), p720(720); final int? shortSide; }`
  - `class OverlayExportChoices extends Equatable { final bool face, profile, species; final OverlaySize size; final ExportResolution resolution; final Offset faceFraction, profileFraction; copyWith(...); }` defaults: all three on, medium, original, face `DraggablePerdixOverlay.defaultFraction`, profile `Offset(1, 1)`.
  - `class OverlayLayout { OverlayLayout(Size frame, OverlaySize size); double get scale; /* frame.shortestSide / 1080 * size.factor */ Rect place(Offset fraction, Size logicalSize); /* inset 12 * scale, movable range = frame minus inset minus scaled size */ }`
  - `overlayExportChoicesProvider`: `StateNotifierProvider<OverlayExportChoicesNotifier, OverlayExportChoices>` with `SerialPreferenceWrites`; keys `overlay_export_face`, `overlay_export_profile`, `overlay_export_species`, `overlay_export_size`, `overlay_export_resolution`, `overlay_export_face_x`, `overlay_export_face_y`, `overlay_export_profile_x`, `overlay_export_profile_y`. When `overlay_export_face_x` is absent, the face starts at `perdix_overlay_x/y` if set.

- [ ] **Step 1: Failing tests**: `place` at (0,0) gives the inset corner and at (1,1) the opposite inset corner for a 1920x1080 frame at medium (scale 1.0) and a 1080x1920 frame at large (scale 1.4); the notifier round-trips every field and seeds the face from `perdix_overlay_x/y` only when its own keys are absent, and writing it never changes `perdix_overlay_x`.
- [ ] **Step 2: Run**: `flutter test test/features/media/domain/overlay_export/overlay_layout_test.dart test/features/media/presentation/providers/overlay_export_choices_provider_test.dart` (FAIL)
- [ ] **Step 3: Implement**; **Step 4: Run** (PASS); **Step 5: Commit** `feat(media): export choices and overlay layout`

### Task 6: Overlay sprites and the timeline builder

**Files:**
- Create: `lib/features/media/presentation/export/overlay_sprite_renderer.dart`
- Create: `lib/features/media/domain/overlay_export/face_second_runs.dart`
- Create: `lib/features/media/domain/overlay_export/species_label_runs.dart`
- Create: `lib/features/media/presentation/export/overlay_timeline_builder.dart`
- Create: `lib/features/media/presentation/providers/perdix_resolver_provider.dart`
- Modify: `lib/features/media/presentation/pages/media_viewer_perdix.dart` (build through the shared function)
- Modify: `lib/features/media/presentation/widgets/perdix_overlay/perdix_face_resolver.dart` (`PerdixFaceData` gains `==`/`hashCode` if it has none)
- Test: `test/features/media/domain/overlay_export/face_second_runs_test.dart`, `test/features/media/domain/overlay_export/species_label_runs_test.dart`, `test/features/media/presentation/export/overlay_timeline_builder_test.dart`

**Interfaces:**
- Consumes: Task 1 types, Task 5 `OverlayLayout`, `PerdixFaceResolver`, `labelsAt`/`photoLabels`/`smoothedBoxAt`, `TrackLabelGeometry`, `TrackPill`, `TrackDot`, `TrackLine`, `MiniDiveProfileOverlay`, `PerdixFace`.
- Produces:
  - `Future<ui.Image> renderOverlayWidget(Widget child, {required Size logicalSize, required double pixelRatio, required Locale locale, required ThemeData theme})`: off-screen `RenderView` + `BuildOwner` + `PipelineOwner`, wrapped in `MediaQuery`, `Directionality`, `Localizations` (the app's delegates) and `Theme`.
  - `List<FaceRun> faceSecondRuns({required int clipMs, required int baseElapsedSeconds, required Object? Function(int elapsedSecond) keyAt})` where `FaceRun { int startMs, endMs, elapsedSecond; }`: consecutive seconds with equal non-null keys merge; null keys (no data at that second) give no run.
  - `List<LabelRun> speciesLabelRuns({required List<MediaIdentification> shown, required Set<String> unconfirmedSpeciesIds, required int clipMs, required Rect frame, int stepMs = 100})` where `LabelRun { String identificationId; TrackLabelKind kind; String nameKey; List<LabelKey> keys; int startMs, endMs; }` and `LabelKey { int ms; Rect pill; Offset dot; Rect line; }`; kinds other than `accepted` and `confident` dropped; a new run starts when `pillBelow` flips or the label disappears for a step.
  - `perdixResolverProvider`: `FutureProvider.autoDispose.family<PerdixFaceResolver?, String>` (dive id) reading the same providers as `_perdixResolverFor`, via one shared `buildPerdixResolver(...)` the viewer extension also calls.
  - `Future<OverlayTimeline> buildOverlayTimeline(WidgetRef ref, MediaItem item, OverlayExportChoices choices, {required Size outputSize, required Directory spriteDir, int clipMs = 0, void Function(double)? onProgress})`: photos call it with `clipMs: 0` and get one placement per piece.

- [ ] **Step 1: Failing tests**:
  - `faceSecondRuns` merges equal seconds, splits on change, and gives no run for seconds whose key is null (before the dive, after it, Review Focus 4).
  - `speciesLabelRuns` drops `suggestion` and `dot` kinds; keeps an unconfirmed `accepted`; keys every 100 ms; starts a new run on a flip; ends a run across a track gap.
  - `buildOverlayTimeline` for a 600 s synthetic clip with a face whose key changes every 2 s writes at most 300 face sprite files, each placement's sprite file exists, and the face rect equals `OverlayLayout.place(choices.faceFraction, ...)` (Review Focus 1).
- [ ] **Step 2: Run**: `flutter test test/features/media/domain/overlay_export/face_second_runs_test.dart test/features/media/domain/overlay_export/species_label_runs_test.dart test/features/media/presentation/export/overlay_timeline_builder_test.dart` (FAIL)
- [ ] **Step 3: Implement.** Sprites render in batches that yield (`await Future<void>.delayed(Duration.zero)` between batches) and are written as PNG into `spriteDir`; identical face and profile seconds reuse one sprite; one pill sprite per `(nameKey, kind)`; the dot and the line are one sprite each (the line a 2 px wide white image stretched by its rect).
- [ ] **Step 4: Run** (PASS) plus the viewer's existing Perdix test file(s) touched by the refactor
- [ ] **Step 5: Commit** `feat(media): render export overlays and build their timeline`

### Task 7: Photo export

**Files:**
- Modify: `lib/features/media/data/services/corrected_photo_encoder.dart` (optional sprites blended after the matrix)
- Create: `lib/features/media/presentation/export/photo_overlay_export.dart`
- Test: `test/features/media/data/services/corrected_photo_encoder_overlay_test.dart`

**Interfaces:**
- Produces: `encodeCorrectedPhoto({..., List<PhotoOverlaySprite> overlay = const []})` where `PhotoOverlaySprite { Uint8List rgba; int width, height; Rect rect; }` (premultiplied, drawn in upright photo pixels); `Future<XFile?> exportPhotoWithOverlays(WidgetRef ref, MediaItem item, OverlayExportChoices choices)` writing `<basename>-overlay.jpg`.

- [ ] **Step 1: Failing test**: a 100x100 grey JPEG with a 10x10 opaque red sprite at (20, 20) encodes to a JPEG whose pixel (25, 25) is red within JPEG tolerance and (80, 80) is unchanged; with identity matrix the overlay is still applied.
- [ ] **Step 2: Run**: `flutter test test/features/media/data/services/corrected_photo_encoder_overlay_test.dart` (FAIL)
- [ ] **Step 3: Implement**; **Step 4: Run** (PASS); **Step 5: Commit** `feat(media): export photos with overlays`

### Task 8: Video export and the export flow

**Files:**
- Create: `lib/features/media/presentation/export/video_overlay_export.dart`
- Create: `lib/features/media/presentation/export/overlay_export_flow.dart`
- Create: `lib/features/media/presentation/export/overlay_export_save.dart`
- Modify: `lib/features/media/presentation/helpers/media_share_helper.dart` (`runShareFlow` gains an optional `deliver` callback, default the share sheet)
- Test: `test/features/media/presentation/export/overlay_export_flow_test.dart`, `test/features/media/presentation/export/overlay_export_save_test.dart`

**Interfaces:**
- Consumes: Tasks 1, 5, 6, 7; `videoShareTimelineFor` (identity `ColorTimeline` when it returns null), `videoFileAccessProvider`, `colorEncoderProvider`, `shareTempFileFor`, `deleteShareCopies`.
- Produces:
  - `enum OverlayExportDestination { share, save }`
  - `Future<bool> exportWithOverlays(BuildContext context, WidgetRef ref, List<MediaItem> items, OverlayExportChoices choices, OverlayExportDestination destination, {Rect? anchor})`
  - `Future<int> saveExportedFiles(List<XFile> files)`: `Gal.putImage` / `Gal.putVideo` with album `Submersion` on iOS, Android and macOS; on Windows and Linux one save dialog for a single file, a folder picker for several.
  - The result snackbar names exported and skipped counts: `media_overlayExport_done(exported, skipped)`.

- [ ] **Step 1: Failing tests**: a mixed selection (photo with dive, video with dive, photo without dive, connector video) with a fake encoder exports three files and reports one skipped (Review Focus 5); cancel deletes written copies; a failed video encode is reported and the rest carry on; `save` on a desktop host calls the save dialog seam, on a phone host the gal seam.
- [ ] **Step 2: Run**: `flutter test test/features/media/presentation/export/overlay_export_flow_test.dart test/features/media/presentation/export/overlay_export_save_test.dart` (FAIL)
- [ ] **Step 3: Implement**; **Step 4: Run** (PASS) plus `test/features/media/presentation/helpers/` share-flow test files that cover `runShareFlow`; **Step 5: Commit** `feat(media): export videos with overlays and save or share them`

### Task 9: The Export with overlays sheet

**Files:**
- Create: `lib/features/media/presentation/export/overlay_export_sheet.dart`
- Create: `lib/features/media/presentation/export/overlay_export_preview.dart`
- Create: `lib/features/media/domain/overlay_export/layer_availability.dart`
- Modify: `lib/l10n/arb/app_en.arb` (and the generated l10n per the project flow)
- Test: `test/features/media/domain/overlay_export/layer_availability_test.dart`, `test/features/media/presentation/export/overlay_export_sheet_test.dart`

**Interfaces:**
- Produces:
  - `enum LayerUnavailable { noDive, notPositioned, noProfile, notAnalysed, noNames }` and `({LayerUnavailable? face, LayerUnavailable? profile, LayerUnavailable? species, ScanProgress? scan}) layerAvailability(...)` (pure, from the item, its dive, its enrichment and its identifications).
  - `Future<void> showOverlayExportSheet(BuildContext context, WidgetRef ref, List<MediaItem> items, {Rect? anchor})`: bottom sheet below the desktop breakpoint, dialog above it.
- Strings (English): "Export with overlays", "Layers", "Dive computer", "Dive profile", "Species names", "Overlay size", "Small", "Medium", "Large", "Resolution", "Original", "1080p", "720p", "Save", "Share", "No dive linked", "Not matched to the dive profile", "No dive profile", "Not analysed for species", "No species named", "Scanned {done} of {total}", "Video export isn't available on Linux", "{exported} exported, {skipped} skipped".

- [ ] **Step 1: Failing tests**: availability per reason; the sheet disables a layer with its reason; for a selection a layer is enabled when any item has it; the Resolution row shows only with a video; dragging the face in the preview updates `faceFraction` and persists it; Save and Share call `exportWithOverlays` with the destination; on a Linux host a video-only selection shows the Linux message and no Save/Share.
- [ ] **Step 2: Run**: `flutter test test/features/media/domain/overlay_export/layer_availability_test.dart test/features/media/presentation/export/overlay_export_sheet_test.dart` (FAIL)
- [ ] **Step 3: Implement.** The preview shows the item with its colour correction (photos via the viewer's corrected image; videos a still frame at the scrubber position from the existing frame extractor), overlays drawn with the same widgets at the preview's scale, face and profile in dashed outlines and draggable; species pills not draggable.
- [ ] **Step 4: Run** (PASS); **Step 5: Commit** `feat(media): Export with overlays sheet`

### Task 10: Entry points

**Files:**
- Modify: `lib/features/media/presentation/widgets/media_viewer_toolbar.dart` (action `export_overlays`, icon `Icons.layers_outlined`, priority 7, hidden for connector videos and videos on Linux)
- Modify: `lib/features/media/presentation/pages/media_viewer_actions.dart`, `media_viewer_page.dart` (wire `onExportOverlays`)
- Modify: `lib/features/media/presentation/widgets/media_selection_bar.dart` (BulkAction `export_overlays`, after Share)
- Test: the existing toolbar and selection bar test files (add cases)

- [ ] **Step 1: Failing tests**: the toolbar lists Export with overlays for a photo and for a local video, not for a connector video, and not for a video on a Linux host; the selection bar lists it and its outcome is `completed` when the sheet exported at least one file.
- [ ] **Step 2: Run** the two test files by path (FAIL); **Step 3: Implement**; **Step 4: Run** (PASS)
- [ ] **Step 5: Commit** `feat(media): open Export with overlays from the viewer and the library selection`

### Task 11: The viewer's mini profile follows video playback

**Files:**
- Modify: `lib/features/media/presentation/widgets/mini_dive_profile_overlay.dart` (`PositionedMiniProfileOverlay` gains `Listenable? playback` and `Duration Function()? positionGetter`; with them, an `AnimatedBuilder` rebuilds only the chart with elapsed `photoElapsedSeconds + position.inSeconds` and the depth interpolated at that second)
- Modify: `lib/features/media/presentation/pages/media_viewer_page.dart` (pass the video controller for videos)
- Test: `test/features/media/presentation/widgets/mini_dive_profile_overlay_test.dart`

- [ ] **Step 1: Failing test**: with a fake `ValueNotifier` playback at 0 s and then 30 s, the marker's elapsed second moves from base to base + 30 and the depth label changes to the profile's depth there; without playback (photos) it stays at the base.
- [ ] **Step 2: Run** (FAIL); **Step 3: Implement**; **Step 4: Run** (PASS)
- [ ] **Step 5: Commit** `feat(media): mini profile marker follows video playback in the viewer`

### Task 12: Verification and screenshots

- [ ] **Step 1:** `dart format .`, `flutter analyze`, and every test file touched by the plan, by path.
- [ ] **Step 2:** macOS encode integration (`scripts/testing/run_color_encode_it.sh`), Android on an emulator (`scripts/testing/run_color_encode_it.sh android`); Windows via CI.
- [ ] **Step 3:** After screenshots as widget goldens (Eric's chosen route): the sheet (photo, video, selection; phone and desktop width; light and dark), the toolbar overflow with the new action, the selection bar, a composited photo export, and a frame from an exported clip; before shots of the toolbar and selection bar taken before Task 10.
