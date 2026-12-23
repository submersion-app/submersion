# Linux colour encoder implementation plan

**Goal:** share and export colour-corrected videos on Linux, through the
diver's own ffmpeg.

**Architecture:** `LinuxFfmpegColorEncoder` implements the existing
`ColorEncoder` interface. It probes the source, writes small colour tables to
a temp folder, streams the overlay canvas from a worker isolate to ffmpeg's
standard input, and runs one ffmpeg process. The app turns it on only where
ffmpeg can encode.

**Tech stack:** Dart, system ffmpeg 4.4 or later, `package:image` (already in
the app) for reading sprites.

**Spec:** [2026-12-23-linux-colour-encoder-design.md](../specs/2026-12-23-linux-colour-encoder-design.md)

Built inline in one session, test first, one commit per task.

## Global constraints

- Options and filters must exist in ffmpeg 4.4 and still work in 9.1. The
  one exception is the option that keeps frame times, `-vsync` before 5.1 and
  `-fps_mode` since: without it 4.4 and 6.1 make an MP4 constant-rate, so the
  encoder asks the installed ffmpeg which it has.
- Errors: `TranscodeCancelledException`, `TranscodeUnsupportedException`,
  `TranscodeException`, and nothing else. Never a `.tmp` left behind.
- `color_math.dart` is the reference; signal error at most 0.02 (0.03 for
  8-bit).
- New files stay under 400 lines. No heavy work on the UI isolate.
- Wording changes reach all 12 language files.

## Review focus

1. A clip with cover art or a thumbnail stream first (GoPro, DJI): the real
   video is encoded, not the picture. Task 2.
2. A folder name with a quote, comma, colon or space in it: the encode
   works. Tasks 3 and 5 (ffmpeg runs inside the tables folder, so no path
   enters the filter graph).
3. Cancel while probing, or while the overlay is being drawn: stops at once,
   leaves nothing. Task 5.
4. A variable-rate clip, or one that starts late: times are kept. Task 6.
5. ffmpeg ends early (full disk) while the canvas is still being written:
   the diver gets the failure, not an unhandled broken pipe. Task 5.

## Files

In `packages/submersion_transcoder/lib/src/`:

| File | Holds |
| --- | --- |
| `finish_copy.dart` | matrix, location and date put back after an encode (moved from `channel_transcode_engine.dart`) |
| `linux/linux_source_info.dart` | what ffprobe says about the source |
| `linux/linux_color_tables.dart` | the Hald tables and the fixed HDR ones |
| `linux/linux_overlay_canvas.dart` | sprites drawn into a cropped canvas |
| `linux/linux_overlay_stream.dart` | the canvas, from a worker isolate |
| `linux/linux_color_command.dart` | the ffmpeg arguments |
| `linux/linux_ffmpeg_color_encoder.dart` | the encoder |

Tests go in `test/features/media_store/`, where this package's tests live.

## Task 1: Share the steps after an encode

- `Future<void> finishCopy({required File source, required File output, required Mp4RecordingInfo recording, int? outputShortSide, bool replaceMatrix = false})`.
  `replaceMatrix` writes the source's matrix whatever the copy has; without
  it only over a plain one, as today.
- [ ] Move the code; `channel_color_encoder_test.dart` passes unchanged.
- [ ] Commit.

## Task 2: Read the source

- `LinuxSourceInfo? parseLinuxSourceInfo(String ffprobeJson)`, null without a
  video stream. Fields: `videoIndex`, `width`, `height`, `isH264`, `tenBit`,
  `transfer` (`SignalTransfer`), `fullRange`, `matrix`, `primaries`, `trc`
  (ffmpeg names), `videoBitrate`, `startMs`, `durationMs`, `timescale`,
  `audio` (`List<LinuxAudioTrack>`: `index`, `copy`, `channels`,
  `unreadable`), `masterDisplay`, `maxCll` (x265's form).
- [ ] Tests: H.264 SDR; HEVC PQ with mastering data; HLG; 10-bit H.264
  becomes HEVC; a cover-art stream before the video is passed over; AAC is
  copied and PCM is not; a track with no codec is unreadable; untagged clips
  read as BT.709, or BT.601 below 720 lines; junk gives null.
- [ ] Implement, commit.

## Task 3: The colour tables

- `Float32List haldFor(List<double> matrix, SignalTransfer transfer)`: 8x8
  pixels, planes in G, B, R order.
- `Future<ColorTables> writeColorTables(Directory dir, {required ColorTimeline timeline, required int endMs, required SignalTransfer transfer, required bool overlay})`,
  giving `before` and `after` (filter chains either side of `haldclut`),
  `overlayMap` (HDR only) and `haldFile`. Runs on another isolate.
- One table for each 40 ms, taken at its middle; a single one when the
  timeline has one key.
- [ ] Tests: SDR and HDR through a Dart copy of the chain against
  `correctPixel` over a grid with dark reds, within 0.01; the file's length;
  one key gives one table.
- [ ] Implement, commit.

## Task 4: The overlay canvas

- `LinuxOverlayCanvas(OverlayTimeline timeline, {required int width, required int height})`
  with `area` (even-aligned bounds of every placement, clipped to the frame),
  `moves`, and `Uint8List at(double ms)` (straight-alpha RGBA of `area`).
- `Stream<List<int>> linuxOverlayFrames(...)`: 30 a second when anything
  moves, 10 otherwise, drawn on a worker isolate, one frame ahead at most.
- [ ] Tests: a sprite at its rect; a moving one halfway; a stretched one;
  two overlapping; nothing active is clear; the area; a paused reader holds
  the worker; cancelling the subscription ends it.
- [ ] Implement, commit.

## Task 5: The encoder

- `List<String> linuxColorArguments({...})`, pure.
- `LinuxFfmpegColorEncoder({TranscoderProcessRunner? runner, FfmpegStarter start = Process.start})`.
- [ ] Tests for the arguments: codec, tag, bit depth, bitrate floor and
  ceiling, audio maps, location, scale, no path in the graph.
- [ ] Tests on a fake process: progress rises to 1; cancel kills it and
  throws `TranscodeCancelledException`; a missing encoder is unsupported; a
  failure carries stderr; a broken pipe is a `TranscodeException`; no `.tmp`.
- [ ] `colorEncoderForThisPlatform` returns it on Linux. Commit.

## Task 6: Check it for real

- `tool/color_encode_it/linux_encode_test.dart` encodes the shared cases with
  `LinuxFfmpegColorEncoder` and writes the reports `verify_test.dart` reads;
  `run_color_encode_it.sh linux` runs the three parts.
- New cases: variable frame rate, and PCM audio in a QuickTime file.
- [ ] Runs clean on this Mac.
- [ ] CI job on `ubuntu-22.04` and `ubuntu-24.04`. Commit.

## Task 7: The app

- `linuxFfmpegEncodes` beside `linuxFfmpegFound`, set by
  `refreshLinuxFfmpeg` from `ffmpeg -encoders` (libx264).
- `colorEncoderProvider` watches `linuxFfmpegCheckProvider` on Linux and is
  null until ffmpeg can encode.
- `media_overlayExport_noVideoHere`: "Exporting videos needs ffmpeg with
  x264. Install it, then try again."
- [ ] Tests: the flag; the provider on and off; the sheet's wording.
- [ ] Update `docs/user/installation.md` and the media pages. Screenshots
  before and after. Commit.
