# Marine life identification: cloud model benchmark

A repeatable test that asks hosted vision models (Claude first, any other
provider later) to name the species in the accuracy test set's photos, and
compares them with the on-device species pack on the same photos, at the same
time measuring what the cloud models cost. Builds on
[measured accuracy](2026-11-17-marine-life-identification-measured-accuracy-design.md),
whose test set, scorer and held-out split it reuses.

Where a decision was made by the maintainer it is marked **(decided)**.
Where it is the designer's call, open to correction, it is marked
**(proposed)**.

## Why

The maintainer is considering letting divers use cloud models for species
identification. Before any of that is built, the maintainer wants to know:

1. **Would cloud models name species better than the on-device pack?**
2. **If so, what would it cost, and is that cost worth it?**
3. **Where is the on-device pack weak?** Photos a cloud model names right
   and the pack names wrong point at the pack's gaps.

The test must be **repeatable**: rerun when a new pack ships or a new model
is released, for any model, with results **recorded over time** so the
maintainer can see whether models (and the pack) improve **(decided)**.

A 30-photo trial (`species-pack/llm_probe.py`, 2026-12-07) suggested a large
spread between Claude's tiers (open naming, species right: Haiku 5.5 33%,
Sonnet 5.5 40%, Opus 5.5 83%), too small a sample to trust, and with nothing
to compare the pack against on the same photos. This design replaces it.

## Goals

- The same held-out photos scored for the pack and for each cloud model, by
  the same definitions, so the comparison is fair.
- Cost reported next to accuracy: per photo, per typical trip, per extra
  correct name over the pack, and for a "second opinion" setup.
- Breakdowns and photo lists that show where the pack is weak.
- Any model added through a small provider plug-in; Claude first
  **(decided)**.
- Reruns cost nothing for answers already recorded; a new pack or a new
  model pays only for what is new.
- A committed history of each run's summary, comparable over time.

## Non-goals

- Building cloud naming into the app. This only measures.
- OpenAI or other providers now. The plug-in shape must allow them; only
  Claude is built **(decided)**.
- Changing the pack, its bars or its release gate.

## Anti-goals

These would make the test worse than useless even if it ran:

- **An unfair comparison:** the pack and the cloud models scored on
  different photos, by different definitions, or the cloud models' threshold
  tuned on the photos it is scored on.
- **Leakage reported as accuracy:** iNaturalist photos are likely in the
  models' training data. A score that rises because a newer model memorised
  the test set must be visible as such.
- **A history that silently changes meaning:** a line drawn through a change
  of test set, prompt or grading.
- **Spending without consent:** no paid call before the maintainer has seen
  the estimate and said yes.
- **Committing photos or raw answers to git.**

## Approaches

1. **A benchmark tool in `species-pack` beside `score.py`, joined to its
   per-photo output (chosen).** Each part does one job; `score.py` gains only
   additive fields; the release gate is untouched. Cost: one more tool to
   maintain.
2. **Cloud models as another engine inside `score.py`.** One report, but
   `score.py` is built around embeddings, bar search and detector merges,
   while a cloud model returns a name and a confidence. Forcing it in would
   put the pack's release gate at risk.
3. **An off-the-shelf evaluation framework.** Provider plug-ins for free,
   but GBIF grading, the held-out join, the cost figures and the history are
   custom anyway, and it adds a framework and its configuration language to a
   repository that otherwise depends on little.

The maintainer said to proceed with the designer's pick, approach 1
**(decided)**.

## Where it lives

- In the **`species-pack` repository** **(decided)**, which already holds the
  test set, `score.py`, the GBIF and iNaturalist tooling, and the rule that
  the pack is measured there. It keeps that repository's conventions: a
  `_test.py` per module, `no_dashes.py`, tests on the standard library (and
  numpy) alone. Provider SDKs (`anthropic`) are imported only when a provider
  is called, so the tests never need them.
- `llm_probe.py` is retired once the benchmark replaces it **(proposed)**.

## What is compared

### The photos

- **The held-out underwater photos of the natural sample**, exactly the
  photos `score.py` scores and marks `held_out` in `per_photo.json`
  **(proposed)**. `score.py` scores only iNaturalist photos marked
  underwater (2,155 in the natural sample) and splits only those into its
  tune and held-out halves; the pack's bars were chosen on the tune half, so
  the held-out half is the only fair ground for the pack. That is about
  1,080 photos. Out-of-water photos have no pack result and are left out;
  divers' photos are underwater anyway.
- A `--limit N` trial draws a stratified subset of the held-out photos (by
  group), fixed by a seed, for cheap runs. Trial runs are never written to
  the history **(proposed)**.
- Junk photos (Commons, no animal) are left out of the first version: they
  test whether a model names nothing, which matters for auto-applying names
  but not for the maintainer's three questions **(proposed)**.

### What each side is given

- **The whole photo, plus region and coordinates rounded to whole degrees**
  **(proposed)**. That is "photo in, name out", the same as the pack, which
  runs its own detector and names the largest box with the location table.
  The question is which gives the diver the better name, so both sides own
  their whole pipeline. A crop mode (the pack's largest box, read from
  `score.py`'s run files) can be added later to separate finding from
  naming; it is not built now.
- **Open naming:** the model names the species; there is no list to choose
  from **(proposed)**. The trial's closed mode built its list from the test
  set with the right answer always in it, which flatters the model; a
  realistic list would be the pack's nearby species, which belongs with a
  future crop mode, not here.

### The pack's side

`score.py` already writes `per_photo.json` per detector set and fitting.
Each photo carries `named_right`, `confident_right`, `confident_wrong`,
`group`, `sample`, `held_out` and `gbif_key`. The benchmark needs a few more,
added without changing any existing field, so `gate.py` and `engine_gate.py`
keep working **(proposed)**:

- `named`: named at the bars the app names at (whether right or wrong).
- `confident`: named at the confident level.
- `top1_right`: the top candidate is the label, bars ignored.
- `top_gbif_key`: the top candidate's GBIF key, so lists can show what the
  pack said.
- `in_pack`: the label species is among the pack's candidates.
- `side`: the shorter side of the largest box, for size breakdowns (absent
  when there is no box).

The benchmark reads the per-photo entry of **the setup the pack ships**:
the detector set the pack's manifest carries, with the crop fitting packs
are built with (`CROP_FIT` in `manifest.py`), for example `both centreCrop`
**(proposed)**. Not `results.json`'s recommendation or chosen fitting, which
can be missing or differ from what the app runs. If `per_photo.json` has no
entry for that setup, the benchmark stops and says so rather than comparing
against a setup the app does not run. It records the pack version and the
setup it compared against.

### Species the pack does not carry

The pack can only name its candidates; a cloud model can name anything.
Every headline figure is shown twice: over all photos, and over photos whose
species is in the pack (`in_pack`) **(proposed)**. The first answers "which
gives divers better names"; the second answers "is the pack's naming weak or
is its list short", which is part of question 3.

## Grading

- A cloud answer is a scientific name and a confidence from 0 to 1, through
  structured output.
- It is graded through GBIF: the name is matched (`/species/match`), a
  synonym resolved to its accepted species, and compared with the label's
  accepted species key. A synonym of the right species is right. Genus is
  graded the same way **(proposed)**, as in the trial.
- GBIF answers are cached and the cache is **committed** with the history
  (`benchmarks/gbif_cache.json`), so a rerun grades exactly as before even if
  GBIF's taxonomy changes **(proposed)**. A change to grading rules bumps a
  grading version.
- Refusals, truncated answers and errors are recorded as such. Errors are
  retried on the next run; refusals and truncations count as not named.

## The measures

For the pack and for each cloud model configuration, on the same photos:

1. **Top-1 accuracy**, no abstaining: the pack's `top1_right` against the
   cloud model's answer. The plainest "who names better".
2. **Named and right at matched coverage, and at matched precision.** The
   pack names only above its bars, so it covers some share of photos at
   some precision. Each cloud model gets two confidence cut-offs: one where
   it names the same share of photos as the pack (compare precision), and
   one where its names are as accurate as the pack's (compare coverage). The
   cloud model's whole coverage and precision curve is reported too, so the
   matching hides nothing **(proposed)**.
3. **Confidently wrong:** names given at the pack's confident level (for the
   pack) or confidence of at least 0.8 (for a cloud model) that are wrong.
   These are the answers that would mislead a diver.
4. **Second opinion:** the pack keeps the photos it names confidently; the
   cloud model is asked only about the rest, and its answer counts as a name
   **only when its confidence clears a cut-off at which its names are at
   least as accurate as the pack's**, so the app never becomes less
   trustworthy **(decided)**. That cut-off is chosen on the photos the cloud
   would actually be asked about (the pack not confident), which are harder
   than the rest; a cut-off chosen on all photos would not keep the promise
   (found in the final review, 2026-12-08). Reported: the share of photos sent to the
   cloud, the combined coverage and precision, the extra correct names over
   the pack alone, and the cost.

**Cut-offs are never chosen on the photos they are scored on.** The cloud
models are run only on the held-out photos (running the tune half too would
double the cost), so both cut-offs are chosen by two-fold cross-fitting:
the held-out photos are split in two by a fixed rule, each half's cut-off is
chosen on the other half, and the scores of the two halves are pooled
**(proposed)**. The pack's coverage and precision that a cut-off matches are
its figures at the bars the app names at, on the fold the cut-off is chosen
on. Cut-offs are chosen once on all compared photos and reused for every
breakdown and for the species the pack carries, so the parts add up to the
whole and each subset is scored by the rule the app would run. The report
shows the coverage and precision each matched cut-off actually reached,
since confidences come in steps.

All rates carry 95% Wilson intervals (`metrics.rate`), and a cloud model is
called better than the pack only where a paired test on the same photos says
so, as `score.py` does between detectors **(proposed)**.

## Cost

- Tokens come from each response's usage; prices from a committed table
  (`benchmarks/prices.json`: model, input and output price per million tokens,
  batch discount, the date checked). The history records the prices used.
- Full runs use the **Message Batches API**, half price, results within a
  day, matched back by `custom_id` **(proposed)**. Trial runs call directly,
  for quick answers. Both the price paid and the list price are reported, so
  a reader can see what live, per-photo use in the app would cost.
- Reported per model configuration: cost per photo; per 500-photo trip; the
  second-opinion setup's cost per photo and per trip; and **cost per extra
  correct name**: the second-opinion setup's cost divided by the extra
  correct names it adds, counted by the matched-precision rule in measure 4
  **(decided)**.
- Before any paid call the tool prints the estimate and waits for a yes;
  `--max-usd` stops a run that would pass a ceiling **(proposed)**.

Whether the cost is worth it is the maintainer's judgement; the report gives
the figures to make it with.

## Where the pack is weak

- Breakdowns of every measure by group, region and box size (the size
  buckets in `metrics.size_bucket`).
- **Cloud right, pack wrong:** each photo with its iNaturalist link, the
  label, what the pack said and what each cloud model said. These are leads
  for the pack's candidates, training data or bars.
- **Everyone wrong:** photos no model and not the pack name right, listed
  separately: hard photos, or wrong labels in the test set.
- Species the cloud names right that the pack does not carry (`in_pack`
  false), as candidates to add.

## Leakage

Each model configuration records the model's training cutoff (a hand-kept
field in `prices.json`, or a separate models table). Each test photo has a
`created` date. The report scores photos taken after the cutoff separately
whenever there are at least 30 of them, and shows the two side by side
**(proposed)**. A model that scores much worse on later photos was partly
recognising photos it had seen.

## Repeatability and history

- **Photo fingerprints:** a committed `testdata/photo_hashes.csv` (photo key,
  SHA-256, bytes) written the first time the photos are fetched. Every run
  checks each photo against it; a missing or changed photo is reported and
  left out of that run, and the run records how many were left out
  **(proposed)**. A frozen copy of the photos as a release asset is not built
  now; it is the fallback if photos start disappearing.
- **Answers:** stored in `build/benchmark/answers/` (git-ignored), one file
  per model configuration and prompt version, keyed by photo key and photo
  hash. A rerun skips what is stored.
- **A model configuration** is the provider, the model id and its settings
  (for Claude, the effort level), named together, for example
  `claude:claude-opus-5-5:effort=medium`. Several configurations of one model
  can be compared.
- **History:** each full run appends one record to a committed
  `benchmarks/history.jsonl`: date, model configuration, pack version,
  test-set fingerprint (the CSV's hash and the photos left out), prompt
  version, grading version, prices used, and every headline figure with its
  interval. A generated `benchmarks/README.md` shows the history as tables,
  starting a new series whenever the test set, prompt or grading version
  changes, so no line crosses a change of meaning.
- The full report for one run (`report.md`, with the lists) goes to
  `build/benchmark/` and is not committed; the history holds the numbers.

## The Claude provider

- Messages API for trials, Message Batches API for full runs.
- Image sent as base64 with its media type taken from the file's bytes (the
  trial failed on a PNG saved as `.jpg`).
- Structured output (`output_config.format`) for the answer; effort set per
  configuration, `medium` by default **(proposed)**, since thinking cannot
  be switched off on Opus 5.5 and effort is the depth control.
- No refusal fallback: an answer must come from the model named, so a refusal
  is recorded as a refusal.
- Starting set: Haiku 5.5, Sonnet 5.5 and Opus 5.5 at `medium`
  **(proposed)**.

## Before the first run

1. Fetch the photos: `python -I fetch_testset.py photos-from-csv`.
2. Score the current pack with `score.py` (Core ML on a Mac), with the
   added per-photo fields.
3. Then the benchmark: a trial run, then a full run, with the maintainer's
   yes on each estimate.

## Left to the builder

- Module and command names, the report's layout, and how providers are
  registered.
- How a matched cut-off is computed when ties make the exact share or
  precision unreachable (the nearest at or below the pack's coverage; the
  nearest at or above the pack's precision), and the fixed rule that splits
  the held-out photos for cross-fitting.
- The prompt's wording, within: whole photo, region and rounded coordinates,
  scientific name and calibrated confidence, nothing that hints at the answer.
