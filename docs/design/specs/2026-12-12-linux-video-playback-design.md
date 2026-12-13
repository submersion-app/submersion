# Linux video playback and video species scanning

Issue: #5195. Release: v1.8.9.

## Intent

On Linux a dive's videos cannot be played: `video_player` has no Linux
implementation, so the media viewer shows "failed to load video". Every
feature built on playback is switched off on Linux as a result. A Linux user
on the Sidemount Forum asked for video support and offered to test it.

This change gives Linux a video player and turns on what the missing player
was the only reason to keep off, including scanning videos for marine life.

## Goals

- Videos attached to a dive play in the media viewer on Linux, with the same
  controls as other desktops (play, pause, seek, speed, volume, looping).
- Turned on for Linux once playback works:
  - the dive computer overlay over a playing video;
  - marine life labels over videos (`videoLabelsShown`);
  - placing a people tag's box on a video (`canPlaceSpot`);
  - scanning videos for marine life (`visionVideoRuns`), in the viewer and in
    a Find species run, when `ffmpeg` is installed.
- Attaching videos to a dive keeps working on Linux (it already does: file
  dialog import, posters from `ffmpegthumbnailer`); verified, not rebuilt.
- System dependencies documented for the .deb, .rpm, tarball and a future
  Flatpak (#3346).

## Non-goals

- Exporting a video with the overlay burned in on Linux. It needs an encoder
  the Linux build does not have; the export sheet keeps saying so.
- Changing the player on any other platform. iOS, Android, macOS and Windows
  keep their current `video_player` backends.
- A Flatpak manifest. #3346 owns packaging it; this change only records what
  the manifest will need.

## Anti-goals

- Shipping a closed-source media library. The app is GPLv3, which rules out
  `fvp` (it bundles the proprietary libmdk).
- Making a Linux install fail, or the app fail to start, on a machine without
  `ffmpeg`. Without it, playback still works and only video scanning stays
  off, with a hint saying how to turn it on. (libmpv is different: it is a
  hard dependency, below.)
- Linking FFmpeg's libraries directly. Their sonames differ across the
  distros the packages target (Ubuntu 24.04, Debian 13, Fedora), so a package
  built on the CI runner would not install everywhere.

## Constraints

- The released Linux build is made on ubuntu-24.04, with a glibc 2.38 floor
  checked by `scripts/checks/check_glibc_floor.py`. Package dependencies come
  from the bundle's linked sonames through `scripts/release/linux_package_deps.py`
  and `scripts/release/linux_soname_map.json`; an unmapped soname fails that
  step, so every new linked library needs a map entry.
- `scripts/checks/check_bundled_native_assets.py` checks the bundle before
  packaging.
- CI builds every platform, so a plugin added for Linux must not break the
  iOS, macOS, Android or Windows build.
- Fedora's stock repos lack H.264 and HEVC decoders for both mpv and ffmpeg;
  RPM Fusion supplies them. This holds for any player and is documented, not
  worked around.
- Tests cannot play video. Players and frame readers stay behind the existing
  seams (`video_player_platform_interface` fakes, `FrameReader`,
  `ProcessRunner`).

## Approaches

1. **media_kit (libmpv) as `video_player`'s Linux backend, through
   `video_player_media_kit`** (chosen). One registration at startup, Linux
   only; the viewer code does not change. Hardware decoding and a GPU texture
   play 4K action-camera footage smoothly. Adds a system dependency on libmpv
   (`libmpv.so.2`, stable across the target distros). Risk: media_kit's
   native plugins build into every platform, to be checked against the other
   platforms' builds.
2. **Our own GStreamer player package in C** (playbin into a pixel-buffer
   texture). No new third-party Dart packages and GStreamer is everywhere,
   but a few hundred lines of C to maintain, a CPU copy of every frame (4K
   likely stutters), and no CI that can watch it play.
3. **fvp (libmdk)**: the easiest drop-in, ruled out by licence (above).
4. **Hand videos to the system player**: no in-app playback, so labels,
   people tags and scanning would stay off. Fails the issue.

Eric chose approach 1, and to include video scanning in this change.

## Design

### Playback

- Add `video_player_media_kit` and `media_kit_libs_linux` to `pubspec.yaml`,
  with a comment in the style of the `video_player_win` one.
- At startup, before the first `VideoPlayerController` is made, register
  media_kit for Linux only (`VideoPlayerMediaKit.ensureInitialized(linux:
  true)`). Every other platform keeps its own backend.
- The viewer (`media_viewer_video_item.dart` and the widgets around it) is
  unchanged. A video media_kit cannot open falls into the existing
  `failedToLoadVideo` state.
- libmpv is a hard dependency on Linux (Eric's call). media_kit_video's Linux
  plugin links libmpv at build time, so the runner will not start without it,
  before any Dart code runs. The .deb and .rpm depend on it and the
  tarball's `install.sh` prints the command that installs it (RHEL needs
  EPEL and RPM Fusion for it); a tarball user who upgrades by copying files by hand must
  install `libmpv2` / `mpv-libs` first, and the release notes say so. No Dart
  guard around registration is attempted for a missing library.
- `media_kit_libs_linux` by default downloads mimalloc at build time and
  statically overrides the whole app's allocator. That is switched off
  (`MIMALLOC_USE_STATIC_LIBS` OFF in `linux/CMakeLists.txt`): no build-time
  download, allocator unchanged. (My call.)
- The first build step is a compatibility spike: `video_player_media_kit`
  against the repo's `video_player` ^2.10.1, platform interface ^6.7.0, the
  pinned Flutter, and the options the viewer uses (`mixWithOthers`, volume
  set before play, speed, looping). If it does not fit, an in-repo adapter
  over media_kit is registered as the Linux backend instead (a new file and
  tests). Only if media_kit itself does not work does this come back to
  Eric. (My call.)

### What turns on with playback

- `videoLabelsShown` (`feature_flags.dart`): true on Linux.
- `canPlaceSpot` (`people_tag_viewer_mixin.dart`): drop the Linux exclusion
  and its `linux` test parameter.
- The overlay on a playing video needs no flag change; it works once the
  video plays.
- Comments and l10n descriptions that say "Linux has no video player" are
  updated or removed.

### Video scanning on Linux

- A new `FfmpegFrameReader implements FrameReader` (Dart, in
  `lib/features/species_id/data/engines/onnx/`), used by the ONNX engine on
  Linux in place of `ChannelFrameReader`.
  - `open`: `ffprobe` gives width, height, duration and rotation; the size
    reported is the size as shown (90 and 270 degree rotations swap it).
  - `next(atOrAfterMs, maxSide)`: a long-running `ffmpeg` process per open
    video decodes in order from the requested time and writes scaled RGBA
    frames to stdout with their timestamps; the reader returns the first
    frame shown at or after `atOrAfterMs`, null at the end. A request that
    jumps backwards, or far ahead, restarts the process at the new time.
  - `frameAt(ms, maxSide)`: a one-shot `ffmpeg` that seeks exactly to `ms` and
    writes one frame.
  - `close`: kills the process for that handle.
  - `deviceState`: not hot, not low on memory, as the Windows reader reports
    (PCs check neither).
  - Runs through `ProcessRunner`-style injection so it is unit-tested with
    canned output, the way `linux_ffmpeg_engine.dart` is.
- `visionVideoRuns` becomes true on Linux when `ffmpeg` and `ffprobe` are on
  PATH. The check is made once at startup and cached, and made again when the
  species identification page or the Photos & videos settings page opens, so
  installing `ffmpeg` takes effect without a restart. Stock Fedora's ffmpeg
  lacks H.264 and HEVC decoders; the check stays "on PATH", and a video that
  cannot be decoded goes through the existing `decode_failed` handling, as a
  Windows machine without HEVC Video Extensions does today. The install docs
  point Fedora users to RPM Fusion. (My call.) Without `ffmpeg` Linux
  behaves as today (photos only) and the species identification settings show
  a hint: install ffmpeg to identify species in videos too.
- Strings that today pick a "photos only" wording by `visionVideoRuns` keep
  doing so, so a Linux machine without `ffmpeg` still says "photos".

### Packaging and CI

- CI Linux jobs that build the app install `libmpv-dev`.
- `linux_soname_map.json` gains `libmpv.so.2` (apt `libmpv2`, dnf
  `mpv-libs`, pacman `mpv`, zypper `libmpv2`), so the .deb and .rpm depend on
  it and the tarball's installer prints the command for it when missing.
- media_kit_video also links `libepoxy.so.0`, already in the soname map.
- `ffmpeg` stays optional: not a package dependency (it is already optional
  for video compression).
- `docs/user/installation.md` lists libmpv as a dependency, `ffmpeg` as
  optional (compression and video scanning), and RPM Fusion codecs for
  Fedora. `docs/developer/species-identification.md` describes the Linux
  frame reader. The Flatpak issue (#3346) gets a note that the manifest needs
  an mpv module.

## Left to the builder

- Where exactly the registration call lives in startup.
- The ffmpeg command lines (filters for scaling and timestamps, how
  timestamps are read back alongside raw frames).
- How the cached ffmpeg check is exposed to the synchronous
  `visionVideoRuns` callers, keeping their tests able to set it.
- Whether the iOS, macOS, Android or Windows builds need anything to keep
  media_kit's plugins out of their way, found by building them.
