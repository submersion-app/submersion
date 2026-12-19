# Divers in media: finding and following divers in photos and videos

Date: 2026-12-18. Release: v1.8.9 for the first slice.

This document covers a programme of five pull requests and specifies the
first one, the engines, in full. Each later slice gets its own short design
when it is built.

## Why

Marine life is found for the diver: a detector marks each animal, the diver
confirms a name, and in a video the name follows the animal while it plays
and into exported clips. People are not. A diver can tag themself or a buddy
on a photo or a paused video frame (issue #1745), but every box is placed by
hand, and in a video a tag is one frozen moment that shows only when paused
near it.

The request: when several divers are in a photo or video, identify each one,
the way species are identified. A library of dive media is often mostly
video, hundreds of clips to a few dozen photos, so hand-placing a box per
diver per paused frame does not scale. The app should find the divers, and
the diver should only say who each one is.

## Goals

- The app marks each diver it finds in a photo or a video, as it marks each
  animal.
- The diver names a mark by picking themself or a buddy; that creates an
  ordinary people tag.
- In a video, a named diver's name follows them while it plays and can be
  included in an exported clip.
- It works wherever marine life identification runs: iPhone, iPad, Mac,
  Android, Windows and Linux.
- Media already scanned for animals gets its divers found without scanning it
  for animals again.

## Non-goals

- Telling divers apart automatically. Masks, hoods and similar gear make it
  unreliable; the app finds a diver and the diver says who it is.
- Suggesting a name on look-alike marks ("Sam?"). It is the intended second
  step, after its own trial of whether look-alike matching works.
- Naming a mark without the diver. A wrong match would put a name on a
  stranger unseen.
- Syncing unnamed marks. They are derived data any device with the model can
  compute again; names sync, as people tags already do.
- A separate download or setting. Diver finding comes with the marine life
  model and follows its setting.

## Anti-goals

- Diver detection changes or breaks animal identification: different animal
  boxes, a pack that no longer loads, or a library scanned again for animals
  because a diver detector arrived.
- A pack carrying the diver detector that an older app version refuses.
- A name shown on someone the diver did not name.

## Evidence

A throwaway trial on 78 openly licensed photos of divers (the Wikimedia
Commons set the pack's accuracy work already holds), boxes judged by eye in
one pass:

| Detector | Divers found underwater |
| --- | --- |
| RF-DETR Nano, the published general-purpose weights, "person" class, score 0.3 or more | about 38 of 42 |
| Apple's built-in person detection (`VNDetectHumanRectanglesRequest`) | 2 of 42 |

The four it missed were two tiny distant divers, one inside a shark cage and
one in near darkness. In about 8 photos it drew a second box on the same
diver or on a rope or bag beside one, mostly at low scores. The 78 photos
took under 3 seconds on a Mac. The trial used photos, not video frames, so
video is expected to do somewhat worse on small and blurred divers.

## Approaches considered

1. **A diver detector in the model pack, run in the same pass as the animal
   detectors (chosen).** Works on every platform with an engine. Frames are
   decoded once. The video tracker links boxes without caring what is in
   them, so following a diver reuses it. Costs work in three places: the pack
   pipeline, the Core ML engine (Swift) and the ONNX engine (Dart).
2. **The platform's built-in person detection.** Smallest, with no download,
   but Apple devices only, and the trial shows it nearly blind underwater.
   Rejected.
3. **Reusing the boxes the animal detectors already draw.** They catch a
   diver only by accident. Rejected.

For the detector itself: the pack's fish detector is RF-DETR Nano, and the
pack pipeline already converts that architecture to Core ML and ONNX. The
published general-purpose RF-DETR Nano knows "person" among its classes, so
the ready-made model is used and nothing is trained. In the pack it is about
the size of the fish detector, roughly 50 MB against 633 MB for the pack.

## The programme

| # | Slice | Repository | What the diver sees |
| --- | --- | --- | --- |
| 1 | Engines: both engines can run a diver detector and report diver boxes for photos and video frames | app | Nothing |
| 2 | Pack: build, convert and measure the diver detector; set its score bar and overlap setting | species-pack | Nothing until a pack is published, which is the maintainer's decision |
| 3 | Photos: "Who is this?" marks, naming creates a people tag, catch-up for photos already scanned | app | Divers marked on photos |
| 4 | Video: diver tracks, catch-up for videos already scanned, names follow while playing | app | Divers marked and followed in video |
| 5 | Export: diver names in exported clips | app | Names in exports |

Slice 1 comes before slice 2 because the pack pipeline builds the app's own
`VisionPipeline.swift` into its vision tool, to measure exactly what ships.

Decided for the later slices, so slice 1 does not close them off:

- **Naming is by hand.** Each mark is named by the diver. An unnamed mark
  stays quiet and never appears in an export.
- **Unnamed marks are device-local.** Detected divers are stored in the
  device-local cache database, like crop embeddings. Named divers are people
  tags in the synced logbook.
- **Catch-up is a diver-only pass.** No existing path runs one detector over
  media that already has a current run, and a library that uses marine life
  identification is already scanned. Slices 3 and 4 add a pass that runs only the
  diver detector. Its engine entry point is added then, when it has a caller.
- **One tracking issue** for the programme; each pull request links it as a
  part.

## Slice 1: the engines

### What it delivers

Given a pack that carries a diver detector, both engines can load it, run it
on the image or frame the animal detectors already see, and return the diver
boxes as a separate list. Nothing consumes that list yet, and nothing in a
release build asks for it, so a release build behaves exactly as before.

### 1. The manifest block (decided)

The diver detector is a new optional top-level block, `peopleDetector`. It is
not an entry in `detectors`: that list is capped at two, everything in it is
merged, cropped and named as an animal, and its ids make up `detectorSetId`,
which decides whether a library is scanned again.

```json
"peopleDetector": {
  "id": "<changes with the model or any setting>",
  "format": "rfdetr",
  "file": "detector-people",
  "inputSize": 384,
  "mean": [0.485, 0.456, 0.406],
  "std": [0.229, 0.224, 0.225],
  "scoreThreshold": 0.5,
  "maxBoxes": 12,
  "classIndex": 1,
  "suppressIoU": 0.7
}
```

The numbers above were placeholders. Slice 2
(`docs/design/specs/2026-12-18-divers-in-media-pack-design.md`) measured
them: `inputSize` 384, `scoreThreshold` 0.35, `suppressIoU` 0.5,
`maxBoxes` 12; the developer guide has the results.
`classIndex` is the index of the class to keep among the model's class
scores. `suppressIoU` is above 0 and at most 1.

- No format bump. Parsing reads only the keys it names, so an older app
  ignores the block and the pack stays usable for it. An older app does
  download the extra model file listed for its engine and leaves it unused.
- **A block this build cannot read never fails the pack.** An unknown
  `format`, a missing or malformed field, or a `file` that collides (ignoring
  case) with a detector's file or the classifier's makes diver detection
  unavailable, with the reason logged; everything else about the pack parses
  as before. A later pack can then change the block without stranding this
  build's marine life identification.
- The block is unavailable on an engine whose model file the pack does not
  list.
- `detectorSetId` does not include the people detector's id. The id is
  exposed on its own for the later slices to record what found a diver.

### 2. Installing

The pack store unpacks `<file>.<engine>.zip` when the block is readable and
the file is listed, alongside the other models, and the installed pack
exposes its path, null when there is none.

**A pack installed by an older app is repaired (decided, the author's
call).** An older app downloads the people model's zip and leaves it in the
pack folder without unpacking it, since it unpacks only the models it knows.
After the app updates, the block is readable and the zip is there but the
model folder is not. The store unpacks that leftover zip, when it reads the
installed pack or at launch, so the device finds divers without waiting for
the next pack version. A zip that will not unpack leaves the path null and is
logged; it never makes the pack unusable.

### 3. The models handed to an engine

`VisionModels` gains an optional people detector: the fields of a
`VisionDetector` plus `classIndex` and `suppressIoU`. It is part of equality
and of the map sent to the native engine, so an engine reloads when it
changes. `withBoxLimit`, the diver's limit on animals per photo, leaves it
alone: the pack's own `maxBoxes` governs.

`VisionModels.fromManifest` takes an optional people detector path. The two
production callers pass one only when a new build flag is on:

- `diverDetectionEnabled` in `lib/core/constants/feature_flags.dart`, off by
  default, on with `--dart-define=DIVER_DETECTION=true`. Slice 3 turns it on
  by default once the memory floor has been measured again with the extra
  model loaded.

With the flag off, the model is never loaded, so memory use and scan time do
not change.

### 4. What an engine does with it

The same on both engines, and they must agree, as the animal pipeline's two
implementations do:

1. Prepare the detector's input from the image or frame already decoded.
2. Read the RF-DETR output for one class: each query scores the sigmoid of
   its logit at `classIndex`. (The animal reading takes the best logit over
   all classes; that path does not change.)
3. Keep boxes at or over `scoreThreshold`, clamped to the image, best first.
4. Drop a box that overlaps a better kept box by `suppressIoU` or more.
5. Keep at most `maxBoxes`.

Boxes are normalised 0 to 1 against the oriented image, the convention animal
boxes and people tags already share. They are not merged with animal boxes,
not cropped and not embedded.

Results:

- A photo: `VisionAnalysis.people`, a list of box and score.
- A video: `FrameDetections.people`, the same for each sampled frame.

**"Looked and found nobody" is told apart from "did not look" (decided, the
author's call).** The list is null when no people detector ran on that photo
or frame, whether none was loaded or it failed, and empty when one ran and
found nobody. The later slices record which media has been checked for
divers; with one empty list for both, a photo whose people run failed would
be stored as checked and never caught up. Over the method channel and the
worker's messages an absent `people` means did not look.

**A people detector that fails never costs the animal result.** A model that
will not load, a `classIndex` outside the model's classes or a failed run
gives a null people list; the animal detections of that photo or frame are
returned as they would have been. The engine reports the reason to Dart with
the result, and Dart logs it once per load, since the Swift plugin has no
logging of its own that the app's log shows.

**After a failure the people detector stays off until the models are loaded
again (decided, the author's call).** It is not retried on the next photo or
frame. On Windows, where a failing model moves every model to the next
device, a people model that fails alone is simply off on that device: it is
not opened on a second device beside the animal models.

Per engine:

- **Core ML** (`VisionPipeline.swift`, `VideoScanner.swift`): an optional
  people model beside the one or two animal models; the replies to `analyze`
  and each `detectVideo` frame carry a `people` list. Every piece of new
  Swift the pipeline uses lives in `VisionPipeline.swift` itself: the pack
  pipeline's vision tool and its pinned merge check compile that file alone.
- **ONNX** (`pipeline/detector_reading.dart`, `pipeline/onnx_pipeline.dart`,
  the worker and the engine): an optional people runner. The worker today
  finds the classifier as the last opened model; that split is made explicit
  so a third kind of model cannot be mistaken for it. The Windows crash guard
  covers the extra model once it is in the opened list.

The ONNX command-line tool under `tool/` that the pack pipeline uses reports
people boxes too, so slice 2 can compare the engines.

### 5. What does not change

- Animal detection, merging, cropping, naming, tracking and stored rows.
- `detectorSetId`, the refresh rules and every stored run.
- The pack format version and the packs published today.
- The memory floor, since nothing loads the model in a release build.

## Testing

Unit tests, written first:

- Manifest: the block absent; present and read; each unreadable case leaves
  the rest of the manifest parsed and the people detector absent; the file
  collision; `detectorSetId` unchanged by the block.
- Pack store: the model is unpacked and its path exposed when listed, absent
  otherwise; a pack without the block installs as today.
- `VisionModels`: the channel map with and without it; `withBoxLimit` leaves
  it alone; equality.
- Reading: one-class scores against computed vectors, including a model with
  many classes where another class scores higher; the threshold, clamp,
  suppression and cap, in that order; an out-of-range `classIndex`.
- ONNX pipeline, with stand-in runners: people returned separately for a
  photo and a frame; animal output identical with and without a people
  runner; a failing people runner leaves the animal output intact, gives a
  null people list with its reason, and is not run again until reload.
- Channel engine: `people` decoded for a photo and for video frames; an
  absent key reads as null (did not look), an empty list as looked.
- Pack store: a leftover people zip from an older app's install is unpacked;
  one that will not unpack leaves the path null and the pack usable.

Cross-engine check, done by hand and recorded in the pull request: the
published weights converted to Core ML and ONNX in a scratch folder, then the
Swift pipeline, the Dart pipeline and a reference run over the 78 trial
photos. The bar (amended 2026-12-18, accepted by the author):

- The inputs are identical for every side: each photo pre-drawn at the
  model's input size (384 px), so no engine resamples, and colour-converted
  to sRGB in the reference as the engines convert it.
- The reference is the same ONNX model run by ONNX Runtime in Python, read
  one class as `readPeople` reads it, and capped at the block's `maxBoxes`
  as both engines are.
- Each engine against the reference, and Swift against Dart, give the same
  boxes, matched at an IoU of 0.9 or more, with the score differences
  reported.

The first bar, each engine against the original PyTorch model's `predict` on
the JPEGs, is not used: `predict` resamples and decodes differently from both
engines, and the animal path already shipping differs between Swift and Dart
on the same JPEGs as much as the people path does. On it both engines missed
alike (18 and 19 photos of 78) for that reason alone.

Result for slice 1: Swift against Dart, 185 boxes, no photo differing,
largest score difference 0.027; the reference against each engine, 184
boxes, no photo differing, largest score difference 0.011 against Dart and
0.027 against Swift.

A photo that fails the bar is investigated and fixed before the pull request
merges. The app repository has no Swift test target; the macOS and iOS builds
in CI compile the Swift.

## Left to the builder

- Names of the new types, fields and private helpers, and how the Swift is
  arranged.
- Whether the people detector reuses `VisionDetector` by composition or a
  sibling class.
- The exact log lines.
- Where in the developer guide (`docs/developer/species-identification.md`)
  the manifest block, the flag and the reading are described; they must be.

## For slice 2 to settle

- The measured `scoreThreshold`, `suppressIoU`, `maxBoxes` and `inputSize`.
- The weights' licence and the pack's credit line, confirmed before anything
  is published.
- Whether the extra box on a rope or bag beside a diver needs more than a
  score bar.
