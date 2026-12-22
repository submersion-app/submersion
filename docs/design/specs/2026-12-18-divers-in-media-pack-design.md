# Divers in media, slice 2: the diver detector in the model pack

Date: 2026-12-18. Part of issue #5887. Slice 2 of the programme in
[2026-12-18-divers-in-media-design.md](2026-12-18-divers-in-media-design.md),
whose slice 1 (both engines run a diver detector) merged as PR #5889.

## Why

Slice 1 taught both engines to run a diver detector named by a
`peopleDetector` block, but no pack carries one, and the block's numbers
in the programme spec are placeholders. Slices 3 and 4 put marks on divers
in photos and video, so the bar a mark appears at decides how often a diver
is found and how often a rope, a bag or a second box on the same diver
shows up as a stray "Who is this?" mark. This slice builds the model for
both engines, measures it on what the app actually runs, and sets the
numbers from that measurement.

## Goals

- The published general-purpose RF-DETR Nano converted for Core ML and
  ONNX through the pack pipeline's own exporters and checks.
- A diver test set with every box judged, public and rerunnable, plus a
  check on frames from the maintainer's own videos.
- `scoreThreshold`, `suppressIoU`, `maxBoxes` and `inputSize` set from
  measurement, by the rule below.
- An answer to the programme's open question on boxes on a rope or bag
  beside a diver.
- The licence and credit line confirmed.
- A manifest carrying the block and the two model files, built from the
  published manifest, ready for a test pre-release.

## Non-goals

- Training or fine-tuning a model. The ready-made weights' "person" class
  is used as it is.
- Anything a diver sees in the app. Slices 3 to 5 own that.
- Publishing the pack as the latest release. That is the maintainer's
  decision, taken when slice 3 ships (see Publishing).
- VDD-C or other labelled diver sets of unknown licence.

## Anti-goals

- A bar measured on something that does not ship. PyTorch's `predict` on
  JPEGs differs from both engines as much as the shipped animal path does
  (programme spec, Testing).
- The maintainer's frames, or labels drawn on them, in the public repo.
- A library scanned again: the block stays out of `detectorSetId`, and no
  animal model, naming file or measured bar changes.

## Decided by the maintainer

- **The test set.** Openly licensed diver photos and diver videos from
  Wikimedia Commons, every box judged, committed so anyone can rerun the
  measurement. They decide the published numbers. Frames from the
  maintainer's own videos (a local folder of 438 videos, mostly GoPro
  MP4) are a second check, measured locally, with only
  totals recorded.
- **The rule for the bar.** The lowest score at which at least 9 in 10
  marks are real divers. Below that, stray marks are too common; above it,
  divers are lost for nothing.
- **How it is built.** By extending the species-pack pipeline as it
  handles the animal detectors (Approaches).
- **Who labels his frames.** The builder, by eye, as for the public set.
  The builder sees images through its model service, so the frames pass
  through it while being labelled; the maintainer accepted that. They are
  never written outside `build/`, and nothing drawn from them but totals
  is committed.
- **Publishing waits.** Slice 2 ends with the files built and, on the
  maintainer's go, a test pre-release.

## Approaches

1. **Extend the species-pack pipeline (chosen).** Convert beside the fish
   detector in `models.py`, fetch the test set as `fetch_testset.py`
   fetches its Commons diver photos, score through the vision tool, which
   compiles the app's own `VisionPipeline.swift`, and add the block to the
   published manifest as `add_names.py` adds `names.json`. Reuses the
   exporters, the conversion checks, the licence handling and the
   cross-engine method slice 1 settled.
2. **Measure in PyTorch alone and copy the numbers in.** Cheapest, but it
   sets the bar on what does not ship. Rejected.
3. **A separate pipeline for people.** Duplicates the converters and their
   checks. Rejected.

## The design

### 1. The model

- **Source.** The RF-DETR Nano COCO checkpoint as the `rfdetr` package
  publishes it, fetched once into `build/` and pinned by SHA-256 in the
  code, as `fetch_detector` pins the fish detector.
- **Conversion.** Core ML at 16-bit and ONNX with 16-bit weights, through
  the same exporters as the fish detector (`model.export`,
  `onnx_models.weights_to_float16`, `onnx_models.save_checked`). Each is
  checked against PyTorch as `_compare_detector` checks the fish
  detector, comparing the "person" class (index 1 of 91) rather than the
  best class. The pipeline's test scene is drawn fish, on which a person
  scores nowhere near the check's floor of 0.5, so the people check uses
  one Commons diver photo from the public set instead, pinned in code by
  its URL and SHA-256 and fetched with the set (builder's call, made in
  review).
- **Files.** `detector-people.coreml.zip` and `detector-people.onnx.zip`,
  zipped as the other models are. About 50 MB each.
- **Licence and credit.** Apache 2.0, confirmed against the
  [official repository's LICENSE](https://github.com/roboflow/rf-detr/blob/develop/LICENSE)
  and its README, which lists Nano detection under Apache 2.0 (only Atto,
  Femto, Pico, XL and 2XL fall under Roboflow's Platform Model License).
  The pack already credits RF-DETR (Apache-2.0, Roboflow) for the fish
  detector's architecture. A new credit names the weights: "RF-DETR Nano
  (COCO)", Apache-2.0, "Roboflow. The published general-purpose weights,
  trained on COCO; only the person class is used, to find divers."

### 2. The test set

Three parts, each chosen by a seeded hash as the accuracy set is, so a
rerun picks the same files.

- **Commons photos (public).** Every openly licensed JPEG (CC0, CC BY,
  CC BY-SA, read by the existing `commons_licence`) in the categories the
  pipeline already reads for diver photos, "Underwater photographs of
  divers" and "Underwater divers", plus their subcategories one level
  down. Target 300 photos, all of them if fewer.
- **Commons video frames (public).** Openly licensed videos (WebM or Ogg)
  from Commons diving categories, the list recorded in code. Frames taken
  every 2 seconds with `ffmpeg`, at most 10 per video, target 300 frames.
  Each frame is saved as a PNG at the video's own size.
- **The maintainer's frames (local only).** About 200 frames from
  that folder, spread evenly across the videos: at most 5 per video,
  from as many videos as the target allows. The folder is passed as an
  argument and never written down. Frames and labels stay in `build/`,
  which git ignores; only the totals of section 4 leave it.

Frames with nobody in them stay in the set: they show whether a fish, a
rock or a fin draws a diver box.

Each public file keeps its title, author, licence and page in a CSV
committed under `testdata/`, as the accuracy set keeps its photos. The
images themselves are not committed; the fetch reproduces them.

### 3. Labelling

Nobody draws boxes. The diver detector runs over the set through the vision
tool at a low score (0.1) with the loosest suppression measured (0.7) and
no cap, and its boxes go on contact sheets, each box cropped with a margin
and shown beside the whole image. Suppressing at 0.7 before labelling
drops the many near-copies an RF-DETR model gives at low scores; a box
suppressed at 0.7 is suppressed at 0.5 and 0.6 too, so the tighter
settings are measured from the same labels. A person whose only boxes
score below 0.1 counts as a miss, and the bar search starts at 0.1
(builder's call, made in review, to keep the labelling to a few thousand
boxes). Each box is labelled:

- **diver:** a person, whole or partly in view, in the water or out of it
  (a snorkeler or someone on a boat counts: anyone a diver may want to
  name);
- **duplicate:** any box on a person other than that person's
  highest-scoring box, so the count stays consistent with best-first
  suppression;
- **other:** anything else (rope, bag, reel, fin alone, fish, rock).

Each image also gets a count of the people in it that no box covers at
all. Those are misses at every bar.

The labeller is the builder, by eye, for every part, in one pass per sheet, with a second
pass over every box labelled diver below a score of 0.3 and every other
box above 0.3, where a wrong label would move the bar. The public labels
are committed with the CSV.

### 4. Measuring

`people_score.py` reads the vision tool's boxes and the labels and, for each
`suppressIoU` in 0.5, 0.6 and 0.7 and each score from 0.10 to 0.95 in steps
of 0.01, applies the app's reading in its order (threshold, then
suppression best first, then the cap) and counts:

- **marks:** the boxes left;
- **real marks:** those labelled diver (a duplicate that suppression did
  not remove is not real);
- **divers found:** people with a real mark;
- **all divers:** people with a diver box at any score, plus the misses.

It reports, per setting, the share of marks that are real and the share of
divers found, with Wilson intervals, for each of the three parts and for
the two public parts together.

**Choosing the numbers:**

- **`suppressIoU`:** the value that finds the most divers at the bar on the
  public set. A tie goes to 0.7, the reading slice 1 shipped with.
- **`scoreThreshold`:** at that `suppressIoU`, the lowest score at which at
  least 90% of marks on the public set are real (the maintainer's 9 in 10,
  read as the measured share; the interval is reported beside it).
- **`maxBoxes`:** the most real divers in any one public image, rounded up
  to the next multiple of 4, and never below 12.
- **`inputSize`:** the model is also exported and measured at 576 px
  (RF-DETR sizes are multiples of 32; 576 is 1.5 times 384). 384 stays
  unless 576 finds at least 5 more divers in 100 at the bar on the public
  set. The 576 run's boxes take the 384 labels where they match a labelled
  box at an IoU of 0.7 or more, and only the rest are labelled by eye; both
  sizes are counted against the same people (everyone either size boxed,
  plus the misses), so the comparison is fair (builder's call, made in
  review). The time per image at each size is recorded for slice 3, which
  owns the memory floor.
- **`id`:** `rfdetr-nano-coco-person-<inputSize>-<YYYYMMDD>`, changing with
  the model or any number.

**The maintainer's frames** are measured with the chosen numbers and
reported beside the public result. If their share of real marks falls
below 90%, or they find fewer than 3 in 4 of their divers while the public
set finds more, the numbers are not fixed: both results go to the
maintainer first.

**Boxes on a rope or bag.** No filter beyond the bar and suppression. By
construction at most 1 mark in 10 is not a diver, and the report lists the
stray marks left at the bar by kind (duplicate, rope or bag, other). If the
bar the rule gives finds fewer than 7 in 10 divers on the public set, the
rule is costing too much, and that goes to the maintainer instead of a
filter being invented.

### 5. Measuring what ships

- **Core ML scores.** The vision tool takes the people model with a
  `--people` path, sends the manifest's `peopleDetector` block to
  `VisionModelSettings`, fails on `peopleProblem`, and writes `people` and
  `peopleFailure` in each result (the patch slice 1 used in a scratch
  copy).
- **ONNX matches.** The ONNX model is checked against Core ML with the
  programme spec's accepted bar: every input pre-drawn at the model's
  input size, a Python ONNX Runtime reference read as `readPeople` reads it
  and capped at `maxBoxes`, and each engine against the reference and
  Swift against Dart giving the same boxes at an IoU of 0.9 or more, score
  differences reported. Run over the public set at the chosen numbers,
  through `tool/species_vision_onnx` in the app, which reports people
  boxes since slice 1.
- **Video frames.** The app decodes video itself; the measurement decodes
  with `ffmpeg`. Both give the same pixels for the same frame apart from
  colour conversion, which the pre-drawn sRGB inputs of the engine check
  already cover. This is a known approximation, recorded in the report.

### 6. The manifest

`add_people.py` (the pattern of `add_names.py`) reads the published
manifest and refuses it unless its SHA-256 is the one pinned in code for
the base release (2026.11.20.0513 today), so a stale local copy, like the
one that once carried old credits, cannot be built on. A new pack version
before publishing means updating that pin on purpose, and the test
pre-release copies that release's files (builder's call, made in review).
It writes a manifest
that adds the `peopleDetector` block, the two model files with their sizes
and digests, and the new credit. Nothing else changes: not `detectorSetId`,
not the naming, not any other file.

### 7. Publishing

The app takes a same-version manifest in place only when its naming
levels, credits, names file or other engines' files change. A new block and
model file do not qualify, so:

- **Same pack version (proposed).** Devices that already have the pack
  download only the 50 MB diver model, once slice 3 teaches the app to take
  a same-version manifest that adds one, as it takes `names.json`. Until
  then an installed pack does not see it.
- **A new pack version.** No app change, but every device downloads the
  whole pack again (about 633 MB) for 50 MB of new model.

A pack published before slice 3 would have devices download a model they
leave unused, since diver detection is off in release builds. So nothing
is published in this slice. On the maintainer's go, a test pre-release
(its own tag, holding a copy of every published file plus the new ones,
as pack 0356 was copied) lets a development build point at it.

### 8. Records

- The species-pack pull request carries the code, the public labels and
  CSV, the measurement report (public totals and the maintainer's totals)
  and the engine check's result. It links issue #5887 as a part.
- In the app, the developer guide's people detector section gets the
  measured numbers and the test set, and the programme spec's placeholder
  note points here.

## Testing

As the species-pack repo tests today: pure modules with standard-library
tests that run in CI, written first; the model work checked by running.

- The test set rules: the seeded choice, the licence filter, frame times
  (every 2 s, at most N per video), the even spread across videos.
- The reading in `people_score.py` against hand-computed cases: threshold
  then suppression then cap; a duplicate kept by a loose `suppressIoU`
  counts as not real; misses count at every bar; the choice rules for each
  number, including the ties and the floor of 12.
- `add_people.py`: the published manifest unchanged apart from the block,
  two files and one credit; a manifest that is not the published one
  refused; `detectorSetId` unchanged.
- The conversions pass their checks against PyTorch.
- The engine check meets the bar above, recorded in the pull request.

## Left to the builder

- Names of new modules, functions and stages beyond those named here.
- The Commons video categories, recorded in code.
- The contact sheet layout.
- The report's exact layout.

## Open for the maintainer

- Same pack version or a new one when the pack is published (section 7).
  Same version is proposed; it needs slice 3's app change.
