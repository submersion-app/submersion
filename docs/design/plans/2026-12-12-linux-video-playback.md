# Linux Video Playback and Video Scanning Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task (native, in one session). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Videos play in the media viewer on Linux through media_kit, the
features gated off only for want of a player turn on, and videos are scanned
for marine life on Linux when `ffmpeg` is installed.

**Architecture:** `video_player_media_kit` is registered as `video_player`'s
backend on Linux only, in both the main app and the pop-out window
bootstraps. A Dart `FfmpegFrameReader` implements the ONNX engine's
`FrameReader` seam by piping raw RGBA frames out of the `ffmpeg` CLI. A
cached `ffmpeg` presence flag in `feature_flags.dart` feeds `visionVideoRuns`
on Linux. Packaging picks up libmpv through the soname map.

**Tech Stack:** Flutter, `video_player` ^2.10.1, `video_player_media_kit`
^2.0.0, `media_kit_libs_linux` ^1.2.1, libmpv (`libmpv.so.2`), `ffmpeg` /
`ffprobe` CLI, Riverpod.

**Spec:** `docs/design/specs/2026-12-12-linux-video-playback-design.md`

## Global Constraints

- Linux only: iOS, Android, macOS, Windows and web keep their current players and behaviour.
- libmpv is a hard dependency on Linux; no Dart guard pretends otherwise.
- `MIMALLOC_USE_STATIC_LIBS` is OFF: no build-time download, allocator unchanged.
- `ffmpeg` stays optional: never a package dependency; without it, playback works and video scanning stays off with a hint.
- No FFmpeg library is linked; the frame reader shells out to `ffmpeg` / `ffprobe`.
- New strings go into all 12 ARB files with real translations, then `flutter gen-l10n`; check the generated `app_localizations_de.dart` carries the German text.
- Paths built with `p.join`; temp space through `Directory.systemTemp`.
- A test that changes process-wide state (the ffmpeg flag, `VideoPlayerPlatform.instance`) restores it in `addTearDown`.
- No em-dashes anywhere, including comments, docs and commit messages.

## Review Focus

1. A rotated phone video (rotation 90 or 270 in side data, or the legacy `rotate` tag): the frame reader reports the shown size, width and height swapped, and frames come out upright.
2. The engine asking `next` for an earlier time than the last frame it was given (a new chunk starting before the running decoder's position): the reader restarts the decoder at the new time instead of returning a later frame.
3. `ffmpeg` exits non-zero mid-stream, or a frame's bytes are short at EOF: the reader returns null at the end and `decode_failed` for a truncated frame, never a wrong-size `RgbaImage`.
4. `ffmpeg` installed after the app started: opening the species identification page turns video scanning on without a restart.
5. The pop-out viewer window on Linux plays videos too (it has its own bootstrap).

---

### Task 1: Dependencies and compatibility spike

**Files:**
- Modify: `pubspec.yaml` (next to `video_player_win`, lines 66-69)
- Modify: `linux/CMakeLists.txt` (before the generated plugins include)

- [ ] **Step 1:** Add `video_player_media_kit: ^2.0.0` and `media_kit_libs_linux: ^1.2.1` under `video_player_win`, with a comment in the same style: no Linux player in `video_player`; this one plays through libmpv on Linux only (#5195).
- [ ] **Step 2:** In `linux/CMakeLists.txt`, before `include(flutter/generated_plugins.cmake)`, add `set(MIMALLOC_USE_STATIC_LIBS OFF CACHE BOOL "" FORCE)` with a comment saying why (no build-time download, the app keeps the system allocator).
- [ ] **Step 3:** Run `flutter pub get`. Expected: resolves with no override. If it does not resolve, or `video_player_media_kit`'s `VideoPlayerPlatform` lacks `setMixWithOthers`, `setVolume`, `setPlaybackSpeed`, `setLooping` or `seekTo` (read its source in the pub cache), stop using it: write `lib/core/media/media_kit_video_player.dart`, an adapter `class MediaKitVideoPlayer extends VideoPlayerPlatform` over `media_kit`'s `Player` and `media_kit_video`'s `VideoController`, with its own test, and register that in Task 2 instead.
- [ ] **Step 4:** Run `flutter analyze`. Expected: no issues.
- [ ] **Step 5:** In the background, run `timeout 1800 flutter build macos --debug` to confirm media_kit's plugins do not break the macOS build. Expected: `Built build/macos/...`. (iOS, Android, Windows and Linux are proven by CI.)
- [ ] **Step 6:** Commit `build(media): add media_kit for Linux video playback`.

### Task 2: Register the Linux player in both bootstraps

**Files:**
- Create: `lib/core/bootstrap/linux_video_player.dart`
- Modify: `lib/core/bootstrap/app_bootstrap_io.dart` (after `WidgetsFlutterBinding.ensureInitialized()`, line 28)
- Modify: `lib/core/bootstrap/pop_out_bootstrap_io.dart` (after `ensureInitialized()` in `runPopOutApp`, line 51)
- Test: `test/core/bootstrap/linux_video_player_test.dart`

**Interfaces:**
- Produces: `void registerLinuxVideoPlayer({bool? linux, void Function()? register})`. `linux` defaults to `!kIsWeb && HostPlatform.isLinux`; `register` defaults to `() => VideoPlayerMediaKit.ensureInitialized(linux: true)`.

- [ ] **Step 1: Write the failing tests**
  - `registers on Linux`: `registerLinuxVideoPlayer(linux: true, register: () => calls++)`; expect `calls == 1`.
  - `does nothing elsewhere`: `linux: false`; expect `calls == 0`.
- [ ] **Step 2:** Run `flutter test test/core/bootstrap/linux_video_player_test.dart`. Expected: FAIL, file missing.
- [ ] **Step 3:** Implement it, and call `registerLinuxVideoPlayer()` from both bootstraps. Doc comment: the pop-out window is its own engine, so it registers too.
- [ ] **Step 4:** Re-run the test. Expected: PASS.
- [ ] **Step 5:** Commit `feat(media): play videos on Linux through media_kit`.

### Task 3: Turn on what playback gates

**Files:**
- Modify: `lib/core/constants/feature_flags.dart:98-103` (`videoLabelsShown`), `:134-142` (`visionVideoRuns`), plus the comment at `:136`
- Modify: `lib/features/media/presentation/widgets/people_tags/people_tag_viewer_mixin.dart:25-46` (`canPlaceSpot`)
- Modify: `test/helpers/global_test_defaults.dart` (`applyGlobalTestDefaults`)
- Test: `test/core/constants/marine_life_flag_test.dart`, `test/features/media/presentation/widgets/people_tags/people_tag_mode_test.dart`

**Interfaces:**
- Produces, in `feature_flags.dart`:
  - `bool linuxFfmpegFound = false;` (set by Task 4's probe; read by `visionVideoRuns` on Linux)
  - `@visibleForTesting void resetLinuxFfmpegFound()` (sets it false; called by `applyGlobalTestDefaults`)
  - `bool visionVideoRuns(TargetPlatform platform, {bool web = kIsWeb, bool? ffmpeg})`: Linux runs when `ffmpeg ?? linuxFfmpegFound`; other platforms unchanged.
  - `bool videoLabelsShown(TargetPlatform platform, {bool web = kIsWeb})`: true everywhere.
- Produces: `canPlaceSpot(MediaItem item, {required bool videoReady, required Size? imageSize})` (the `linux` parameter is removed).

- [ ] **Step 1: Write the failing tests**
  - `visionVideoRuns on Linux follows ffmpeg`: `visionVideoRuns(TargetPlatform.linux, web: false, ffmpeg: true)` is true, `ffmpeg: false` is false.
  - `visionVideoRuns on Linux reads the cached flag`: with `linuxFfmpegFound = true` and `addTearDown(resetLinuxFfmpegFound)`, `visionVideoRuns(TargetPlatform.linux, web: false)` is true.
  - Existing web and other-platform expectations stay.
  - `videoLabelsShown(TargetPlatform.linux, web: false)` is true.
  - In `people_tag_mode_test.dart`, replace the Linux exclusion case with `a ready video on Linux can place a spot`, asserting true (the platform now plays it).
- [ ] **Step 2:** Run both test files. Expected: FAIL.
- [ ] **Step 3:** Implement. Update every comment that says Linux has no video player, in these files and in `onnx_vision_engine.dart:522` and `media_identification_service.dart:174`.
- [ ] **Step 4:** Re-run both files. Expected: PASS.
- [ ] **Step 5:** Commit `feat(media): turn on video labels, tag boxes and scanning gates on Linux`.

### Task 4: ffmpeg frame reader and presence probe

**Files:**
- Create: `lib/features/species_id/data/engines/onnx/ffmpeg_frame_reader.dart`
- Create: `lib/features/species_id/data/engines/onnx/ffmpeg_process.dart` (the process seam and its `dart:io` implementation)
- Create: `lib/features/species_id/data/engines/onnx/ffmpeg_presence.dart`
- Modify: `lib/features/species_id/data/engines/onnx/onnx_vision_engine.dart:95-101` (default reader by platform)
- Modify: `lib/features/species_id/data/engines/onnx/frame_reader.dart:24-25` (doc: Linux reads through `ffmpeg`)
- Modify: `lib/core/bootstrap/app_bootstrap_io.dart` (start the probe on Linux, unawaited)
- Test: `test/features/species_id/data/onnx/ffmpeg_frame_reader_test.dart`, `test/features/species_id/data/onnx/ffmpeg_presence_test.dart`

**Interfaces:**
- Consumes: `FrameReader`, `VideoFrame`, `OpenedVideo`, `DeviceState` (`frame_reader.dart`); `RgbaImage(width, height, bytes)`; `VisionEngineException(code, message)`; `linuxFfmpegFound` (Task 3).
- Produces, in `ffmpeg_process.dart`:
  - `abstract interface class FfmpegProcess { Stream<List<int>> get stdout; Stream<String> get stderrLines; Future<int> get exitCode; void kill(); }`
  - `abstract interface class FfmpegLauncher { Future<FfmpegProcess> start(String executable, List<String> arguments); Future<({int exitCode, String stdout})> run(String executable, List<String> arguments); }`
  - `class SystemFfmpegLauncher implements FfmpegLauncher` over `Process.start` / `Process.run`; a missing executable (`ProcessException`) surfaces as `VisionEngineException('unsupported', 'ffmpeg not found')`.
- Produces: `class FfmpegFrameReader implements FrameReader { FfmpegFrameReader({FfmpegLauncher? launcher}); }`
- Produces: `Future<bool> refreshLinuxFfmpeg({FfmpegLauncher? launcher})`: runs `ffmpeg -version` and `ffprobe -version`, sets `linuxFfmpegFound` to whether both exit 0, and returns whether the value changed.
- `OnnxVisionEngine` uses `FfmpegFrameReader()` by default when its platform is Linux, `ChannelFrameReader()` otherwise.

Reader behaviour (the tests pin it, the builder picks the command lines):
- `open`: `ffprobe` JSON for the first video stream's width, height, rotation (side data `rotation`, else the `rotate` tag) and the format's duration. A 90 or 270 degree rotation swaps width and height. Non-zero exit or no video stream: `VisionEngineException('decode_failed', ...)`. Handles count up from 1.
- `next(handle, atOrAfterMs:, maxSide:)`: one running `ffmpeg` per handle decodes from a start time, scaled so the longer side is at most `maxSide` (never upscaled), RGBA to stdout, with each frame's time read from its stderr (for example `showinfo`). Returns the first frame at or after `atOrAfterMs` with its own time, null when the process ends. Restarts at `atOrAfterMs` when it is earlier than the last frame returned, more than 5000 ms past it, or `maxSide` changed.
- `frameAt(handle, ms, maxSide:)`: one-shot, exact seek, one frame; null when none comes.
- A frame whose bytes end short: `decode_failed`.
- `close`: kills that handle's process; closing an unknown handle is a no-op.
- `deviceState`: `(thermalSevere: false, lowMemory: false, availableBytes: 0)`.

- [ ] **Step 1: Write the failing reader tests** with a fake `FfmpegLauncher` that records arguments and plays back canned stdout bytes and stderr lines:
  - `open reports the probed size and duration`: probe JSON 1920x1080, duration `12.5`; expect `(handle: 1, width: 1920, height: 1080, durationMs: 12500)`.
  - `open swaps the size of a video rotated 90 degrees`: side data `rotation: -90`; expect width 1080, height 1920. Same with tag `rotate: "270"`.
  - `open fails as decode_failed when ffprobe fails`: exit 1; expect `VisionEngineException` with code `decode_failed`.
  - `next returns the first frame at or after the time asked, with its own time`: frames at 0, 33, 66 ms (2x2 RGBA, 16 bytes each); `next(atOrAfterMs: 40)` gives `ms == 66` and 16 bytes.
  - `next returns null at the end of the video`.
  - `next restarts the decoder for an earlier time`: after a frame at 1000, `next(atOrAfterMs: 0)` starts a second process; expect two launches.
  - `next fails as decode_failed on a short frame`: 10 bytes then EOF.
  - `next scales so the longer side is at most maxSide`: open 4000x2000, `maxSide: 1000`; the frame is 1000x500 and the launch arguments carry that size.
  - `frameAt returns one frame` and `frameAt returns null when none comes`.
  - `close kills the running process`.
- [ ] **Step 2: Write the failing presence tests**: both exit 0 sets `linuxFfmpegFound` true and returns true; `ffprobe` missing sets it false; a second call with the same result returns false. Each test `addTearDown(resetLinuxFfmpegFound)`.
- [ ] **Step 3:** Run both files. Expected: FAIL.
- [ ] **Step 4:** Implement the seam, the reader, the probe, the engine default and the Linux startup probe (`unawaited(refreshLinuxFfmpeg())` after the player registration).
- [ ] **Step 5:** Re-run both files and `test/features/species_id/data/onnx/onnx_vision_engine_video_test.dart`. Expected: PASS.
- [ ] **Step 6:** Commit `feat(species-id): scan videos on Linux through ffmpeg`.

### Task 5: Settings wording and the ffmpeg hint

**Files:**
- Modify: `lib/features/species_id/presentation/pages/marine_life_identification_page.dart` (around lines 61 and 95)
- Modify: `lib/features/media_store/presentation/pages/photos_videos_page.dart:75`
- Modify: `lib/l10n/arb/app_*.arb` (12 files), then `flutter gen-l10n`
- Test: the existing tests of those two pages, plus new cases

**Interfaces:**
- Consumes: `refreshLinuxFfmpeg()` (Task 4), `visionVideoRuns` (Task 3), `isLinuxPlatformProvider` (`sync_providers.dart:107`).
- Produces: ARB key `speciesId_settings_linuxFfmpegHint`, English: "Install ffmpeg to identify species in your videos too."

- [ ] **Step 1: Write the failing widget tests** on the marine life identification page:
  - `on Linux without ffmpeg it shows the ffmpeg hint`: override `isLinuxPlatformProvider` to true, fake the probe to report no ffmpeg; expect the hint text.
  - `on Linux with ffmpeg it shows no hint and says photos and videos`.
  - `off Linux it never shows the hint`.
- [ ] **Step 2:** Run them. Expected: FAIL.
- [ ] **Step 3:** Both pages call `refreshLinuxFfmpeg()` when they open on Linux and rebuild when it reports a change. The identification page shows the hint under its intro on Linux while `visionVideoRuns` is false. Make the probe injectable through a provider (`ffmpegProbeProvider`, returning `Future<bool> Function()`) so the tests fake it. Add the key with translations to all 12 ARBs, beside the other `speciesId_settings_*` keys; update `@settings_speciesId_entrySubtitlePhotos`'s description to "where videos are not scanned (Linux without ffmpeg)".
- [ ] **Step 4:** `flutter gen-l10n`, check `grep -A1 "get speciesId_settings_linuxFfmpegHint" lib/l10n/arb/app_localizations_de.dart` shows German, re-run the tests. Expected: PASS.
- [ ] **Step 5:** Commit `feat(species-id): tell Linux divers ffmpeg turns on video scanning`.

### Task 6: Packaging, CI and docs

**Files:**
- Modify: `scripts/release/linux_soname_map.json` (add `libmpv.so.2`)
- Modify: `.github/workflows/build-all.yml:652`, `.github/workflows/ci.yaml:1421` and `:2079`, `.github/workflows/native-plugin-tests.yml:190`, `.github/workflows/species-id-onnx-check.yml:117` (add `libmpv-dev` where `libgtk-3-dev` is installed)
- Modify: `README.md:620-645` (build dependencies: `libmpv-dev`, `mpv-devel`, `mpv`)
- Modify: `docs/user/installation.md:125-127` (libmpv installed by the packages; `ffmpeg` optional for compression and video scanning; RPM Fusion for H.264/HEVC on Fedora; hand-upgrading tarball users install `libmpv2` / `mpv-libs` first)
- Modify: `docs/developer/species-identification.md` (Linux frame reader)
- Test: `scripts/release/linux_package_deps_test.py`

- [ ] **Step 1:** Add the map entry: apt `libmpv2`, rpm `libmpv.so.2()(64bit)`, dnf `mpv-libs`, pacman `mpv`, zypper `libmpv2`, in the shape of its neighbours.
- [ ] **Step 2:** Run `python3.14 scripts/release/linux_package_deps_test.py` and `python3.14 scripts/checks/check_docs_links.py`. Expected: OK.
- [ ] **Step 3:** Edit the workflows and docs.
- [ ] **Step 4:** Commit `build(linux): depend on libmpv and document Linux video`.
- [ ] **Step 5:** Comment on #3346 that a Flatpak manifest needs an mpv module (after the PR opens, so the comment can link it).

### Final checks

- [ ] `dart format .`, `flutter analyze`, the test files changed above by path, never a folder.
- [ ] No em-dash (U+2014) in any changed file: `git diff origin/main --name-only | xargs grep -l $'\u2014'` lists only files that already had one.
