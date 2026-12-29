# Colour-corrected videos on Linux

Issue: #3606 (second half; the first, saving shared files on Linux, merged
in #6056). Builds on #3521 (the colour encoders on the other platforms) and
#5143 (export with overlays).

## Intent

A diver on Linux who corrects a video's colour in the viewer cannot get that
correction out of the app: Share offers only the original. #3521 left Linux
out because a share had nowhere to put a file. It does now.

## Goals

- Sharing a corrected video on Linux saves a corrected copy, with the same
  progress dialog and Cancel as elsewhere.
- The copy meets the `ColorEncoder` contract the other platforms meet: codec
  family (anything but 8-bit H.264 becomes HEVC), size, rotation, frame
  timing, bit depth, HDR, audio, recording date and location.
- Export with overlays works for videos on Linux. The app offers it wherever
  there is an encoder, so an encoder without it would offer an export that
  fails.
- A diver whose ffmpeg cannot do it is told what to install.

## Non-goals

- Bundling ffmpeg. Linux uses the diver's own, as video compression and
  species scanning do.
- Hardware encoding (VAAPI, NVENC). It varies too much by machine to promise
  a result; it can come later behind the same interface.
- Dolby Vision metadata. It describes the uncorrected picture, so the copy
  drops it and keeps the HLG or PQ base, which every HDR player shows.

## Anti-goals

- A copy whose colours differ visibly from the viewer's or from what another
  platform writes for the same clip.
- Per-pixel work in Dart on video frames, or any heavy work on the UI
  isolate.
- Touching the original file.

## Approaches

1. **ffmpeg's filters, fed small tables by the app (chosen).** Frame times
   stay ffmpeg's own, nothing new is compiled or shipped, and the filters
   needed exist from ffmpeg 4.4 (Ubuntu 22.04) on.
2. A C++ helper between two ffmpeg processes, as on Windows. The formula is
   exact, but raw frames carry no times, so variable-rate phone clips would
   lose theirs, and Linux would gain a native plugin to build and ship.
3. Every pixel in Dart. Far too slow for 4K.

## How it works

One `ffmpeg` process reads the source, corrects each frame and writes the
copy to `<output>.tmp`.

**The correction over time** is a 4x5 matrix per moment. A matrix is affine,
so a 4x4x4 float table (a level 2 Hald CLUT, 8x8 pixels) reproduces it
exactly. The app writes one table for each 40 ms of the clip into a raw file
(768 bytes each), and `haldclut` picks the one for the frame's own time. A
correction that never changes is one table.

**SDR:** YUV to float R'G'B', the table, back to YUV.

**HDR (PQ and HLG):** fixed tables around the same step, following
`color_math.dart`: signal to linear light, BT.2020 to BT.709, the extended
sRGB curve, *the table*, and the way back. The curves are 1D tables and the
primaries 2x2x2 ones, because a single 3D table of the whole formula was
measured to be far off for saturated colours whose red is near black, which
is what deep water looks like. ffmpeg ignores a table's `DOMAIN_MIN`, so
every stage is scaled to 0..1.

**Overlays:** a worker isolate draws the placed sprites into a canvas
cropped to the area they ever cover, with the bilinear drawing the Windows
encoder uses, and streams it to ffmpeg's standard input, which only reads as
fast as it encodes. ffmpeg turns the canvas to the stored orientation and
blends it over the corrected frame. For HDR it first maps the canvas so its
white is SDR reference white. Blending happens on the encoded signal rather
than in extended sRGB, so half-transparent edges over HDR can differ very
slightly from the other platforms.

**Rate:** the source's video bitrate, held to 4 to 100 Mbit/s and scaled
down with the pixels, exactly as the other encoders work it out; libx264 or
libx265 at `veryfast`, since at the source's own bitrate a slower preset
buys little.

**Audio:** copied where MP4 holds the codec, otherwise re-encoded to AAC. A
track ffmpeg cannot read at all (the spatial track recent iPhones add beside
the ordinary one) is left out, unless it is the only one.

**After the encode** the same Dart steps as elsewhere put back the track's
matrix, the location and the recording date.

## What the diver sees

- With `ffmpeg`, `ffprobe` and x264: Share on a corrected video encodes it;
  Export with overlays offers videos.
- Without them: Share asks whether to share the original, as today. Export
  hides videos, and where only videos were picked the sheet says what to
  install instead of "Video export isn't available on Linux".
- With x264 but no x265: H.264 clips work; an HEVC one fails as a device
  that cannot encode it, and Share offers its original.
- ffmpeg is looked for again when the app comes back to the front, so
  installing it takes effect without a restart.

## Measured

On an 18-core Mac with ffmpeg 9.1; a laptop will be slower.

| | 1080p | 4K |
| --- | --- | --- |
| H.264 SDR | 96 fps | 32 fps |
| HEVC HDR | 26 fps | 10 fps |

SDR error: 2 of 255 levels at worst, the codec's rounding included. HDR:
median 0.00002 and worst 0.01 of the signal range.

## Testing

- Unit tests for the tables against `correctPixel`, the canvas against known
  pixels, the ffprobe reading, and the arguments built for each kind of clip.
- The cross-platform encoder checks
  (`scripts/testing/run_color_encode_it.sh`) gain Linux, on real ffmpeg, in
  CI on Ubuntu 22.04 (ffmpeg 4.4) and 24.04 (6.1). The Linux encoder is
  plain Dart, so it needs no built app; the same leg runs on a Mac.

## Left to the builder

File layout, table sizes, how the canvas crosses isolates, and whether the
canvas is sent less often when nothing in it moves.
