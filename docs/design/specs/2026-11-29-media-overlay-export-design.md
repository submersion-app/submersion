# Export photos and videos with the overlays drawn in

Issue: #5143 (widened from video only to photos and videos).

## Intent

A diver wants to post a dive photo or clip on a forum, a messenger or social
media and have it still show what the viewer shows over it: the dive
computer readout (depth, NDL or stop, time, temperature, gas, cylinder
pressure), the dive profile with where the moment sits on it, and the
species names on the fish. Today Share sends the picture with its colour
correction only; the overlays exist only inside Submersion. The request came
from a diver on the Sidemount-Forum (alt_F4, Nov 27), who also asked for the
"fish finder" (species) labels.

## Goals

- An **Export with overlays** sheet that writes a new photo or video with
  any of three layers drawn into the pixels: the dive computer face, the
  mini dive profile, and the species labels.
- Works for photos and videos, from the media viewer (one item) and from the
  media library's selection bar (many items).
- The diver picks the layers, drags the face and the profile in a live
  preview, picks an overlay size, and for videos an output resolution.
- The result goes to the system share sheet or is saved (Photos on phones,
  a save dialog on desktop).
- What is drawn matches the viewer: same widgets, same units, same gas and
  cylinder rules, same label mode.

## Non-goals

- Changing Share. Share keeps sending the corrected original with no
  overlays.
- People face boxes or names. They put real people's names into a file
  that leaves the app; they are never offered.
- Showing every cylinder in the face (#5142, its own issue).
- Trimming, speed changes, audio edits or any other video editing.
- Video export on Linux, which has no colour encoder today; Linux exports
  photos only, the same limit Share has.
- Lightroom-linked (service connector) videos, which have no local file;
  they cannot be exported, as they cannot be colour-encoded today.

## Anti-goals

- An export whose readout disagrees with the viewer at the same moment
  (another cylinder, another gas, another unit, a stop where the viewer
  shows NDL).
- An overlay that is unreadable at 720p or a postage stamp at 4K: size is
  relative to the output frame.
- An HDR clip whose overlay glares far brighter than the scene or comes out
  dim and grey.
- Freezing the app or holding gigabytes in memory for a long clip.
- Deleting or touching the diver's original file (product rule: originals
  are never modified).

## Decisions made with Eric

1. **Entry: an Export sheet with options** (not "share what you see").
2. **Layers: all three, on photos and on videos.** Species pills on video
   follow their fish.
3. **Entry points: the viewer toolbar and the library selection bar.**
   One set of choices applies to every selected item; the preview shows the
   first.
4. **Resolution: Original, 1080p, 720p** for videos, downscaled in the same
   encode on iOS, macOS, Android and Windows.
5. **Approach: Dart draws the overlay pieces as images (sprites); the native
   encoders place them over time.** Pill movement is keyframed in Dart at
   about 10 Hz and interpolated linearly by the encoder.
6. **Species names exported: the diver's tags and the app's confident
   names**, never below-the-bar suggestions.
7. **The viewer's mini profile marker follows video playback**, in this
   work, so viewer and export agree.
8. **One PR** carrying photos, the sheet, the viewer change and video on
   all four encoder platforms (the build workflow keeps follow-ups in the
   same PR); no platform ships with video export hidden except Linux.

## Approaches considered

| Approach | Trade-off | Verdict |
| --- | --- | --- |
| Dart sprites plus native placement over time | One small native routine per platform; every rule stays in tested Dart; the overlay is pixel-identical to the viewer | **Chosen** |
| Dart renders a full transparent overlay frame per video frame | Simplest native side, but gigabytes of images and minutes of rendering for a short 4K clip | Dropped |
| Native code redraws the overlay from data | Three text renderers that drift from the viewer and duplicate units, gas labels and translations | Dropped |
| Bundle ffmpeg for the encode | No maintained mobile build, licence weight, and the encoders already exist | Dropped |

## Design

### What the diver sees

**Entry points**

- Media viewer toolbar: an **Export with overlays** action (overflow menu
  on narrow widths, like the other secondary actions), for the item on
  screen. Hidden for items that cannot be exported (connector videos, and
  videos on Linux), shown otherwise.
- Library selection bar: the same action for the selection. Items that
  cannot be exported are skipped and counted in the result message.
- Demo mode: guarded by the same `demoSealGuard` as Share.

**The sheet** (a bottom sheet on phones, a dialog on desktop widths)

- Title "Export with overlays".
- **Preview** of the item (the first one for a selection) with its colour
  correction, overlays drawn on top. On a video, a scrubber under the
  preview moves the preview to any moment so the diver can check the
  readout and the pills; the preview shows a still frame at that moment,
  not playback.
- The face and the profile are **draggable in the preview** (dashed outline
  while the sheet is open, as an affordance; never in the output). Species
  pills follow their fish and are not draggable.
- **Layers**: three switches, Dive computer, Dive profile, Species names.
  A layer the item has no data for is off and disabled with a one-line
  reason under it ("No dive profile at this moment", "Not analysed for
  species", and so on). For a selection, a layer is enabled if any item has
  its data; items without it export without that layer.
- **Overlay size**: Small, Medium, Large, one setting for all layers.
- **Resolution** (shown only when the item or any selected item is a
  video): Original, 1080p, 720p. A choice at or above the source size keeps
  the source size; nothing is ever upscaled. The short side is what is
  matched (a portrait 4K clip at 1080p becomes 1080 wide).
- **Save** and **Share** buttons. Share opens the system share sheet with
  the exported files. Save writes to Photos in a "Submersion" album on iOS,
  Android and macOS (via `gal`, as the app already does for images), and
  through the save dialog on Windows and Linux (`file_export_utils`).
- Choices are remembered for next time (device-local preferences in
  SharedPreferences, like the Perdix overlay's own: layers on, size,
  resolution, face position, profile position). The export's face position
  is its own key; the viewer's saved face position is the starting point
  the first time only and is never changed by the sheet.

**While exporting**

- Photos: the existing spinner.
- Videos: the existing `VideoShareProgressDialog` (item n of m, a progress
  bar, Cancel), the same cancel and backgrounding behaviour as Share
  (`runShareFlow`: an iOS app sent to the background stops the encode and
  says so).
- A video whose export fails is reported the way Share reports a failed
  correction, and the rest carry on. No fallback to the original: the
  diver asked for overlays.

### What gets drawn

All three layers are the existing widgets, rendered off-screen:

- **Dive computer face**: `PerdixFace` with the data from the same
  `PerdixFaceResolver` the viewer builds (`media_viewer_perdix.dart`,
  including the multi-source and gas-switch rules from #1451 and #4300),
  at elapsed second `enrichment.elapsedSeconds + videoPosition`. No drag
  handle.
- **Dive profile**: `MiniDiveProfileOverlay` with its marker at the same
  elapsed second.
- **Species labels**: the pills, dots and joining lines of
  `VideoIdentificationLayer` / `PhotoIdentificationLayer`, using
  `labelsAt` and `smoothedBoxAt` from `track_labels.dart`. **Which names
  (decided with Eric):** the diver's tags (confirmed, and those the app
  applied and the diver has not yet confirmed) and the app's confident
  names. Below-the-bar suggestions (`TrackLabelKind.suggestion`) are never
  exported. Pill styles stay as in the viewer (filled for a tag, outlined
  for the app's name). **My call:** the export's own rule applies whatever
  the viewer's label mode is, including "off" (the Species switch in the
  sheet is the control), and unnamed animals get no dot: a dot with no
  name tells a reader nothing. Each named animal keeps its dot and joining
  line under its pill. Held tags in an open sitting are not included; only
  saved tags are.

Units follow the active diver's settings. Text in the overlays is in the
app's current language.

**Layer availability** follows the viewer's own preconditions: the face and
profile need a dive-linked item with a profile-synced capture time (the
viewer's `perdixPrecondition` and `positioned` checks); species need at
least one exportable name (a saved tag or a confident name) somewhere in
the item. **My call:** a video whose scan is only part done (it is scanned
in 10 second chunks, `video_scan_order.dart`) can still export species,
with labels only where it was scanned, as the viewer shows them; the sheet
says so under the switch ("Scanned 2:10 of 5:00"). The export never starts
a scan.

**The viewer's mini profile moves with playback (decided with Eric).** In
the viewer, `PositionedMiniProfileOverlay` today holds its marker and depth
heading at the clip's start while a video plays. It is changed to follow
the playback position (elapsed second `enrichment.elapsedSeconds +
position`), rebuilding only its own subtree on playback ticks the way
`DraggablePerdixOverlay` does, so the viewer and the export agree at every
moment. Photos are unchanged.

### Size and placement

- Layers are laid out in a reference frame whose short side is 1080
  logical pixels, then scaled to the output. Medium draws the face at the
  share of the frame width it has in the viewer at a typical phone width;
  Small and Large are 0.75x and 1.4x of that. The builder tunes the exact
  factors against real 720p, 1080p and 4K frames.
- Positions are stored as fractions of the movable range, as
  `DraggablePerdixOverlay` does today (0,0 top-left inset, 1,1 bottom-right
  inset), so the same placement works for portrait and landscape and every
  resolution.
- Species pills use `TrackLabelGeometry` against the output frame (no
  controls floor in an export).

### Photos: all in Dart

1. Resolve the full-resolution bytes as Share does.
2. Decode, apply the colour correction with the same colour matrix Share
   uses (`share_color_matrix.dart`), respecting EXIF orientation.
3. Paint the overlay layers over it at the photo's own size with a
   `PictureRecorder` (the widgets rendered through an off-screen
   `RenderView` or `RepaintBoundary.toImage`, whichever the builder finds
   reliable in tests).
4. Encode JPEG (quality as Share's corrected photos), keep the capture date
   and location metadata the shared copy keeps today, and write it to the
   share temp folder (`shareTempFileFor`) with a name like
   `<original>-overlay.jpg`.

Photos ignore the Resolution row (they keep their size).

### Videos: Dart sprites, native placement

**The overlay timeline** (new, in `packages/submersion_transcoder`, passed
alongside the existing `ColorTimeline`):

- `sprites`: images by id, PNG bytes with alpha, drawn at their final
  output pixel size (no native resampling of text).
- `placements`: each one a sprite id, a start and end time in ms of the
  clip, and one or more keyframes `{timeMs, rect}` in output pixels of the
  displayed (rotated) frame. With one keyframe the sprite is fixed; with
  more, its rect is linearly interpolated between the keyframes around the
  frame time and held at the ends. Placements draw in list order.
- An `outputSize` (the scaled display size) when the diver chose a lower
  resolution; absent means the source size.

Dart builds it:

- **Face and profile**: one sprite per elapsed second of the clip that
  differs from the previous one (identical consecutive seconds share a
  sprite and one placement covers them), one keyframe each.
- **Species**: each distinct pill (one per label text and kind) is drawn
  once; each dot style once; the joining line is a 1 px wide white sprite
  stretched to its length. Every animal visible in the clip gets
  placements for its pill, dot and line, keyframed every 100 ms from
  `smoothedBoxAt` through `TrackLabelGeometry` on the output frame. A pill
  that flips from above the fish to below it starts a new placement rather
  than sliding through the fish. Where a track has a gap longer than the
  viewer allows, the placement ends and a new one starts.

Sprites are generated off the main isolate where possible, or in batches
that yield to the frame scheduler, so the app stays responsive. A long clip
must not hold every sprite in memory at once on the Dart side if that is
large: the builder may stream sprites to the native side in chunks over the
channel, or write them to a temp folder and pass paths. Either is fine as
long as memory stays bounded (target: under 100 MB of sprites for a 10
minute clip at 4K).

**The encoders** (each existing `ColorEncoder` platform implementation):

- Accept the optional overlay timeline and optional output size in
  `encodeWithColor` (or a new sibling entry point; builder's choice). With
  neither, behaviour is exactly today's.
- Per frame: apply the colour matrix as today, then the downscale if any,
  then draw the placements active at the frame's presentation time.
- The overlay is drawn in display orientation. Both Apple
  (`videoIn.transform = videoTrack.preferredTransform`) and Windows write
  unrotated frames plus a rotation, so on those two the sprites and rects
  are rotated into the stored frame's orientation; Android's Media3
  pipeline works in display orientation (the builder confirms).
- HDR (PQ, HLG): sprites are SDR sRGB; they are composited at SDR
  reference white (203 nits) in the frame's transfer, so they match the
  viewer's look rather than glaring or going grey.
- Apple (Core Image): sprites as `CIImage`, transformed to their rect,
  `sourceOver` composited; downscale with Lanczos before the overlay.
- Android (Media3): a `TextureOverlay` / `BitmapOverlay` per active
  placement with per-frame `OverlaySettings`, or one custom `GlEffect`
  drawing textured quads (builder's choice); downscale with `Presentation`.
- Windows (Media Foundation, CPU NV12/P010): alpha-blend each sprite into
  the frame (convert the sprite to the frame's YUV and transfer once per
  sprite, blend luma per pixel and chroma per 2x2 block); downscale before
  blending, with the Video Processor MFT or a CPU scaler.
- Output keeps today's guarantees: codec family, frame rate, bit depth and
  HDR, audio, recording date and location, the `.tmp` then rename file
  contract, cancel, and the unsupported and failure exceptions.

Output name: `<original>-overlay.mp4` in the share temp folder.

### Code layout (proposal)

- `lib/features/media/presentation/export/`: the sheet, its preview, its
  settings provider, and the export flow (built on `runShareFlow`).
- `lib/features/media/domain/overlay_export/` (or `data/`): pure builders
  that turn a dive's data, a clip length and the choices into the overlay
  timeline (testable without widgets or platforms).
- `packages/submersion_transcoder/lib/src/overlay_timeline.dart` plus the
  three platform implementations.
- New strings in the app's ARB files (all languages, English copy filled,
  the rest via the project's usual l10n flow).

## Testing

- Dart: timeline building (deduped face seconds, pill keyframes, flips and
  gaps, layer availability, size and position maths) as unit tests; the
  sheet as widget tests (layers enabled and disabled with reasons, remembered
  choices, selection rules, Linux video hiding); the photo path as a golden
  of a composited photo.
- Native: the repo's existing approach for the transcoder (a scratch CLI
  and headless goldens on Apple per the video piece's notes; the platform
  test suites where they exist). At least one real HDR clip and one rotated
  clip per platform.
- Manual: a real dive's clip at 4K and 720p on iPhone, Android, macOS and
  Windows, checked against the viewer at three moments; a deco dive (STOP
  and TTS cells); a 15,000-dive library selection of 20 items.

## Left to the builder

- Exact size factors and the reference layout.
- Sprite transport (channel chunks or temp files) within the memory bound.
- Whether Android uses Media3 overlays or one custom `GlEffect`.
- The Windows scaler.
- Sheet layout details within `docs/developer/ui-conventions.md`.
- JPEG quality and metadata carry-over details, matching Share's corrected
  photos.
