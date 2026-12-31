# Species pills fade in and out during playback

## Intent

While a video plays, each named animal's pill (with its line and dot)
appears on the frame its track starts and vanishes on the frame it ends.
The blip is jarring. The pill should fade in and out quickly instead, in the
viewer and in exported videos alike.

## Goals

- A label fades in over the first 150 ms of each stretch in which it is
  drawn and fades out over the last 150 ms, in video time.
- The viewer and the export use one opacity rule, so a paused or scrubbed
  frame and the same frame of an export look the same.
- Exports fade on every platform without native changes.

## Non-goals

- Dots that appear when the video is paused, and labels changing when the
  label mode changes: those happen while the picture is still.
- Photos: a still picture has no track to fade along.
- A wall-clock animation: the fade is a function of the playhead.

## Anti-goals

- A pill lingering where nothing was detected. The fade stays inside the
  track; the pill reaches zero on the track's last sample.
- A fade where nothing appears or disappears, for example where the export
  starts a new run because the pill moved to the other side of the animal.

## Approaches

1. **Native opacity in the export:** add an opacity channel to the
   transcoder's overlay timeline and blend with it in the Apple, Android and
   Windows compositors. Smoothest and cleanest, but native work on three
   platforms with separate verification.
2. **Pre-faded sprites, all in Dart (chosen):** the export draws each pill,
   line and dot at a few fixed opacities and chains short placements
   through each fade, so the native compositors are untouched. At 30 fps a
   150 ms fade is about five frames, so the steps read as a fade. Costs a
   few more sprites per name and more placements.
3. **Viewer-only animation:** ruled out, since exports must fade too.

The user picked approach 2, a 150 ms fade, and the fade ending with the
track.

## Design

- **The rule.** A label's visible stretch is the unbroken stretch of its
  track around the playhead: from the first sample to the last, broken
  wherever two samples are further apart than `labelMaxGapMs` (the stretch
  `smoothedBoxAt` already draws across). Opacity at `ms` is
  `clamp(min(ms - start, end - ms) / 150, 0, 1)`. A stretch shorter than
  300 ms peaks below full strength at its middle.
- **Domain.** `track_labels.dart` gains the fade length, the stretch lookup
  and the opacity function; `TrackLabel` carries its opacity and the
  animal's fade edges, and `labelsAt` fills them for video tracks (photo
  labels stay at 1). An animal followed by two detections at once fades as
  one, over their stretches taken together, so a hand-over between them
  does not dim the pill. A dot shown only while paused is drawn in full
  and lends a pill no strength.
- **Viewer.** `IdentificationLabels` wraps each label's parts in an
  `Opacity`. Taps are unaffected: labels take taps only while paused.
- **Export.** `speciesLabelRuns` takes each run's fade edges from its
  labels, worked out over the exported kinds only (a suggestion the export
  never draws lends a name nothing), so a fade is drawn only at a real
  appearance or disappearance, never at a side-flip split or a hand-over.
  The timeline builder draws the line, dot and pill sprites at fixed
  opacity steps and splits each run's fade-in and fade-out windows into
  short placements, each with the step matching the opacity at its dimmer
  end, so nothing is drawn on the first or last moment in view; the rest
  of the run stays one full-strength placement. The export sheet's preview
  draws the same opacity.

## Left to the builder

- The number of opacity steps in the export, and how the fade windows are
  split into placements, as long as each step lasts about one output frame.
- Names and file placement of the new helpers.
