# Species Identification

Marine life identification finds fish and other animals in a diver's
photos and videos on the device and suggests what they are (issues #4668,
#4675 and #4691). The design is in
[the program overview](../design/specs/2026-11-17-marine-life-identification-program-design.md),
[the first piece](../design/specs/2026-11-17-marine-life-identification-1-photos-design.md)
(photos) and
[the second](../design/specs/2026-11-17-marine-life-identification-2-video-design.md)
(video), with packs of one or two detectors in
[the two detectors design](../design/specs/2026-11-17-marine-life-two-detectors-design.md),
and Android, Windows and Linux in
[the third piece](../design/specs/2026-11-19-marine-life-identification-3-other-platforms-design.md).

The feature is on for divers on iPhone, iPad and Mac, with Core ML, and on
Android, Windows and Linux, with ONNX Runtime. This page is for working on
it.

## Where it is on

The flag is `marineLifeIdEnabled` in `lib/core/constants/feature_flags.dart`.
It is on by default wherever an engine runs (asked of `visionEngineRuns`):
Core ML on iPhone, iPad and Mac, and the ONNX engine on Android, Windows and
Linux. A build made with `--dart-define=MARINE_LIFE_ID_ONNX=false` leaves the
ONNX platforms out; only the exact word `false` does, and any other value
leaves them on. The web never has it. A build turns it off everywhere
with:

```bash
flutter run -d macos --dart-define=MARINE_LIFE_ID=false
```

The [release gate design](../design/specs/2026-11-18-marine-life-release-gate-design.md)
records why it is on: the first published pack carries both detectors (the
Community Fish Detector, whose authors leave the terms of its weights to the
user, and FathomNet's Megalodon, CC BY 4.0 but trained with AGPL code), and
its confidence bars come from measured accuracy. Each detector set measured
on the 9,151-candidate list (packs `2026.11.18.0030` and `2026.11.18.0356`)
is written with its bars; any other pack, a rebuilt candidate list included,
is marked `provisional` until the scorer is run on it, so a pack to publish
is checked for `"provisional": false` first.

Phones and tablets need 8 GB of memory at launch: the floor is `MemoryFloor`
in `MemoryReading.swift`, 6.5 GiB as the device reports it, checked by
`packages/submersion_vision/tool/check_floor.sh` in the Build iOS job.

Diver detection (issue #5887) has its own flag, `diverDetectionEnabled` in
`lib/core/constants/feature_flags.dart`, on by default on every engine:
the engines get the installed pack's people detector wherever marine life
identification runs, so devices under the memory floor never load it. A
build made with `--dart-define=DIVER_DETECTION=false` turns it off; then
the people model is never loaded, so memory use and scan time do not
change. It was turned on after the memory was measured with the extra
model loaded: on an iPhone 17 Pro Max with Core ML, and in ONNX Runtime on
a Mac for the ONNX engine, which no 8 GB Android phone has run yet (see
[the phone memory findings](../design/findings/2026-11-17-marine-life-phone-memory.md#with-the-diver-model-issue-5887)).

The setting is Settings, Data, Photos and videos, Species identification,
under its own Species header (issue #4773). Where the model can run and none
is installed, the app also offers the download on a dive's Species card (for
dives with photos or videos), in the photo and video species sheet, and on
the Species page: `speciesDownloadPromptProvider` decides, without asking
the network. Its close button sets `species_id_download_prompt_dismissed` on
this device, and removing the model sets it too; to see the offer again,
clear that preference.

## How it fits together

| Part | Where |
| --- | --- |
| Native engine (Core ML) | `packages/submersion_vision/` (video passes in `VideoScanner.swift`) |
| ONNX engine (Android, Windows, Linux) | `lib/features/species_id/data/engines/onnx/` (pure pipeline in `pipeline/`), ONNX Runtime bindings and build hook in `packages/submersion_vision/` |
| Pack format, download, install | `lib/features/species_id/data/pack/` |
| Naming and decision rules (pure Dart) | `lib/features/species_id/domain/services/` |
| Analysis queue | `lib/features/species_id/data/services/media_identification_service.dart` |
| A video's scan, chunk by chunk | `lib/features/species_id/data/services/video_identification_scan.dart` (naming in `video_identification_scan_naming.dart`) |
| Tracking, scan order and labels (pure Dart) | `lib/features/species_id/domain/services/video_tracker.dart`, `video_scan_order.dart`, `video_identification_rules.dart`, `track_labels.dart` |
| Labels over a video | `lib/features/species_id/presentation/widgets/video_identification_layer.dart` |
| Where the diver is watching | `lib/features/species_id/presentation/widgets/video_playhead_reporter.dart` |
| Viewer trigger and suggestions | `lib/features/species_id/presentation/widgets/` |
| Settings page | `lib/features/species_id/presentation/pages/` |
| Pack builder | [submersion-app/species-pack](https://github.com/submersion-app/species-pack) |

What is stored:

- Identifications and the diver's decisions: the main database,
  `media_identification_runs` and `media_identifications`. Synced since
  v381 (see [Sync](#sync)).
- Crops of named identifications: the main database,
  `media_identification_crops`, synced. Crops of unnamed ones:
  `<application support>/species_id/crops/`, this device only.
- A video keeps only the clearest crops of each species (issue #5032):
  `videoCropsToDrop` keeps 3 named and 3 unnamed per group
  (`cropGroupKey`, the best name's GBIF key), named ones ranked accepted,
  then suggestable, then the rest, by box size; claimed tracks always keep
  theirs. Rows are never trimmed, only crops. `VideoCropCapper` applies it
  after each scan chunk, after a scan and after a rename, and
  `trimVideoCropsAtLaunch` for what is already stored. Readiness counts a
  track's crop per group, and `identificationCropProvider` shows a dropped
  one's largest kept crop of the group instead.
- Crop embeddings: the device-local cache, `identification_embeddings`.
  Never synced.
- The installed pack: `<application support>/species_id/pack/`, excluded
  from device backups (on Android by the backup rules in
  `android/app/src/main/res/xml/`, since no runtime call can exclude a
  folder there).

**People.** When the models carry a people detector, each engine runs it on
the photo the animal detectors already see and returns its boxes apart from
theirs (`VisionAnalysis.people`): null means it did not look (none loaded,
or it failed), an empty list that it looked and found nobody. A video
frame's people (`FrameDetections.people`) stay null for now: no video
tracker reads them yet, so neither engine runs the people model over a
sampled frame. A query scores the sigmoid of its logit at
`classIndex` alone (the animal reading takes the best class); boxes at or
over the threshold are clamped, then taken best first, each dropped if it
overlaps a kept one by `suppressIoU` or more, at most `maxBoxes`. That is
`readPeople` in `pipeline/detector_reading.dart` and `detectPeople` in
`VisionPipeline.swift`, which must agree. A people model that will not load
or fails never costs the animal result: the people list is null, the reason
travels with the result (`peopleFailure`), the engine logs it once per
load, and it stays off until the models load again. On Windows it never
moves the animal models to another device.

## The ONNX engine

Android, Windows and Linux run the pack's models through ONNX Runtime 1.28
(`OnnxVisionEngine`). The work around the models (resizing, reading boxes,
merging, cropping, fitting) is Dart, ported step for step from
`VisionPipeline.swift` and tested with fake model runners; the merge tests
mirror species-pack's `merge_check.swift` case for case. The models run in a
worker isolate; photos are decoded by Flutter's own decoder; video frames
come from a small native reader on the `submersion_vision/frames` channel
(Kotlin on Android, Media Foundation on Windows). Linux reads frames through
the `ffmpeg` command instead (`FfmpegFrameReader`): `ffprobe` gives a video's
size, turn and length, and pass 1 keeps one `ffmpeg` per open video piping
scaled RGBA to stdout, each frame's time read from the `showinfo` filter on
stderr. Video scanning on Linux is on only while `ffmpeg` and `ffprobe` are on
PATH (`linuxFfmpegFound`, looked for at startup and whenever the settings
pages open). Pass 1 on Android decodes each chunk in
order with one `MediaCodec` (`SequentialFrames.kt`), turning the decoder's
YUV into RGBA itself; a video the decoder cannot read that way (a 10-bit
stream on some phones) falls back to `MediaMetadataRetriever` a frame at a
time, which also reads pass 2's exact frames. The retriever sets up a
decoder for every frame, which left a 4K chunk running for minutes on a
mid-range phone (issue #5141).

ONNX Runtime ships through `packages/submersion_vision/hook/build.dart`,
which downloads the pinned official package for the target (Maven for
Android, NuGet `Microsoft.ML.OnnxRuntime` for Linux, NuGet
`Microsoft.Windows.AI.MachineLearning`, Windows ML, for Windows), checks it
and each library against the hashes in `lib/src/ort/ort_release.dart`, and
ships the libraries as code assets. Apple builds and the web get none. CI
checks the Android archive (`scripts/checks/check_native_libs_present.py`, ONNX
Runtime on arm64-v8a and x86_64 only) and the desktop bundles
(`scripts/checks/check_bundled_native_assets.py`).

On Windows the models open on a hardware engine Windows ML offers (a GPU or
NPU vendor's, registered from its catalogue in `hardware_engines.dart`),
then DirectML, then the processor. The session picks the hardware devices
itself (`chooseHardwareDevices`) and never hands Windows' software renderer,
the Microsoft Basic Render Driver, to an engine: that ends the process, and
ONNX Runtime's own prefer-GPU policy does it on a PC without a display driver
(`docs/design/findings/2026-11-20-windows-ml-unpackaged.md`). A vendor engine
that is not on the PC is fetched once, as part of the pack's download; an
installed one is prepared again at each launch, which downloads nothing. A
device that ends the app twice in a row while a model opens on it or first
runs there, at the first load or in a fallback after a failed run, is skipped
from then on (`device_crash_guard.dart`: the worker notes each device before
opening or first running a model there; one strike is forgiven, since closing
the app mid-load leaves the same note, and a run that returns on a device clears its strike; never
the processor), so one bad driver cannot make the app close at every launch.

Devices need 8 GB at launch (`androidMinimumMemoryBytes` and
`pcMinimumMemoryBytes` in `device_memory.dart`, 6.5 GiB as reported). A build
for measuring a smaller phone lifts the floor:

```bash
flutter build apk --dart-define=MARINE_LIFE_ID_IGNORE_FLOOR=true
```

The package's tests run the real ONNX Runtime. On Linux and Windows they load
the hook's library (CI runs both, on the processor); on a Mac they need ONNX Runtime's macOS library (from the same NuGet
package, `runtimes/osx-arm64/native/libonnxruntime.dylib`) named in
`SUBMERSION_ORT_LIBRARY`, and skip without it:

```bash
cd packages/submersion_vision && SUBMERSION_ORT_LIBRARY=/path/to/libonnxruntime.dylib flutter test
```

The pack's scorer measures this engine with the app's own code through a
scoring runner, `tool/species_vision_onnx/species_vision_onnx_test.dart`,
which runs under Flutter's test host (so photos are decoded by Flutter's own
decoder, as in the app) and writes the Swift vision tool's JSON lines. It
runs only when `SPECIES_VISION_REQUEST` names a request file:
`{manifest, detectors, classifier, cropFit, detectorBoxes, photos, out,
ortLibrary}`. species-pack's `score.py --engine onnx` writes the request and
runs it. `test/features/species_id/data/onnx/onnx_worker_real_test.dart`
runs the worker isolate end to end through real ONNX Runtime with two
constant-output models (`tool/species_id/make_fake_onnx_models.py`).

To move to a new ONNX Runtime, replace the headers in
`packages/submersion_vision/third_party/onnxruntime/`, regenerate the
bindings (`cd packages/submersion_vision/tool/ffigen && dart pub get && dart
run ffigen_ort.dart`; a package of its own because ffigen needs a newer
`code_assets` than the app), and update every URL and hash in
`ort_release.dart`.

## Building a pack

The builder lives in its own repository,
[submersion-app/species-pack](https://github.com/submersion-app/species-pack)
(issue #4769). Clone it beside this one, as `species-pack`: every pack
command in this guide runs in that clone, and finds the app through
`SUBMERSION_APP` or, without it, the `submersion` clone beside it. Its work
folders go in its own `build/`. It needs Python 3.14 and about 3 GB for its
tools and models:

```bash
cd ../species-pack && python3.14 -m venv .venv-species-pack
```

```bash
.venv-species-pack/bin/pip install -r requirements.txt
```

```bash
.venv-species-pack/bin/python build_pack.py --out build/species_pack
```

It downloads the models from pinned sources and checks their hashes,
converts them to Core ML, builds the candidate list from the catalogue and
GBIF (the species most photographed there, then the species divers record
most in shallow surveys, which BioCLIP 2 names from their names alone, so
they need no photos), embeds every candidate's name, and maps where each
species has been recorded from GBIF's density maps. GBIF responses and
converted models are kept in `build/species_pack_work`, so a second run is
quick.

Useful options:

- `--max-candidates N` (default 10000) caps the candidate list. A small
  number makes a quick pack for development. Photographed species fill it
  first, so a small pack leaves out the species that come only from
  surveys.
- `--min-images N` (default 50) is how many photographed observations a
  species needs on GBIF to be a candidate.
- `--min-survey-records N` (default 50) is the other way in: how many
  human observations at 0 to 40 m a species needs, photographed or not.
  Only sightings count (monitoring programmes also publish a row for every
  species not seen), and records without a depth do not.
- `--detectors cfd|megalodon|both` (default `cfd`) chooses the detectors
  the pack carries: the Community Fish Detector, FathomNet's Megalodon, or
  both, whose boxes the app merges (issue #4691). Megalodon must be
  converted first with `megalodon.py convert` (see "Measuring accuracy");
  `--megalodon-work` names the work folder it was converted in. The pack
  credits only the detectors it carries, and fits crops as they were
  measured: centre crop with the fish detector or both, pad-to-square with
  Megalodon alone.
- `--skip-models` reuses the converted models in the work folder.
- `--version` names the pack; it defaults to the UTC date and time, so two
  builds on one day are two versions.

### The manifest

`manifest.json` is format 2: a `detectors` list of one or two entries, each
with its `id`, `format` (`rfdetr` or `yolo`), `file` (the model is
`<file>.<engine>.zip`, unpacked into `<file>/`) and input settings; a
`boxes` block with the crop padding and, for two detectors, how their boxes
merge (`mergeIoU` 0.5, at most `maxBoxes` 8, exactly as
the pack repository's `boxes.py` merges); then the classifier, naming bars,
region grid and files. The app still reads a format 1 manifest (one
`detector` block, the fish detector) and refuses any later format with "This
model needs a newer version". A pack that needs app code an older app lacks
must raise the format, so a downloaded pack changes data, never features.

With two detectors the native pipeline runs each in its own format, then
pools their boxes in the manifest's order, best score first, and keeps a box
only if it overlaps every kept one by less than `mergeIoU`. A pack with one
detector returns that detector's boxes as they are. Each stored
identification records its detector set: one detector's own id, or both
joined with `+`, so a photo is detected again when the set changes. Only
the ids are compared, so a detector's id must change with any of its
settings (or the shared `boxes`); `manifest_test.py` pins each detector's
settings to its id and fails when one changes alone.

One setting is the diver's, not the pack's: **Animals per photo or frame**
(issue #5179) can replace `maxBoxes`, for the merge and for every detector,
on this device only (`VisionModels.withBoxLimit`). It changes no id, so a
run keeps what it found under the limit it ran with until the diver asks
for it again (Analyse again, or Check again on a dive's Find species,
both a fresh request), and two devices with different limits can store
different detections under the same detector set. A new limit loads the
models again before the next photo or frame.

#### The people detector (issue #5887)

A pack may also carry a people detector, which finds divers in photos and
videos. It is an optional top-level `peopleDetector` block, not an entry in
`detectors`: those are merged, cropped and named as animals, and their ids
make up the detector set that decides whether a library is scanned again.
The block has an animal detector's fields (`format` must be `rfdetr`) and
two of its own: `classIndex`, the class kept among the model's class scores
(1 is "person" in the general-purpose RF-DETR models, whose outputs score
91 classes), and `suppressIoU`, above 0 and at most 1.

- **It never fails the pack.** A block this build cannot read (an unknown
  format, a missing or bad field, an `inputSize` above 2048, a `file` that
  matches a detector's or the classifier's, ignoring case) leaves the people detector absent and
  the reason in `SpeciesPackManifest.peopleDetectorProblem`; the rest of
  the pack reads as before. No format bump: older apps ignore the block,
  and download the people model listed for their engine without unpacking
  it.
- **Older installs are repaired.** Since an older app leaves
  `<file>.<engine>.zip` in the pack folder, `SpeciesPackStore.installed`
  unpacks such a leftover zip, once per store, after checking its size and
  SHA-256 against the manifest. A zip that does not match or will not
  unpack is logged and left, and the pack is returned without a people
  model while it remains: a model folder beside it is not trusted.
- **Outside the detector set.** Its id is not part of `detectorSetId`, so
  adding or changing it scans nothing again for animals. The `maxBoxes`
  limit a diver sets for animals does not apply to it.

**The measured block.** The pack's people detector is the general-purpose
RF-DETR Nano trained on COCO (Roboflow, Apache-2.0), credited as "RF-DETR
Nano (COCO)". Its numbers come from a judged test set of 566 openly licensed
Commons photos and video frames (slice 2 of #5887, spec
`docs/design/specs/2026-12-18-divers-in-media-pack-design.md`):
`inputSize` 384, `scoreThreshold` 0.35, `suppressIoU` 0.5, `maxBoxes` 12,
id `rfdetr-nano-coco-person-384-20261218`. At that bar 90.5% of marks are
real divers (95% interval 88.0% to 92.5%) and 85.3% of divers are found
(82.4% to 87.7%); the bar is the lowest score at which at least 9 marks in
10 are real. On frames from a maintainer's own dive videos the marks were as
clean (92.9% real) but only 68.2% of divers were found; the maintainer kept
0.35. A 576 px
input found no more divers. Ropes and bags need no filter of their own: 3
of the 652 marks at the bar were on gear. The measurement, its labels and how
to rerun it are in the pack repository's `testdata/people/`.

**Divers on photos (slice 3, spec
`docs/design/specs/2026-12-19-divers-in-media-photos-design.md`).**

- **A photo's diver check** is its own record in the device cache
  database (`DiverChecks` and `DiverMarks`, cache version 29): the people
  detector id that looked, when, and the boxes it found, best first, at
  most 12. A photo whose people model failed or did not run gets no check
  and is looked at again; one with nobody in it gets a check with no
  marks. A people model that fails is off until the models load again, in
  the engines and in the service, so no photo is read for it meanwhile,
  and a diver call that throws never fails the photo's fish work. Checks
  never sync: each device makes its own. They go with the photo, through
  `IdentificationCleanup`; one whose photo a sync delete took during the
  call is dropped as it is stored, and one whose photo a sync delete took
  later, fish rows and all, goes in the local cache sweep.
- **When a photo is checked**: on opening, as fish are, through
  `MediaIdentificationService`. A fish analysis stores its diver boxes as
  the check from the same pass; a photo whose fish run is current but
  whose check is missing, or made with another people detector id, runs
  only the people detector (`VisionEngine.detectPeople`, both engines).
  "Find species" stores the boxes of what it analyses but never visits a
  photo for its diver check alone, and nothing that counts photos as
  checked changes.
- **Person dots** (`PhotoDiverLayer`) mark each found diver no people tag
  covers (a tag sharing more than half of the smaller box, each tag
  covering only the one mark it overlaps most by IoU) and no
  dismissal matches (IoU 0.5 or more). A person dot hides an unnamed fish
  dot on the same diver, and goes on hiding it once the diver is named; a
  named fish keeps its pill. Tapping one opens
  the "Who is this?" picker: a person picked is held as a people tag on
  the mark's box, and "Don't ask about this one" holds a dismissal, both
  written on Save.
- **Dismissals** sync, in `media_diver_dismissals` (schema v462), and go
  with their photo; a duplicate merge carries them to the twin. A device matches one to its own marks by overlap,
  never by id. "Analyse again" does not bring them back.
- **The diver model in an installed pack**: a same-version republish that
  adds the people block and its model is taken as a names change would
  be, but the model itself is only offered, on the Marine life page
  (`DiverModelOfferRow`), and downloaded when the diver asks. A pack is
  offered it when it holds no people model or one other than the model
  listed; a republish that changes the listed model drops the old one
  first, so it is never run with the new numbers. A new install takes the
  diver model with the rest of its engine's files, so it never sees the
  offer.

**Divers in exports (slice 5, spec
`docs/design/specs/2026-12-23-divers-in-media-export-design.md`).** The
Export with overlays sheet has its own Diver names switch
(`OverlayExportChoices.divers`), off until the diver turns it on and then
remembered (`overlay_export_divers`). `readExportedDivers` gathers an
item's named divers from its saved people tags only, by the viewers' own
rules: a video's tracks a tag names (`tagsNamingTracks`, name nearest in
time), read only with a diver model installed, and a photo's marks a tag
covers (`diverPillTags`), read whatever pack is installed, as the photo
viewer draws them. `diverLabelRuns` keys each one every 100 ms on the
species labels' geometry (`labelKeyFor`), and the export draws a person
marker, a line and a pill, never faded, above the animals' names. Unnamed
divers and tags that name no diver never leave the app.

The pack repository's `vision_cli/check_merge.sh` checks the Swift merge
against `boxes.py`'s cases on a Mac. This repository's CI runs it on macOS
(`.github/workflows/vision-merge-check.yml`) whenever the vision plugin
changes, and the pack repository's CI runs it against this repository's
main branch.

The pure parts have tests that the pack repository's CI runs. In the clone:

```bash
for test in *_test.py; do python3.14 -I "$test"; done
```

The region grid is written twice, in Python and in
`lib/features/species_id/domain/services/region_grid.dart`. Both are
checked against `region_vectors.json`: the pack repository writes it, and
this repository's tests read their copy in
`test/features/species_id/domain/fixtures/`. The pack repository's
`contract_test.py` fails while the two copies differ, so after a change to
the Python side, regenerate it there with
`python3.14 region_grid.py --write-vectors testdata/region_vectors.json`
and copy it here.

## Publishing a pack

The app reads the latest release of
[submersion-app/species-pack](https://github.com/submersion-app/species-pack):
`releases/latest/download/manifest.json` first, then every file it lists,
resolved next to the manifest. Each pack is a release of its own, tagged
with its version. Pack `2026.11.18.0356` (both detectors) is published there.
It moved from this repository's `species-pack` pre-release, deleted on
2026-11-19; only development builds from before #4770 read it (#4769).

- **Draft first.** Create the release with `--draft`, upload every file
  and the manifest, check the sizes and digests, then publish it, which
  makes it the latest release. A diver never sees a manifest whose files
  are still uploading.
- **Trying a pack before divers get it:** publish it as a pre-release,
  which never becomes the latest, and point a development build at it
  with
  `--dart-define=SPECIES_PACK_MANIFEST_URL=https://github.com/submersion-app/species-pack/releases/download/<version>/manifest.json`.
- **Measured bars only.** Check the manifest says `"provisional": false`
  before it goes up. To change only credits or other manifest fields,
  regenerate the manifest over the measured files with
  `manifest.build_manifest` rather than rebuilding, which fetches GBIF
  again and can change the naming files by a byte.
- **Rolling back** means marking an older pack release latest:
  `gh release edit <version> --repo submersion-app/species-pack --latest`.

## Measuring accuracy

The naming bars in a pack come from a measurement, described in
[the measured accuracy design](../design/specs/2026-11-17-marine-life-identification-measured-accuracy-design.md)
and reported in `docs/design/findings/`. The test set is a list of openly
licensed iNaturalist and Wikimedia Commons photos, the pack repository's
`testdata/accuracy_set.csv`; the photos themselves are never committed. Everything below runs on a Mac, in the pack builder's venv
with `ultralytics` added for Megalodon:

```bash
.venv-species-pack/bin/pip install ultralytics
```

To measure again on the same photos (after a candidate list change, say),
fetch what the committed list names into the work folder
(`build/species_accuracy_work` by default, `--work` to change it), convert
Megalodon, checking it against PyTorch on any photo with an animal in it,
and score the pack:

```bash
.venv-species-pack/bin/python -I fetch_testset.py photos-from-csv
```

```bash
.venv-species-pack/bin/python -I megalodon.py convert megalodon-2024 --check-image PHOTO
```

```bash
.venv-species-pack/bin/python -I score.py --pack build/species_pack
```

Drawing a new test set is longer, and replaces the list the findings were
measured on. Each stage caches in the work folder and resumes if stopped:

```bash
for stage in pool labels photos underwater review-sheets commons; do .venv-species-pack/bin/python -I fetch_testset.py $stage; done
```

The junk contact sheets run both detectors, each alone; Megalodon comes from
the pack when it carries it, otherwise convert it first (as above):

```bash
.venv-species-pack/bin/python -I fetch_testset.py junk-sheets --pack build/species_pack
```

Look over the review sheets and mark each out-of-water photo in
`underwater_overrides.json` in the work folder (`{"<observation id>":
false}`), and label each junk box in `junk_labels.json` as `person`,
`scenery`, `animal` or `unclear`, keyed `detector:photo:box`. Then write the
CSV, which needs `--force` because it replaces the committed one:

```bash
.venv-species-pack/bin/python -I fetch_testset.py write --force
```

The scorer runs the app's own Swift pipeline through a small command-line
tool (the pack repository's `vision_cli/`), once per detector set (the fish
detector, Megalodon, both) and crop fitting. The pack must carry the fish
detector; Megalodon comes from the pack, or from its converted model when
the pack has none. The pair runs through the pipeline's own merge, and the
run stops unless every photo's merged boxes equal `boxes.py`'s merge of that
run's per-detector boxes. The scorer names every crop with `naming.py`,
chooses bars on the tune half and checks them on the held-out half, and
writes `report.md` and `results.json` to the work folder. It recommends a
detector set only if the set returns a box in at least 70% of held-out
photos in every animal group. `results.json` holds a `measured` entry for
each set at its chosen fitting: copy the ones for packs you will build into
`NAMING_MEASURED` in the pack repository's `manifest.py`. Each names its
detector ids in order, classifier, fitting and `contents` (the SHA-256 of
the pack's `candidates.json`, `text_embeddings.f16` and `regions.bin`); a
pack is written with those bars only when it is that exact pack.

The tool compiles a model package once and deletes it, so the scorer and
the junk sheets hand it a copy of Megalodon's converted package
(`<work>/models/megalodon-2024-tool/`), and the package itself stays for
building a pack.

The pure parts have tests that the pack repository's CI runs, beside the
others above:
`naming_test.py`, `bars_test.py`, `metrics_test.py`, `testset_test.py`,
`boxes_test.py`, `levels_test.py`, `report_test.py` (the report's "Naming
levels" section) and `score_test.py` (the measured entries for
`NAMING_MEASURED`). `naming.py` copies
`lib/features/species_id/domain/services/species_namer.dart`; both are
checked against `naming_vectors.json`, which
`python3.14 naming.py --write-vectors testdata/naming_vectors.json`
regenerates in the pack repository. Copy it to
`test/features/species_id/domain/fixtures/` here too: the pack
repository's `contract_test.py` fails while the two copies differ.

## Naming levels

The diver chooses how readily the app suggests a species (issue #4721),
in Settings, Data, Photos and videos, Species identification. Eager is the
default until the diver picks a level (issue #4789).
The choice is the diver's, synced with the logbook in
`diver_settings.marine_life_naming_level` (v456, issue #5844), so every
device suggests, and counts in Species to review, the same species. Null
means never chosen and reads as the default. The level syncs under its own
clock, `marine_life_naming_level_hlc` (`SyncFactGroups.diverSettingsNamingLevel`),
not the row's: under the row clock a device whose row was newer for another
setting refused the older row that carried the level, and the two devices
kept different levels. A peer on an older build sends no clock and never
takes the level. A level the diver chooses outranks one carried over from
a device's old preference (`marine_life_naming_level_adopted`) whatever the
clocks say, and when twin settings rows collapse the winning level moves to
the row kept with the clock it was chosen under (the row is queued, and the
export takes pending rows, so no new clock is needed). A level-only change or
adoption on a row with no row clock gives the row an honest one, from when it
was last written. A device adopts the level it
held as its own preference before v456 only when that level is not the
default and the row holds none (the rule in `SettingsNotifier`'s load);
while no diver exists that preference is the store.
`awaitLevelInForce` waits for the diver's settings to load before it reads
the level, so a reconcile at startup never decides at the placeholder's
default.
The design is in
[the naming levels design](../design/specs/2026-11-18-marine-life-naming-levels-design.md).

| Level | Suggest bars |
| --- | --- |
| Surer | the pack's own `suggestScore` and `suggestScoreNoLocation` |
| Balanced | measured for a 75% precision target |
| Eager (default) | measured for a 65% precision target |

A level moves only the two suggest bars. The open-score floor, the
minimum box size and the confident bars are the pack's at every level, so
hands, divers and open water stay unnamed.

**Measuring.** `score.py` measures the levels with `levels.measure`, which
chooses each level's bars on the tune half after the pack's own
(`bars.level_bars`): among the bars meeting the target by the same
one-sided Wilson test, the ones naming the most animals right, ties to the
higher (as for the pack's own bars: a lower bar naming no more right adds
only wrong names), never above the level above them, and held to the
same 2% junk cap: while a level names too much junk, each bar that names
some (with a location or without) is raised 0.01 until it passes. A level
that ends at the bars above it, whose held-out interval lies wholly below
its target (`bars.level_gate`), that has no shown figure in (0, 1]
(nothing named, or nothing right, on the side that decides it), or that
shows a higher figure than the level above it is left out, so a pack can
carry one level or none. The
figure shown for a level, and for Surer, is the lower of its held-out
precisions with and without a location (`levels.shown_precision`), so the
settings line never overstates for photos named without a location, where
a level's lower no-location bar can make it less often right
([design](../design/specs/2026-11-19-marine-life-level-accuracy-without-location-design.md)).
The figures are measured on held-out still photos only, so the settings
line says "on photos" (issue #5121): video frames (motion blur,
compression, backscatter, small and partly hidden animals) name more
animals wrongly at the same bars, and no video figure has been measured.
For the same reason no screen shows a suggestion's classifier score: it
is a softmax score, not how often a name is right, and divers read "78%"
as a hit rate.
The report's "Naming levels" table gives Surer's and each level's
held-out precision and coverage both ways, the shown figure and junk
named, and warns when a shown figure is set by a side naming fewer than
30 held-out crops (`report.SMALL_SIDE`). `results.json`'s `measured`
entries carry the shown figures as `naming.precision` and
`naming.levels` for `NAMING_MEASURED`. `manifest.level_problems` checks
them.

**Publishing.** The levels are optional manifest fields, so they need no
format change and an older app names at Surer. To add them to a published
pack without a new version, download its manifest from that pack's
release into a folder of its own and write the new one beside you:

```bash
gh release download <version> --repo submersion-app/species-pack -p manifest.json -D published
```

```bash
python3.14 relevel_manifest.py --in published/manifest.json --out manifest.json
```

It refuses a pack with no measured entry, or any change but
`naming.precision` and `naming.levels`. Upload only that manifest, to the
same pack's release, with
`gh release upload <version> --repo submersion-app/species-pack manifest.json --clobber`.

**In the app.** A device that has the pack takes a republished manifest of
the same version in place, with nothing downloaded, when its files are
byte for byte the installed ones and only the levels, their precision and
the credits differ (`SpeciesPackManifest.adoptableFrom`). The level is
applied when reading (`naming_levels.dart`, `applyNamingLevel`) to
identifications the installed pack named; the stored `suggestable` column
keeps the pack's own answer, and decisions never change with the level. A
level the installed pack does not carry falls back to the nearest surer
one, and the settings section is hidden when the pack carries none. The
diver's choice is kept through a fallback, so it returns with a pack that
carries it; meanwhile the section selects the level in force and says
which level is missing. Choosing the level in force replaces the stored
choice: its tile is `toggleable` only then, because a radio tile reports
no tap on the selected value otherwise. The default is no choice of the
diver's (`NamingLevelNotifier.picked` is false until a level is stored), so
a pack without Eager names at its most eager level with no note and no
toggleable tile.

## Names in other languages

Candidates outside the built-in catalogue carry only an English
`commonName` in `candidates.json`. The pack's `names.json` (issue #5448)
holds their names in the app's other languages, by GBIF key:
`{"<gbifKey>": {"de": "...", "fr": "..."}}`. The pack repository's
`names.py` builds it from GBIF's vernacular names and iNaturalist's,
picking one name per language: iNaturalist's preferred name when GBIF
lists it too, else the name the most GBIF datasets list (ties to WoRMS,
then the Catalogue of Life). It is not one of the naming files, so it
never changes the measured bars, and every pack build writes it.
`add_names.py` adds it to a published pack under the same version:

```bash
python3.14 add_names.py --manifest published/manifest.json \
    --candidates published/candidates.json --work build/names --out out/
```

Upload `out/names.json` and `out/manifest.json` to that pack's release.

**In the app.** A republished manifest whose only file change is the
names file is still adoptable: the controller downloads `names.json`
alone beside the pack, then adopts the manifest
(`SpeciesPackController._downloadNewNames`, `SpeciesPackStore.adoptManifest`).
A device with the pack checks the published manifest at app start at
most once a day (`checkInBackground`), so names arrive without the diver
opening the pack's page; it never downloads a new pack version there.
`packNamesProvider` serves the names; a missing or broken file reads as
none, and every name falls back to English.

`candidateDisplayName` shows a candidate in the app's language wherever
a suggestion is named, and a species created from a suggestion is stored
under that name (`SuggestionAcceptor`, `packCandidateNameNow`), in the
language the screens resolve: on System, the first of the platform's
preferred languages the app has (`l10nAsShown`). The name is stored once, not translated at display time: the diver's own species
render as stored. At app start and when names arrive,
`PackSpeciesRenamer` renames each species of the diver's own whose
scientific name is a candidate's and whose name is still exactly that
candidate's English name; a species the diver renamed is never touched,
and the rename only ever goes from English, so devices in different
languages cannot keep renaming each other's species through sync.

## Training the naming layer

A pack's naming rows can be trained on iNaturalist photos instead of read
from BioCLIP 2's species names (issue #4724,
[design](../design/specs/2026-11-18-marine-life-naming-layer-design.md),
[findings](../design/findings/2026-11-20-marine-life-naming-layer.md)).
The trained pack is the base pack with one file changed:
`text_embeddings.f16` holds one trained row per candidate, so the app names
with it unchanged. Every step below runs in the pack repository, with
`$DATA` a work folder outside the repository and `$BASE` the base pack's
folder (its release files, downloaded). The fetch resumes where it
stopped; training reruns from the start in minutes, and the scorer reuses
its cached vision runs. The
[runbook](../design/plans/2026-11-18-marine-life-naming-layer-runbook.md)
says what a good result of each step looks like.

Fetch, select and embed the training photos. The first run took about a
day: 7 hours of lists (one request per candidate, within iNaturalist's
limits), then 17 hours for about 225 GB of photos from its AWS Open Data
bucket, paced by the connection (about 6 MB/s). Each photo is deleted
once its embedding is taken, so the disk holds one batch at a time:

```bash
caffeinate -i .venv-species-pack/bin/python -I fetch_training.py all --wait --pack $BASE --set testdata/accuracy_set.csv --work $DATA/training
```

Train the shipped layer. It chooses the pull, epochs, blend and sharpness
on the validation photos and writes the trained pack, with provisional
bars:

```bash
.venv-species-pack/bin/python -I train_naming.py --base $BASE --training $DATA/training --out $DATA/pack-trained
```

Train the rare-species check layer, at the shipped layer's settings
without the test set's held-back species. It is never shipped:

```bash
.venv-species-pack/bin/python -I train_naming.py --base $BASE --training $DATA/training --out $DATA/pack-check --exclude-held-back testdata/accuracy_set.csv --settings-from $DATA/pack-trained
```

Score the base pack and the trained pack on the test photos, as in
"Measuring accuracy". Fetch the photos into the baseline's work folder
once, and link that folder's `photos` into the others rather than copy
them:

```bash
.venv-species-pack/bin/python -I fetch_testset.py photos-from-csv --work $DATA/score-baseline
```

```bash
for w in score-trained score-check; do mkdir -p $DATA/$w && ln -sfn $DATA/score-baseline/photos $DATA/$w/photos; done
```

```bash
.venv-species-pack/bin/python -I score.py --pack $BASE --work $DATA/score-baseline
```

```bash
.venv-species-pack/bin/python -I score.py --pack $DATA/pack-trained --work $DATA/score-trained
```

Then score the check pack at the trained pack's measured bars.
`--naming-from` reads a pack folder's `manifest.json`, so write the trained
pack's manifest into `$DATA/score-trained/bars-pack` with its `naming`
block replaced by the `naming` of the pair's `measured` entry. The entry's
`cropFit` must be `centreCrop`, the fitting the packs use; otherwise its
bars are not the ones the gate or the app would read:

```bash
python3.14 - <<'EOF'
import json, os
d = os.environ["DATA"]
r = json.load(open(f"{d}/score-trained/results.json"))
both = [m for m in r["measured"] if len(m["detectorIds"]) == 2][0]
assert both["cropFit"] == "centreCrop", both["cropFit"]
m = json.load(open(f"{d}/pack-trained/manifest.json"))
m["naming"] = both["naming"]
os.makedirs(f"{d}/score-trained/bars-pack", exist_ok=True)
json.dump(m, open(f"{d}/score-trained/bars-pack/manifest.json", "w"), indent=1)
EOF
```

```bash
.venv-species-pack/bin/python -I score.py --pack $DATA/pack-check --work $DATA/score-check --naming-from $DATA/score-trained/bars-pack
```

The gate first checks that each scoring was made on its pack and that the
three cover the same photos:

```bash
.venv-species-pack/bin/python -I gate.py --baseline $DATA/score-baseline --trained $DATA/score-trained --check $DATA/score-check --baseline-pack $BASE --trained-pack $DATA/pack-trained --check-pack $DATA/pack-check --set testdata/accuracy_set.csv
```

It exits 0 when the trained pack may ship:

- significantly more held-out natural photos named right than the base
  pack (paired test, p < 0.05);
- a confident bar with a location, chosen on the tune half as proven 95%
  right, that survives the held-out gate;
- no animal group named right significantly less often;
- junk named on at most 2% of the tune half's junk crops;
- at most 2% of the held-back species' photos named confidently wrong.

Then add the pair's `measured` entry to `NAMING_MEASURED` in
`manifest.py`, with `findings` naming the findings file in this
repository's `docs/design/findings/`, and rewrite the trained pack's
manifest with `manifest.derive_manifest`, which gives it the measured
bars. The pack repository's `manifest_test.py` checks that the findings
file exists on this repository's main, so the findings land here before
the pull request adding the entry there can pass.

The trained file is credited CC BY-NC 4.0, since most of its photos carry
that licence; `build_pack.py` still builds the untrained pack, the open
alternative. Publishing a trained pack also uploads `training_photos.csv`
(each training photo's observation, licence and attribution) to the pack's
release. The manifest does not list it, but the trained credit links it.
Only the maintainer publishes a pack.

## Trying a pack locally

Serve the pack folder and point the app at its manifest:

```bash
cd ../species-pack/build/species_pack && python3.14 -m http.server 8765
```

```bash
flutter run -d macos --dart-define=SPECIES_PACK_MANIFEST_URL=http://localhost:8765/manifest.json
```

Then open Settings, Data, Photos and videos, Species identification,
and download the model. Opening a photo in the viewer analyses it.

## Find species, auto-apply and review

Issue #4727, spec
[2026-11-18-marine-life-identification-4-auto-apply-design.md](../design/specs/2026-11-18-marine-life-identification-4-auto-apply-design.md).

- **Find species** (`DiveSpeciesRun`, `diveSpeciesRunProvider`) walks a
  dive's photos, then its videos, through `MediaIdentificationService`'s run
  lane (`requestFromRun`, in `media_identification_run_lane.dart`). The lane
  is served only when no viewer request waits, is never dropped by the
  viewer, ignores the identify-on-open toggle, and resolves media the way
  playing it would (`runVideoFileOf`), so it may download. Each item returns
  a `RunItemOutcome`; `tooHot` and `notForeground` pause the run.
- **One photo ahead** (issue #6264, Core ML only). While a photo is
  analysed, named and saved, the next photo of the same dive is read, decoded
  and drawn for the detectors. The run names the two photos
  (`photoUpNext`, in `media_identification_ahead.dart`). As soon as the
  engine is asked for the first, the service starts on the second
  (`PhotoAheadEngine.prepareAhead`), and later asks for it by the ticket it
  got. Only a photo that will be analysed is prepared, and it is read only
  from this device (`identificationImageHere`): nothing is downloaded and
  nothing cached is removed, as what a photo has here already is noted at its
  turn. A copy that is missing, out of date or does not open, or a disk that
  does not answer within two seconds, leaves the photo to its turn.
  `PhotoAhead.swift` keeps one at a time, for ten seconds at most, and drops
  it on a memory warning or when the app leaves the foreground; a photo that
  is not there, or whose preparation has not begun when it is asked for, is
  decoded in its turn. The service lets go of a photo it read more than ten
  seconds ago, or as the app leaves, so a paused run holds no file in memory
  and a photo edited or moved meanwhile is read again. A run's photos are read past
  `mediaBytesProvider` (`readMediaBytes`), which would hold each file for half
  a minute. In the debug log's `timing` lines a photo read ahead has `ahead`
  in place of `resolve`. On an M5 Pro with 12 megapixel
  photos this took a bench of the pipeline from about 200 to 115 ms a photo
  (JPEG) and from 226 to 116 ms (HEIC), for 90 to 120 MB more memory at the
  peak.
- **Auto-apply** (`AutoApplier`) tags what `identificationsToApply` picks:
  undecided rows whose stored `confident` flag is set, on a video only once
  `run.scanComplete`. It runs from the service's `onItemSettled` hook for
  viewer requests (one automatic History entry per item) and once at the end
  of a run for all its items (`applyAllInScope`, one entry). The setting is
  disabled while the installed pack's confident bars are both above 1
  (`packCanApply`).
- **The marks** are three nullable columns on `media_species` (schema 378):
  `unconfirmed`, `created_sighting`, `created_species`. Null is the diver's
  own tag. They sync with the tag; a confirm clears them, and a strictly
  newer copy's explicit nulls land through the #2644 clear path
  (`SyncDataSerializer.clockGuardedClearTables`). The compatibility floor is
  378. `SpeciesTaggingService.applyAppTag`, `confirmTag` and `rejectTag`
  hold the sighting and species rules; the guards are pure
  (`app_tag_guards.dart`).
- **Species to review** (`/species/review`, `?dive=<id>` for one dive)
  reads `SpeciesReviewRepository.load`, groups with `buildReviewGroups`, and
  writes on Save through `SpeciesReviewSaver` (one History entry). It works
  where the feature is off, listing the app's tags with thumbnails and no
  suggestions.

To see auto-apply work before a pack has a reachable confident bar, edit the
local pack's `manifest.json` so `naming.confidentScore` is below 1 (for
example 0.6) and bump its `packVersion`, serve it as above, install it, and
turn the setting on. The new version is what makes media already analysed
be named again, which sets their stored `confident` flags; they are then
applied the next time they are opened or a run reaches them.

## In the viewer: labels, modes and analysing by hand

Issue #4825, spec
[2026-11-20-marine-life-viewer-labels-design.md](../design/specs/2026-11-20-marine-life-viewer-labels-design.md).

- **Labels.** Photos and videos share one painter (`IdentificationLabels`).
  `VideoIdentificationLayer` feeds it `labelsAt` at the playhead;
  `PhotoIdentificationLayer`, mounted inside the photo's `PhotoView` child,
  feeds it `photoLabels`. A photo's labels are laid out at the zoomed size
  and scaled back down, so they keep their size on screen; the zoom comes
  from a `PhotoViewController` the gallery keeps per page index, as
  `PhotoView` keeps its own state, while that page shows. The viewer's tap
  layer lies over the photo, so a photo's labels
  mark their taps (`LabelTap`) and the tap layer asks
  `identificationLabelTap` first.
- **Modes.** `LabelMode` (`names`, `allLife`, `off`) is a device preference,
  `species_id_label_mode`, read through `labelModeNotifierProvider`. `labelKind`
  holds the rules: All life dots every stored detection that has no pill;
  Names keeps the guarded dot (open-score floor, and on video the one-second
  minimum while paused). A photo's tag fills the pill only on a detection
  the app could suggest or the diver named (a claim); the stored tag
  matching is unchanged.
- **The labels menu** (`showMarineLifeLabelsMenu`, toolbar action
  `marine_life_labels`) switches the mode and offers Analyse (a request by
  hand: `request(byHand: true)`, which ignores identify-on-open and carries
  on a part-scanned video) or, once the item is up to date, Analyse again
  (`request(fresh: true)`). The dive card's Check again is a fresh run
  (`DiveSpeciesRun.start(fresh: true)`, `requestFromRun(fresh: true)`); a
  photo refused for heat or the background is asked fresh again, a video
  carries on where it stopped. A Lightroom-linked video gets no labels action: only its poster is on the
  device. The menu's status line says what was found on any item looked
  at, even in part ("Nothing found" included); "Not analysed yet" is only
  for one never looked at.
- **A fresh request** analyses the photo or scans the video from 0
  whatever the refresh rules say, and reopens the item's dismissals
  (`reopenDismissed`: undecided, with `decidedAt` set to the time of the
  reopen, so `reopened` is true): a photo's once its new analysis is in
  hand, so one whose analysis fails keeps them, and a video's once its file
  opens. A reopened row is carried through later analyses like a
  decision, and `identificationsToApply` never takes it; nothing is
  auto-applied after a fresh request at all. The fresh flag is consumed when
  the fresh start is stored, so a job put back in the queue resumes.
- **Progress** is the tint of `ScannedRanges` on the scrub bar
  (`VideoAnalysedStretches`, while the scan is incomplete) and a ring on the
  labels icon (`ToolbarRing`) while the item is busy. The ring and the
  menu's percentage also count what the running chunk's pass 1 has read
  (`detectVideo`'s `onFrame`, on the ONNX engine), so a slow phone shows a
  chunk moving; watchers are told once a whole percent is passed.
- **The species list** under the viewer is one line (`OneLineOverflowRow`),
  with a "+N" chip that opens the species sheet, or a read-only list
  (`showMediaSpeciesListSheet`) on a locked item.

## Video

Opening a video in the viewer scans it, after the same dwell as a photo,
while it plays. The scan works in chunks: 2 seconds for the first one after
opening or a move, so the first labels come soon, then 10 seconds:

1. **Pass 1, native.** `detectVideo` decodes the chunk in order with
   `AVAssetReader`, frames at most 960 pixels on the longer side, and runs
   the detector four times a second. Boxes come back normalised to the
   video as the player shows it (the track's rotation applied).
2. **Tracking, Dart.** `VideoTracker` links each frame's boxes to the open
   tracks by overlap. A track missed for more than two samples closes; one
   seen once is dropped. Open tracks carry into the next chunk.
3. **Pass 2, native.** For the tracks to name, `embedMoments` seeks to each
   track's best moments (up to three, a second apart) at full size and crops
   and embeds them, exactly as a photo's boxes are.
   On Core ML several lanes decode ahead of the classifier (`DecodeLanes`,
   issue #6256), three on a Mac and two on iPhone and iPad. A lane decodes a
   frame once and crops every animal in it, and hands over only the crops:
   `AVAssetImageGenerator` does not return its next frame while the last one
   is held. A frame that fails is read once more after the others, since a
   decoder interrupted for a moment fails what every lane was reading.
   `packages/submersion_vision/tool/check_pipeline.sh` checks the lanes, the
   reading of padded model outputs and `PhotoAhead`, in the Build iOS job.
4. **Naming, Dart.** A track is named from the average of its moments'
   embeddings, with the same rules as a photo crop. Whether it is confident
   and whether it looks specific enough for a dot are stored with it.

### Following the playhead (issue #4709)

The scan follows where the diver is watching. `VideoPlayheadReporter`, in
the viewer's video item, tells the service (`followPlayhead`) of a seek once
the playhead has settled for half a second (a jump of over 1.5 s forward or
0.25 s back between player updates, or, while paused, a move of over 0.25 s
from where the playhead rested, so a slow scrub counts too) and of a pause
once it has lasted half a second, so the pause a scrub starts with never
moves the scan; nothing during steady playback. The service keeps the
latest report per video and forgets it when the diver leaves the video. The
reporter is keyed in the video item's stack: the name labels beside it come
and go with tag mode, and a reporter rebuilt then would forget its report.
Before each chunk, `nextVideoChunk` (`video_scan_order.dart`) picks where to
go: the first unscanned point at or after a new report (a pause on scanned
video counts as none, except for a scan that has not run a chunk yet, which
starts from wherever the diver last was), otherwise on from where the last
chunk ended, and once the end is reached, the gaps from the start. During
playback the scan never chases the playhead, so a slow device scans the
same stretches in the same order. A report that points outside the running
chunk drops it (after pass 1, or between pass 2 batches): nothing of it is
stored, and it is scanned again later.

The stretches scanned are kept on the run (`scanned_ranges`, packed by
`scanned_ranges_codec.dart`). `scanned_ms` stays the end of the stretch that
starts at 0, and a run stored before v377 (no stretches) reads that mark as
one stretch from 0. The scan is complete when the stretches cover the video.

Consecutive chunks share one tracker. When the scan moves, the open tracks
are stored as at a stop and the stored tracks that end just before the new
point are taken up again, so a fish in view there stays one track.

- **Naming in view.** At each chunk's end a track still open and seen for
  at least a second is named and stored, with its path to the end of the
  chunk, so its pill shows while it is still in view. It is named again
  only when a moment seen since is worth 1.5 times the one it was named from
  (detector score times box area); otherwise its path just grows, as it
  does when none of the better view's moments can be cropped.
- **Renaming and decisions.** A renamed fish the diver accepted by a name
  match (accepted, no claim) goes back to undecided if its name changed, and
  the service, which reconciles after every chunk, decides it again under
  the current tags. A claim or a dismissal never changes. In a rescan, a
  fish named while in view can take over what the diver said on the
  previous scan's track of it at any later chunk while nothing is said on
  it yet: named early, it may only later reach far enough to match.
- **Seams.** A chunk that ends where a stretch scanned earlier starts joins
  each open track to a stored track that starts within the gap allowance and
  overlaps its last box, under the later row's id; the earlier row is
  deleted. Two parts the diver said different things about stay apart,
  checked again as the chunk is stored: a decision made while it was named
  undoes the join, and the earlier part keeps its path up to the seam.

Labels: while playing, every undecided fish the app could suggest a name for
shows its outlined pill, as when paused; dots stay paused only.

### Stopping and resuming

Each chunk is stored with the stretches scanned, so leaving the video, a
newer request, a pack change or the app going to the background stops the
scan between chunks and the next opening resumes it.
The tracks still open at a stop are stored too. As many as one batch of
moments (12) are named, the fish with no name yet first, so stopping stays
quick. The rest keep their path with no best moment, crop or name (a pending
row: `best_ms` is null), show no label, and are named when the scan resumes.
A stop or a failure part-way through a chunk's pass 2 stores nothing of that
chunk: the tracks go back to where it began and are all kept unnamed.
Each track is one `media_identifications` row with its time range, the box at
each sample packed into `track_path`, and any species the diver gave it from
the frame (`claimed_species_id`).

### Carrying on in the background (issue #5334)

The service runs three lanes, picked in this order: the viewer's requests
(newest first), scans carried on in the background (oldest first, in
`media_identification_carry_on.dart`), and a Find species run's media (oldest
first). A carried-on scan stops after its chunk when a viewer request
arrives, and goes back first in its lane.

- **Leaving a video.** A viewer's video scan that had started (`_Job.started`)
  and stops because the diver left is not finished: it moves to the head of
  the carry-on lane and goes on from the stored stretches. A request that
  never started is still dropped. Coming back while it waits or runs takes it
  over as the viewer's scan, following the playhead again.
- **No downloads.** A carried-on scan reads the video through
  `resolveStoredVideo` (`storedVideoFileOf` in `carry_on_providers.dart`):
  a local file, a Photos original held here or a copy already cached. A
  video with no copy here is left unfinished until it is opened again. A
  service given no `resolveStoredVideo` (the Identify session) never carries
  on.
- **Holding back.** `BackgroundHolds` (one for the app) is held while a video
  plays in the viewer (`VideoPlayheadReporter`), while live naming lasts and
  while an Identify session is open; carried-on scans wait while any hold is
  open. A Find species run is not held.
- **Background and heat.** In the background a carried-on scan stops and
  waits for `appResumed` (called from the app's lifecycle handler). Too warm,
  every carried-on scan is dropped for the session; the next launch carries
  them on. Identify on opening switched off does not stop a scan already
  started.
- **Find species.** A run asking for a video waiting in the carry-on lane
  takes it over with its own file rules (it may download); cancelling the
  run hands it back. A run asking for one running joins it.
- **After a restart.** `runIdentificationLaunchSteps`, and each logbook opened
  later, call `resumeUnfinishedScans` (`unfinished_scan_sweep.dart`): the
  video runs this device made whose stretches do not cover the video
  (`unfinishedVideoMediaIds`), last worked on at or after a cutoff kept in
  shared preferences (`species_id_carry_on_cutoff_ms`, written once on the
  first launch of a version with this). Older unfinished scans resume only
  when opened.

On a 4K clip on an M-series Mac, pass 1 runs at about ten times real time.
Pass 2 costs about 85 ms a moment, so a dense school (about 500 moments in 50
seconds) takes most of the time. Neither has been measured on a phone.

What is checked by hand, since no automated test runs the real models:
labels sit on the fish in a landscape and a portrait clip, and a diver or a
hand in frame gets no dot.

## Sync

Issue #4876; design in
[docs/design/specs/2026-11-22-marine-life-identification-sync-design.md](../design/specs/2026-11-22-marine-life-identification-sync-design.md).
Results travel with the logbook, so a device that cannot run the models
(below the memory floor, or on a platform with no engine) shows what
another one found.

- **What syncs.** Runs (`mediaIdentificationRuns`, keyed by media id),
  identifications (`mediaIdentifications`) and the crops of named
  identifications (`mediaIdentificationCrops`), all clock-guarded children
  of media. A crop is synced when its identification is *named*
  (`isNamed`: specific, suggestable, or said by the diver). Embeddings and
  unnamed crops never leave the device that analysed.
- **Decisions.** The diver's fields (`decision`, `decidedSpeciesId`,
  `decidedAt`, `claimedSpeciesId`) are the `identificationDecision` sync
  fact group, with their own clock (`decision_hlc`, null meaning unset).
  A decision or claim stamps only that clock
  (`IdentificationSyncMarks.decisionsWritten`); an analysis, rename or
  video chunk stamps only the row clock. Neither can undo the other.
- **Where a run came from.** `analysed_by` is the sync device id of the
  device that analysed or last renamed it; a run from before v381 is
  stamped before it first publishes. `run_id` is minted when an analysis
  starts and kept by later video chunks and renames; rows carry it, and
  `visibleRows` hides the undecided rows of a run that lost a sync race.
- **The trust rule.** For a run made elsewhere, `decideRefresh` and
  `decideVideoRefresh` analyse again only when the installed pack is
  later *and* has a new detector, tracker or naming model
  (`hasNewerModels`). Missing crops, embeddings or another region cell
  never start an analysis, and a part-scanned video is never resumed.
  Analyse again always analyses. Only the device that made a run
  auto-applies from it.
- **Naming bars.** Each run keeps its pack's bars (`naming_bars`), so a
  device with no pack, or another one, names its rows at the diver's level
  (`applyChosenLevel`).
- **Shown versus analysed.** `marineLifeLabelsShown` gates showing results
  (labels, modes, review, suggestions) on every platform;
  `marineLifeIdEnabled` gates analysing and everything that offers it.
- **Cleanup.** The launch sweep purges results only for media with a
  `media` tombstone. Clear all tombstones runs, rows and crops, so it
  holds on every device.
- **At launch,** `fillIdentificationNamingBarsAtLaunch` gives this
  device's old runs the installed pack's bars, and
  `backfillNamedCropsAtLaunch` moves its named crop files into the table,
  then `trimVideoCropsAtLaunch` caps the crops of each video. Only the
  device that made a run deletes its synced crops, with tombstones.

## Memory readout

For measuring memory on a phone, the app logs its memory after each
identification stage while debug mode is on (tap the version line in
Settings, About, five times). Read the lines in Settings, About, View log,
where they can be copied or shared. With debug mode off, or with no log
file to write to, nothing is read.

Each stage writes one line: after the models load, after a photo, after
each chunk's pass 1 and pass 2, and after the models unload. A
chunk with no fish to name runs no pass 2 and so has no pass 2 line. The
reading is taken without holding up identification. A line from an iPhone
17 Pro Max:

```text
Memory after pass 2 (0:00 to 0:10): 1891 MiB left, footprint 1485 MiB (peak 2708 MiB), 668 MiB left at the peak, Neural Engine 0 MiB not counted (peak 0 MiB), 718 MiB counted
```

Figures are in MiB (1,048,576 bytes), as in the findings.

- **Left:** how much more the app may use before iOS stops it
  (`os_proc_available_memory()`). On a phone, 0 means none is left or the
  app is over its limit. macOS, the iOS Simulator and an iPhone build
  running on a Mac have no such limit, so their lines leave it out.
- **Available on the device:** Android, Windows and Linux have no per-app
  limit either, but report how much memory the whole device has available,
  so their lines say "available on the device" where an iPhone says "left".
  On Android this is the system's available memory
  (`ActivityManager.MemoryInfo.availMem`, which counts caches it can still
  free); on Linux `MemAvailable` of `/proc/meminfo`; on Windows
  `ullAvailPhys`. It is not how much more the app may use: Android's low
  memory killer can stop the app well before it reaches 0. A line from a
  Pixel 6a:

  ```text
  Memory after pass 1 (0:00 to 0:02): 467 MiB available on the device, footprint 1851 MiB (peak 2595 MiB)
  ```
- **Footprint:** the memory iOS compares with that limit, and its highest
  point since the app started. A peak set while the app started up hides a
  smaller one during a scan; the footprint on each line still shows the
  trend.
- **Left at the peak:** how close the app came to the limit at that peak,
  worked out against the limit as it is now (iOS can change it). With
  nothing left the limit is unknown, so the line leaves this out. Android,
  Windows and Linux have no per-app limit to measure it against, so their
  lines leave it out too.
- **Neural Engine:** the models' memory on the Neural Engine, split into
  what counts toward the footprint and what the system keeps out of it.
  An iPhone counts it; a Mac keeps it out. The not-counted peak needs iOS
  18 or macOS 15; earlier versions report the figure without it. On an
  iPhone the unload line shows it all freed; on a Mac it may still show
  some, freed a moment later.

Use a profile or release build for figures that stand for a diver's phone:
a debug build carries over 1 GB of debug-only memory. The Mac and iPhone
measurements are in
[the phone memory findings](../design/findings/2026-11-17-marine-life-phone-memory.md).
