# Divers in media, slice 2 (the pack) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task (inline, in this session; never subagent-driven). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Convert the published RF-DETR Nano for both engines, measure it on a judged diver test set through the engine that ships, and produce a manifest carrying a `peopleDetector` block whose numbers come from that measurement.

**Architecture:** New focused modules in the species-pack repo beside the ones they mirror: `people_models.py` (fetch, convert, check) beside `models.py`; `people_testset.py` (pure rules) and `fetch_people.py` (network, ffmpeg, vision tool) beside `testset.py` and `fetch_testset.py`; `people_labels.py` and `people_score.py` for labels and measuring; `people_engines.py` for the cross-engine check; `add_people.py` beside `add_names.py`. The vision tool gains a `--people` option. Public labels and credits are committed under `testdata/people/`; everything from the maintainer's frames stays in `build/`.

**Tech Stack:** Python 3.14 (standard library and numpy in tests; torch, rfdetr 1.12.1, coremltools, onnx, onnxruntime, Pillow for model work), ffmpeg/ffprobe, Swift (the vision tool, built from the app's `VisionPipeline.swift`), the app's `tool/species_vision_onnx`.

**Spec:** `docs/design/specs/2026-12-18-divers-in-media-pack-design.md` (app repo), within the programme spec `docs/design/specs/2026-12-18-divers-in-media-design.md`.

## Global Constraints

- Code lives in species-pack, worktree `/Users/ericgriffin/repos/submersion-app/species-pack-wt-divers`, branch `ericgriffin/divers-pack-5887`. Records for the app (developer guide, spec note) go in the app worktree on `ericgriffin/divers-pack-design-5887`.
- Run Python with the existing venv: `PY=/Users/ericgriffin/repos/submersion-app/species-pack/.venv/bin/python`, always with `-I`. Tests: `$PY -I <name>_test.py`.
- `SUBMERSION_APP=/Users/ericgriffin/repos/submersion-app/submersion/.claude/worktrees/track-divers-in-media-033da7` (has slice 1's engines).
- Work folder: `build/people_work/` (git-ignored). The maintainer's video folder is passed as an argument only, never written into a committed file; nothing drawn from his frames but totals is committed.
- Checkpoint: `https://repo.roboflow.com/rfdetr/nano_coco/checkpoint_best_regular.pth`, SHA-256 `d8d6b9ee57d4d0ed2b1f305163624712a0532cb7bce0c747317984fc5457440d`. Person class index 1 of 91.
- Licences accepted: CC0, CC BY, CC BY-SA (`testset.commons_licence`).
- Labels: `diver`, `duplicate` (any box on a person other than that person's highest-scoring box), `other`. A diver is any person in view, in or out of the water.
- Labelling run: score 0.1, suppression 0.7, no cap (maxBoxes 300). Bar search 0.10 to 0.95 in steps of 0.01; suppressIoU in 0.5, 0.6, 0.7.
- Choice rules: bar = lowest score with real/marks >= 0.90 on the public set; suppressIoU = most divers found at its bar, tie to 0.7; maxBoxes = most real divers in one public image, rounded up to a multiple of 4, at least 12; inputSize 384 unless 576 finds >= 5 more divers in 100 at its bar; `id` = `rfdetr-nano-coco-person-<inputSize>-<YYYYMMDD>`.
- Escalate to the maintainer instead of fixing numbers when: own frames' real share < 0.90, or own frames find < 0.75 of divers while the public set finds more, or the public bar finds < 0.70 of divers, or no score reaches 0.90.
- New credit: `{"name": "RF-DETR Nano (COCO)", "licence": "Apache-2.0", "text": "Roboflow. The published general-purpose weights, trained on COCO; only the person class is used, to find divers."}`.
- Base release for the manifest: `2026.11.20.0513`; its `manifest.json` SHA-256 is pinned in `add_people.py` (read it from the release asset when writing Task 11).
- No em-dashes or en-dashes as punctuation in any file, commit or PR text (`no_dashes.py` exists in the repo). No mention of the assistant or its maker anywhere. Each PR links `Part of submersion-app/submersion#5887` (species-pack) or `Part of #5887` (app).
- Commits only as the plan says; no publishing of any release without the maintainer's go.

## Review Focus

1. A Commons file with an unknown or non-open licence, or no usable author: excluded, never fetched (Task 3 test `test_non_open_licences_are_dropped`).
2. A video ffprobe cannot read, or shorter than one step: yields no frames and is recorded as skipped, never stops the fetch (Task 3 test `test_short_or_unreadable_video_gives_no_times`).
3. An image the vision tool answers with an `error` line: left out of the measurement and counted in the report, never read as "nobody here" (Task 7 test `test_error_lines_are_excluded_not_empty`).
4. A grid where no score reaches 0.90 real: no bar chosen, the run says so and exits non-zero (Task 7 test `test_no_bar_when_share_never_reaches_target`).
5. The report for the maintainer's frames: carries totals only, no file name or folder path (Task 9 test `test_own_report_names_no_file`).

---

### Task 1: The diver model, fetched, converted and checked

**Files:**
- Create: `people_models.py`, `people_models_test.py`

**Interfaces:**
- Consumes: `models._sha256`, `models._iou`, `models.USER_AGENT`, `onnx_models.exported_model`, `onnx_models.weights_to_float16`, `onnx_models.save_checked`, `onnx_models.run`, `onnx_models.MODEL_NAME`.
- Produces: `CHECKPOINT_URL`, `CHECKPOINT_SHA256`, `PERSON_CLASS = 1`, `CHECK_PHOTO_URL`, `CHECK_PHOTO_SHA256`; `fetch_checkpoint(work) -> str`; `fetch_check_photo(work) -> str`; `person_scores(logits: np.ndarray, class_index: int) -> np.ndarray` (sigmoid of one class per query); `convert_coreml(checkpoint, out_dir, size) -> str` (path to `detector-people.mlpackage`); `convert_onnx(checkpoint, out_dir, size) -> str` (path to `detector-people_onnx/model.onnx`); `compare_person(reference_scores, reference_box, scores, boxes, size) -> (drift, overlap)`; CLI `people_models.py --work W --size S` fetching, converting both and printing the two paths.

- [ ] **Step 1: Write the failing tests** (pure parts only; torch-dependent parts are checked by running)

```python
class PersonScoresTests(unittest.TestCase):
    def test_reads_one_class_not_the_best(self):
        logits = np.array([[[0.0, -2.0, 3.0], [0.0, 1.0, -1.0]]])  # [1, 2 queries, 3 classes]
        got = people_models.person_scores(logits, 1)
        np.testing.assert_allclose(got, 1 / (1 + np.exp([2.0, -1.0])))

class ComparePersonTests(unittest.TestCase):
    def test_identical_outputs_have_no_drift_and_full_overlap(self):
        scores = np.array([0.9, 0.2]); boxes = np.array([[0.5, 0.5, 0.2, 0.4], [0.1, 0.1, 0.05, 0.05]])
        drift, overlap = people_models.compare_person(np.array([0.9, 0.2]), (172.8, 115.2, 211.2, 268.8), scores, boxes, 384)
        self.assertAlmostEqual(drift, 0.0); self.assertGreaterEqual(overlap, 0.999)

    def test_nan_scores_fail_the_check(self):
        with self.assertRaises(SystemExit):
            people_models.check_person_drift(float("nan"), 1.0)
```

`check_person_drift(drift, overlap)` raises `SystemExit` unless `drift <= 0.05 and overlap >= 0.9` (the fish detector's limits, written so NaN fails).

- [ ] **Step 2: Run to verify they fail.** `$PY -I people_models_test.py`. Expected: import or attribute errors.
- [ ] **Step 3: Implement `people_models.py`.** `fetch_checkpoint` mirrors `models.fetch_detector` (download to `<work>/people.pth`, check the pin, `torch.load(weights_only=True)` under `safe_globals([argparse.Namespace])`). Load with `rfdetr.RFDETRNano(pretrain_weights=checkpoint, resolution=size)`. Exports as `models.convert_detector` / `convert_detector_onnx`, with `size` passed through. The check runs `model.predict(photo, threshold=0.0)`, keeps the reference detections whose `class_id` is the person class (confirm the package's class id for "person" against `PERSON_CLASS` on the photo and fail loudly if none scores 0.5), draws the photo at `size` with the ImageNet mean and std, and compares the ten best person scores and the best person box. Choose the check photo from the Commons diver photos (a clear single diver), pin its URL and digest.
- [ ] **Step 4: Run the tests.** Expected: PASS.
- [ ] **Step 5: Convert at 384 and check.** `$PY -I people_models.py --work build/people_work --size 384` (writes under `build/people_work/models/384/`; `-I` keeps the current folder off the import path, so every run goes through a script, never `-c`). Expected: both paths printed, no SystemExit.
- [ ] **Step 6: Commit.** `git add people_models.py people_models_test.py && git commit -m "feat: convert the general-purpose RF-DETR Nano as the diver detector"`

### Task 2: The vision tool runs the diver detector

**Files:**
- Modify: `vision_cli/main.swift` (usage comment, options, settings, result line)

**Interfaces:**
- Produces: `species_vision ... --people PATH` sends the manifest's `peopleDetector` block with `path` set; fails with `people: <problem>` when `settings.peopleProblem` is set; each result line gains `people` (list of `{x,y,width,height,score}` as the app sends them) and `peopleFailure` when present. Without `--people`, output is unchanged.

- [ ] **Step 1: Apply the patch** (the slice 1 scratch diff): read `peopleBlock` from `manifest["peopleDetector"]` merged with `["path": values("--people").first]`; build `sent` as today plus `sent["peopleDetector"] = peopleBlock`; fail on `settings.peopleProblem`; copy `result["people"]` and `result["peopleFailure"]` into the line. Update the usage comment.
- [ ] **Step 2: Build.** `SUBMERSION_APP=... vision_cli/build.sh build/people_work/species_vision`. Expected: exit 0, no warnings.
- [ ] **Step 3: Run on the check photo** with a manifest that adds `peopleDetector` (scoreThreshold 0.3, suppressIoU 0.7, maxBoxes 12, inputSize 384) to the published one, the pack's animal models, and `--people build/people_work/models/384/detector-people.mlpackage`. Expected: one JSON line with a non-empty `people` list, no `peopleFailure`. Then without `--people`: the line has no `people` key.
- [ ] **Step 4: Check the merge tool still builds.** `SUBMERSION_APP=... vision_cli/check_merge.sh build/people_work/merge`. Expected: all `ok`.
- [ ] **Step 5: Commit.** `git add vision_cli/main.swift && git commit -m "feat: the vision tool runs a pack's diver detector with --people"`

### Task 3: The test set's rules

**Files:**
- Create: `people_testset.py`, `people_testset_test.py`

**Interfaces:**
- Consumes: `testset.commons_licence`.
- Produces: `SEED = "divers-2026-12"`; `PHOTO_TARGET = 300`; `FRAME_TARGET = 300`; `FRAME_STEP_S = 2.0`; `MAX_FRAMES_PER_VIDEO = 10`; `OWN_TARGET = 200`; `OWN_PER_VIDEO = 5`; `chosen(ids: list[str], n: int) -> list[str]` (sorted by SHA-256 of `SEED + id`, first n); `commons_entry(page: dict, kinds: tuple[str, ...]) -> dict | None` (None for a non-open licence, a mime not in `kinds`, or no file url); `frame_times(duration_s: float | None, step: float, cap: int) -> list[float]`; `own_times(duration_s: float | None, per_video: int) -> list[float]`; `PUBLIC_FIELDS` (CSV columns: `id, kind, title, author, licence, page_url, file_url, frame_s`).

- [ ] **Step 1: Write the failing tests**

```python
def test_choice_is_stable_and_seeded(self):
    ids = [str(i) for i in range(50)]
    self.assertEqual(people_testset.chosen(ids, 10), people_testset.chosen(list(reversed(ids)), 10))
    self.assertEqual(len(people_testset.chosen(ids, 100)), 50)

def test_non_open_licences_are_dropped(self):
    page = _page(licence="CC BY-NC 4.0", mime="image/jpeg")
    self.assertIsNone(people_testset.commons_entry(page, ("image/jpeg",)))
    self.assertIsNotNone(people_testset.commons_entry(_page(licence="CC BY-SA 4.0", mime="image/jpeg"), ("image/jpeg",)))

def test_frame_times_step_then_spread_to_the_cap(self):
    self.assertEqual(people_testset.frame_times(9.0, 2.0, 10), [0.0, 2.0, 4.0, 6.0, 8.0])
    times = people_testset.frame_times(100.0, 2.0, 10)
    self.assertEqual(len(times), 10); self.assertEqual(times[0], 0.0); self.assertLess(times[-1], 100.0)

def test_short_or_unreadable_video_gives_no_times(self):
    self.assertEqual(people_testset.frame_times(None, 2.0, 10), [])
    self.assertEqual(people_testset.frame_times(0.0, 2.0, 10), [])
    self.assertEqual(people_testset.own_times(None, 5), [])

def test_own_times_skip_the_first_and_last_twentieth(self):
    times = people_testset.own_times(100.0, 5)
    self.assertEqual(len(times), 5); self.assertGreaterEqual(times[0], 5.0); self.assertLessEqual(times[-1], 95.0)
```

`frame_times`: every `step` from 0 while `t < duration`; if more than `cap`, keep `cap` of them evenly spaced by index. `own_times`: `per_video` times evenly spaced within `[0.05, 0.95]` of the duration.

- [ ] **Step 2: Run to verify they fail.** Expected: import error.
- [ ] **Step 3: Implement `people_testset.py`.** Standard library only.
- [ ] **Step 4: Run.** Expected: PASS.
- [ ] **Step 5: Commit.** `git add people_testset.py people_testset_test.py && git commit -m "feat: rules choosing the diver test set"`

### Task 4: Fetching the test set

**Files:**
- Create: `fetch_people.py`
- Create (by running): `testdata/people/public.csv`

**Interfaces:**
- Consumes: Task 3; `fetch_testset._get`, `fetch_testset._download`; ffmpeg/ffprobe.
- Produces: `python -I fetch_people.py photos|videos|own --work W [--folder F]`. Writes images to `W/images/<id>.jpg` (photos) and `W/images/<id>.png` (frames, `<pageid>-<ms>`), own frames to `W/own/images/<n>.png` (numbered, no source name) with their source list in `W/own/sources.json`; appends public rows to `testdata/people/public.csv`.

- [ ] **Step 1: `photos` stage.** Category members (files) of `Category:Underwater photographs of divers` and `Category:Underwater divers` plus their subcategories one level down, through `commons_entry(page, ("image/jpeg",))`, deduplicated by page id, `chosen(..., PHOTO_TARGET)`, downloaded at width 1024 as `fetch_testset` does.
- [ ] **Step 2: `videos` stage.** Category members of the video categories listed in a `VIDEO_CATEGORIES` constant (builder's choice, recorded in code), mimes `video/webm`, `application/ogg`, `video/ogg`. Prefer the listed 720p transcode, else the original when 300 MB or less, else skip. `ffprobe` the duration, `frame_times(..., FRAME_STEP_S, MAX_FRAMES_PER_VIDEO)`, `ffmpeg -ss t -i file -frames:v 1` to PNG, until `FRAME_TARGET` frames. A video that fails any step is logged as skipped. Delete each downloaded video after its frames.
- [ ] **Step 3: `own` stage.** List video files (mp4, mov, m4v; case-insensitive) in `--folder`, `chosen(names, OWN_TARGET // OWN_PER_VIDEO)`, `own_times(duration, OWN_PER_VIDEO)`, frames as above, written as `W/own/images/0001.png` and so on. Nothing from this stage touches `testdata/`.
- [ ] **Step 4: Run all three.** `$PY -I fetch_people.py photos --work build/people_work` then `videos`, then `own --folder FOLDER` (his video folder, given on the command line only). Expected: about 300, about 300 and about 200 images; counts printed; fewer than 30 public videos printed as a warning and reported to the maintainer.
- [ ] **Step 5: Commit.** `git add fetch_people.py testdata/people/public.csv && git commit -m "feat: fetch the diver test set from Commons photos and videos"`

### Task 5: Candidate boxes, contact sheets and the label files

**Files:**
- Create: `people_labels.py`, `people_labels_test.py`
- Modify: `fetch_people.py` (stages `boxes`, `sheets`)

**Interfaces:**
- Consumes: Task 2 tool; Task 4 images.
- Produces: `LABELS = ("diver", "duplicate", "other")`; `LABEL_FIELDS = ("image", "box", "x", "y", "w", "h", "score", "label")`; `MISS_FIELDS = ("image", "misses")`; `blank_rows(results: list[dict]) -> list[dict]` (one row per `people` box, label empty; box numbered best score first); `read_labels(path) -> dict[str, list[dict]]` and `read_misses(path) -> dict[str, int]`, both raising `ValueError` on an empty or unknown label, a duplicate row, or a missing image; `carry(labelled: list[dict], boxes: list[dict], min_iou=0.7) -> list[dict]` (each new box takes the label of the labelled box it overlaps most at `min_iou` or more, else empty); CLI `people_labels.py --check LABELS MISSES` validating both files and printing box and miss totals. Stage `boxes --size S --set public|own` runs the tool with a labelling manifest (scoreThreshold 0.1, suppressIoU 0.7, maxBoxes 300) and writes `W[/own]/boxes-<S>.jsonl`; stage `sheets` draws each box cropped with a 15% margin beside the whole image with that box outlined, captioned `<image> #<box> <score>`, 40 to a sheet.

- [ ] **Step 1: Write the failing tests**

```python
def test_blank_rows_number_boxes_best_first(self):
    rows = people_labels.blank_rows([{"path": "a.jpg", "people": [_b(0.4), _b(0.9)]}])
    self.assertEqual([r["box"] for r in rows], [0, 1]); self.assertEqual(rows[0]["score"], 0.9)

def test_unknown_or_missing_label_is_refused(self):
    for bad in ("", "rope"):
        with self.assertRaises(ValueError):
            people_labels.read_labels(_write([_row("a", 0, bad)]))

def test_carry_matches_at_point_seven(self):
    old = [_row("a", 0, "diver", x=0.1, y=0.1, w=0.2, h=0.4)]
    new = [_b(0.8, x=0.11, y=0.1, w=0.2, h=0.4), _b(0.5, x=0.6, y=0.6, w=0.1, h=0.1)]
    self.assertEqual([r["label"] for r in people_labels.carry(old, new)], ["diver", ""])
```

- [ ] **Step 2: Run to verify they fail.**
- [ ] **Step 3: Implement** `people_labels.py` (standard library; IoU from `boxes.iou`) and the two stages.
- [ ] **Step 4: Run tests.** Expected: PASS.
- [ ] **Step 5: Run `boxes --size 384 --set public` and `sheets`.** Expected: one result per image, error lines counted and printed, a blank `testdata/people/labels-384.csv` and `testdata/people/misses.csv` written, sheets in `build/people_work/sheets/`.
- [ ] **Step 6: Commit.** `git add people_labels.py people_labels_test.py fetch_people.py && git commit -m "feat: candidate diver boxes, contact sheets and label files"`

### Task 6: Labelling the public set

**Files:**
- Fill: `testdata/people/labels-384.csv`, `testdata/people/misses.csv`

- [ ] **Step 1: First pass.** For each sheet, label every box `diver`, `duplicate` or `other`, and record per image the people no box covers.
- [ ] **Step 2: Second pass.** Re-check every `diver` below 0.3 and every `other` or `duplicate` above 0.3 against its sheet.
- [ ] **Step 3: Validate.** `$PY -I people_labels.py --check testdata/people/labels-384.csv testdata/people/misses.csv`. Expected: no error; box and miss totals printed.
- [ ] **Step 4: Commit.** `git add testdata/people/labels-384.csv testdata/people/misses.csv && git commit -m "data: judged diver boxes for the public test set"`

### Task 7: Measuring and choosing the numbers

**Files:**
- Create: `people_score.py`, `people_score_test.py`

**Interfaces:**
- Consumes: `people_labels.read_labels`, `read_misses`; `boxes.merge(runs, iou_threshold=, max_boxes=)` (the app's reading).
- Produces: `TARGET = 0.90`; `SCORES` (0.10 to 0.95 by 0.01); `IOUS = (0.5, 0.6, 0.7)`; `counts(labelled: dict[str, list[dict]], misses: dict[str, int], score: float, iou: float) -> Counts(marks, real, found, people)`; `curve(labelled, misses) -> dict[(iou, score), Counts]`; `choose(curve, labelled) -> Choice(score, iou, max_boxes)` raising `NoBar` when no score reaches `TARGET`; `excluded(results) -> list[str]` (paths with `error`); `report(choice, curves: dict[str, curve], excluded) -> str` (markdown, totals with Wilson intervals from `bars.wilson`); CLI `people_score.py --labels L --misses M [--set public|own] [--choose]`.

- [ ] **Step 1: Write the failing tests** (hand-computed fixtures)

```python
def test_threshold_then_suppression_then_cap(self):
    # two overlapping diver boxes (0.9 diver, 0.8 duplicate, IoU 0.75) and one other at 0.2
    c = people_score.counts(FIX, {}, 0.3, 0.7)
    self.assertEqual((c.marks, c.real, c.found, c.people), (1, 1, 1, 1))
    c = people_score.counts(FIX, {}, 0.1, 0.8)
    self.assertEqual((c.marks, c.real), (3, 1))

def test_misses_count_at_every_bar(self):
    c = people_score.counts(FIX, {"a.jpg": 2}, 0.95, 0.7)
    self.assertEqual(c.people, 3)

def test_bar_is_lowest_score_at_ninety_percent(self):
    self.assertEqual(people_score.choose(CURVE_FIX, LABELS_FIX).score, 0.42)

def test_iou_tie_goes_to_point_seven(self):
    self.assertEqual(people_score.choose(TIE_FIX, LABELS_FIX).iou, 0.7)

def test_max_boxes_rounds_up_to_four_with_floor_twelve(self):
    self.assertEqual(people_score.max_boxes_for(9), 12); self.assertEqual(people_score.max_boxes_for(13), 16)

def test_no_bar_when_share_never_reaches_target(self):
    with self.assertRaises(people_score.NoBar):
        people_score.choose(LOW_FIX, LABELS_FIX)

def test_error_lines_are_excluded_not_empty(self):
    self.assertEqual(people_score.excluded([{"path": "a", "error": "x"}, {"path": "b", "people": []}]), ["a"])
```

`counts` applies, per image, the boxes with `score >= s`, then `boxes.merge([those], iou_threshold=iou, max_boxes=300)`; `real` = kept boxes labelled `diver`; `found` = images' kept diver boxes (one per person by construction); `people` = all `diver`-labelled boxes plus misses.

- [ ] **Step 2: Run to verify they fail.**
- [ ] **Step 3: Implement `people_score.py`.**
- [ ] **Step 4: Run tests.** Expected: PASS.
- [ ] **Step 5: Measure the public set at 384.** `$PY -I people_score.py --labels testdata/people/labels-384.csv --misses testdata/people/misses.csv --choose`. Expected: a chosen `scoreThreshold`, `suppressIoU`, `maxBoxes`, the share of divers found, and the stray marks left by kind. Stop and report to the maintainer if `NoBar`, or divers found < 0.70.
- [ ] **Step 6: Commit.** `git add people_score.py people_score_test.py && git commit -m "feat: measure the diver detector and choose its numbers"`

### Task 8: The 576 px comparison

**Files:**
- Fill: `testdata/people/labels-576.csv`

- [ ] **Step 1: Convert at 576** (Task 1 functions, `size=576`) and run `boxes --size 576 --set public`.
- [ ] **Step 2: Carry and label.** `people_labels.carry` from the 384 labels into `testdata/people/labels-576.csv`; label the empty rows by eye on their sheets. Write `testdata/people/misses-576.csv`: per image, the people the 576 run does not box. `misses.csv` stays as the 384 misses.
- [ ] **Step 3: Measure both against the same people.** Check per image that 384's diver boxes plus 384 misses equal 576's diver boxes plus 576 misses (the same people, counted two ways); fix labels where they disagree. Then record each size's bar, share found, and mean `detectMs` with and without `--people`.
- [ ] **Step 4: Decide.** 384 unless 576 finds at least 5 more divers in 100 at its bar. If 576 wins, the chosen numbers are 576's.
- [ ] **Step 5: Commit.** `git add testdata/people/labels-576.csv testdata/people/misses-576.csv && git commit -m "data: judged diver boxes at 576 px, for the input size choice"`

### Task 9: The maintainer's frames

**Files:**
- Modify: `people_score.py` (`own_report`), `people_score_test.py`

**Interfaces:**
- Produces: `own_report(counts: Counts, flags: list[str]) -> str` (totals only); `own_flags(own: Counts, public: Counts) -> list[str]` naming each escalation rule that fires.

- [ ] **Step 1: Write the failing tests**

```python
def test_own_report_names_no_file(self):
    text = people_score.own_report(people_score.Counts(40, 37, 30, 35), [])
    self.assertNotIn(".png", text); self.assertNotIn("/", text.replace("n/a", ""))
    for suffix in (".mp4", ".mov", ".m4v"):
        self.assertNotIn(suffix, text.lower())

def test_own_flags_fire_below_the_lines(self):
    flags = people_score.own_flags(people_score.Counts(10, 8, 5, 10), people_score.Counts(100, 92, 80, 100))
    self.assertEqual(len(flags), 2)
```

- [ ] **Step 2: Run to verify they fail.** **Step 3: Implement.** **Step 4: Run.** Expected: PASS.
- [ ] **Step 5: Label and measure.** `boxes --size <chosen> --set own`, sheets under `build/people_work/own/sheets/`, labels in `build/people_work/own/labels.csv` and `misses.csv` (never `testdata/`), then `people_score.py --set own` at the chosen numbers. If any flag fires, stop and take both results to the maintainer.
- [ ] **Step 6: Commit** the code only. `git add people_score.py people_score_test.py && git commit -m "feat: report the maintainer's frames as totals, with the escalation rules"`

### Task 10: The cross-engine check

**Files:**
- Create: `people_engines.py`, `people_engines_test.py`

**Interfaces:**
- Produces: `predraw(paths, size, out_dir) -> list[str]` (sRGB-converted, resized to `size` square PNGs, Pillow BICUBIC); `reference(model_path, pngs, block) -> dict[str, list[box]]` (ONNX Runtime, one class at `block["classIndex"]`, threshold, clamp, `boxes.merge` at `suppressIoU` and `maxBoxes`); `compare(a, b, min_iou=0.9) -> Comparison(boxes, photos_differing, max_score_diff)`.

- [ ] **Step 1: Write the failing tests**

```python
def test_same_boxes_match(self):
    c = people_engines.compare({"p": [_b(0.8)]}, {"p": [_b(0.79)]})
    self.assertEqual((c.boxes, c.photos_differing), (1, 0)); self.assertAlmostEqual(c.max_score_diff, 0.01)

def test_a_missing_box_marks_the_photo(self):
    self.assertEqual(people_engines.compare({"p": [_b(0.8)]}, {"p": []}).photos_differing, 1)
```

- [ ] **Step 2: Run to verify they fail.** **Step 3: Implement** (port the slice 1 scratch `compare.py` and `ort_reference.py`, with colour conversion to sRGB via Pillow's ImageCms when a profile is embedded). **Step 4: Run.** Expected: PASS.
- [ ] **Step 5: Run the check** over the public photos and frames at the chosen numbers: pre-draw; Swift via the tool; Dart via `SPECIES_VISION_REQUEST=<request with peopleDetector> flutter test tool/species_vision_onnx/species_vision_onnx_test.dart` in the app; the reference. Expected: Swift vs Dart, and each vs reference, 0 photos differing at IoU 0.9; record box counts and largest score differences. A differing photo is investigated before going on.
- [ ] **Step 6: Commit.** `git add people_engines.py people_engines_test.py && git commit -m "feat: check the diver detector alike in both engines on identical inputs"`

### Task 11: The manifest

**Files:**
- Create: `add_people.py`, `add_people_test.py`
- Modify: `manifest.py` (`add_people(published, block, files, credit) -> dict`)

**Interfaces:**
- Consumes: `models.zip_model`, `manifest.file_entry`.
- Produces: `BASE_VERSION = "2026.11.20.0513"`, `BASE_MANIFEST_SHA256` (pinned); CLI `add_people.py --manifest PUBLISHED --models DIR --block BLOCK.json --out OUT` writing `detector-people.coreml.zip`, `detector-people.onnx.zip` and `manifest.json` to OUT.

- [ ] **Step 1: Write the failing tests**

```python
def test_adds_only_block_files_and_credit(self):
    out = manifest.add_people(PUBLISHED, BLOCK, [CORE, ONNX], CREDIT)
    self.assertEqual(out["peopleDetector"], BLOCK)
    self.assertEqual(out["files"], PUBLISHED["files"] + [CORE, ONNX])
    self.assertEqual(out["credits"], PUBLISHED["credits"] + [CREDIT])
    self.assertEqual({k: v for k, v in out.items() if k not in ("peopleDetector", "files", "credits")},
                     {k: v for k, v in PUBLISHED.items() if k not in ("files", "credits")})

def test_refuses_a_manifest_that_is_not_the_base(self):
    self.assertEqual(add_people.main(["--manifest", _write(b"{}"), "--models", "x", "--block", "y", "--out", "z"]), 1)
```

- [ ] **Step 2: Run to verify they fail.** **Step 3: Implement.** The block JSON has the chosen numbers, `"format": "rfdetr"`, `"file": "detector-people"`, `"mean": [0.485, 0.456, 0.406]`, `"std": [0.229, 0.224, 0.225]`, `"classIndex": 1`. **Step 4: Run.** Expected: PASS.
- [ ] **Step 5: Build the files.** Run with the published manifest (downloaded with `gh release download 2026.11.20.0513 -p manifest.json`) into `build/people_work/pack/`. Expected: two zips about 50 MB each and a manifest; the app's manifest parser accepts it (run the app's `test/features/species_id/domain/species_pack_manifest_people_test.dart` unchanged, then parse the file with a one-off `dart run` script printing `peopleDetector` and `peopleDetectorProblem`: problem null).
- [ ] **Step 6: Commit.** `git add add_people.py add_people_test.py manifest.py && git commit -m "feat: add the diver detector to a published pack's manifest"`

### Task 12: Records and pull requests

**Files:**
- Create: `testdata/people/report.md` (species-pack)
- Modify: `README.md` (species-pack: the diver detector and how to rerun its measurement)
- Modify (app): `docs/developer/species-identification.md` (people detector section: the measured numbers, the test set, the report's location); `docs/design/specs/2026-12-18-divers-in-media-design.md` (the placeholder note points to the slice 2 spec and the numbers)

- [ ] **Step 1: Write the report**: test set sizes and credits location, labelling totals, the chosen numbers and the curve around them, stray marks by kind, the 576 comparison and times, the maintainer's frames as totals with any flags, the engine check result, the ffmpeg decoding note.
- [ ] **Step 2: Run every new test file and `no_dashes.py`** over changed files. Expected: all pass, no dashes.
- [ ] **Step 3: Commit and push species-pack; open its PR** with body linking `Part of submersion-app/submersion#5887`, the spec and plan in the app repo, and the engine check result.
- [ ] **Step 4: Commit the app records** on `ericgriffin/divers-pack-design-5887` (with this plan and the spec), push, open the app PR with `Part of #5887`. No visible UI change: delete the Screenshots section.
- [ ] **Step 5: Tell the maintainer** the numbers, the escalations if any, and that the files are built and unpublished; a test pre-release only on his go.
