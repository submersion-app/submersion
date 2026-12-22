# Marine life cloud model benchmark Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A repeatable benchmark in `species-pack` that asks cloud vision models (Claude first) to name the species in the held-out underwater test photos, compares them with the on-device pack on the same photos, reports accuracy beside cost, and records each full run in a committed history.

**Architecture:** Small single-purpose modules beside `score.py` (photos, grading, providers, answers, measures, report) and one CLI, `benchmark.py`. The pack's side is read from `score.py`'s `per_photo.json`, which gains additive fields. Cloud answers are stored per model configuration and prompt version, so reruns are free.

**Tech Stack:** Python 3.14, standard library (`unittest`, `json`, `csv`, `hashlib`, `urllib`), `anthropic` SDK imported only inside the Claude provider.

**Spec:** [marine life cloud model benchmark](../specs/2026-12-07-marine-life-cloud-model-benchmark-design.md)

## Global Constraints

- Work in the `species-pack` repository on a new branch `cloud-model-benchmark` cut from `main`. Do not push.
- Every module gets a `<module>_test.py` in the repo's style (`unittest`, loaded with `importlib`, runnable as `python3.14 -I <module>_test.py`). Tests use the standard library only, never the network, never an API key.
- `anthropic` is imported inside `ClaudeProvider` methods only, so every test and every offline command runs without it.
- Run `python3.14 -I no_dashes.py <files>` on every changed file before each commit.
- Commit messages, file contents and comments never mention the tool that wrote them (repo and global rules). Model ids such as `claude-opus-5-5` are subject matter and allowed.
- Run only the test files a task writes or changes, by path.
- Photos compared: iNaturalist rows with `underwater == "yes"`, `sample == "natural"`, and `held_out` true in `per_photo.json`.
- The pack setup compared: the pack's `manifest.json` `detectorIds` (two ids map to `"both"`, one id maps to itself) and its `cropFit`; the per-photo key is `f"{set} {cropFit}"`. Stop if `results.json["pack"] != manifest["packVersion"]` or the key is absent.
- Each cloud request: the whole photo, `max_tokens=16000`, structured output, effort from the configuration (default `medium`), no refusal fallback.
- Confidence of at least `0.8` is "confident" for a cloud model.
- Second opinion (decided): keep the pack's confident names; for the rest, use the cloud answer only when its confidence clears its matched-precision cut-off; otherwise the pack's suggested name if it has one.
- Cut-offs are chosen by two-fold cross-fitting on the held-out photos, folds by `int(sha256(id).hexdigest(), 16) % 2`.
- Full runs use the Message Batches API; each batch at most `MAX_BATCH_BYTES = 200_000_000` bytes of request JSON. `--limit` trial runs call directly and never write the history.
- No paid call before the estimate is printed and the user answers `y` (or `--yes`); `--max-usd` aborts a run whose estimate exceeds it.

## Review Focus

1. **A photo where the pack found no box.** Expect: counted, pack not named, `top1_right` false, size bucket `no box`. Test in Task 1 and Task 6.
2. **A refusal, a truncated answer or an API error.** Expect: refusal and truncation count as "not named" and are not retried; errors are not stored as answers and are retried next run. Tests in Task 4 and Task 5.
3. **A run interrupted after a batch was submitted.** Expect: the next run collects the pending batch instead of submitting and paying again. Test in Task 8.
4. **GBIF failing mid-grade.** Expect: the run stops with the error, the cache keeps what was graded, and no answer is graded wrong because of a network failure. Test in Task 3.
5. **A changed or missing photo.** Expect: left out of the run, counted in the report and history, never sent to a model. Test in Task 2 and Task 8.

---

### Task 1: Per-photo pack fields in `score.py`

**Files:**
- Modify: `score.py` (`evaluate`, its inner `per_photo`)
- Test: `score_test.py`

**Interfaces:**
- Produces: `score.pack_photo_fields(crop: dict | None, surer, min_side: int, namer) -> dict` returning `{"named": bool, "confident": bool, "top1_right": bool, "top_gbif_key": int | None, "in_pack": bool, "side": int | None}`. `per_photo.json` entries gain those six keys; existing keys unchanged.

- [ ] **Step 1: Create the branch**

Run: `git switch -c cloud-model-benchmark`

- [ ] **Step 2: Write the failing tests** in `score_test.py`, class `PackPhotoFieldsTests`:

```python
def test_no_crop_is_not_named(self):
    f = score.pack_photo_fields(None, BARS, 32, NAMER)
    self.assertEqual(f, {"named": False, "confident": False, "top1_right": False,
                         "top_gbif_key": None, "in_pack": False, "side": None})

def test_crop_reports_top_candidate_and_side(self):
    f = score.pack_photo_fields(CROP_RIGHT, BARS, 32, NAMER)
    self.assertTrue(f["top1_right"]); self.assertEqual(f["top_gbif_key"], 2384533)
    self.assertEqual(f["side"], 180); self.assertTrue(f["in_pack"])
```

Build `NAMER` as a stub with `candidates = [{"gbifKey": 2384533}, ...]`, `BARS` and `CROP_RIGHT` from the existing `bars.Scored` fields, with `named`/`confident` asserted against `bars.named` on the same input.

- [ ] **Step 3: Run** `python3.14 -I score_test.py`. Expected: FAIL, `pack_photo_fields` not defined.

- [ ] **Step 4: Implement `pack_photo_fields`** and call it from `per_photo` (merge its dict into each entry). `top_gbif_key` comes from `namer.candidates[index]["gbifKey"]` of the top ranked candidate with location; `_crop_record` must keep that index (add `"top_index"` to the record).

- [ ] **Step 5: Run** `python3.14 -I score_test.py`. Expected: PASS. Also run `python3.14 -I gate_test.py` and `python3.14 -I engine_gate_test.py` (readers of `per_photo.json`). Expected: PASS.

- [ ] **Step 6: Commit** `git commit -am "feat: per-photo pack fields for comparing other namers"`

---

### Task 2: Photos: fingerprints, media type, selection

**Files:**
- Create: `bench_photos.py`, `bench_photos_test.py`
- Create (by the CLI later): `testdata/photo_hashes.csv` with columns `key,sha256,bytes`

**Interfaces:**
- Produces:
  - `photo_key(row) -> str` = `f"{row['source']}_{row['id']}"` (the photo file is `<key>.jpg`, as `score._photo` names it)
  - `media_type(data: bytes) -> str`: `image/jpeg`, `image/png`, `image/gif` or `image/webp` from magic bytes; `ValueError` otherwise
  - `write_hashes(rows, photo_dir, path) -> int` (rows written)
  - `read_hashes(path) -> dict[str, tuple[str, int]]`
  - `check_photos(rows, photo_dir, hashes) -> tuple[list[dict], dict[str, str]]`: usable rows, and problems keyed by photo key with values `"missing"`, `"changed"` or `"unrecorded"`
  - `compared_rows(rows, per_photo: dict) -> list[dict]`: iNaturalist, underwater, natural, `per_photo[row["id"]]["held_out"]` true
  - `trial_subset(rows, n, seed="bench-2026-12") -> list[dict]`: round robin over groups (largest first), rows in each group ordered by `sha256(seed + id)`

- [ ] **Step 1: Write the failing tests** (`bench_photos_test.py`): `test_media_type_reads_png_named_jpg` (PNG magic bytes give `image/png`), `test_media_type_rejects_unknown`, `test_hashes_round_trip`, `test_check_photos_flags_missing_changed_unrecorded` (three temp files, one edited after hashing, one deleted, one never hashed), `test_compared_rows_keeps_only_held_out_underwater_natural`, `test_trial_subset_is_stable_and_spread` (same output twice; with 3 groups and n=6, two of each).
- [ ] **Step 2: Run** `python3.14 -I bench_photos_test.py`. Expected: FAIL (module missing).
- [ ] **Step 3: Implement** `bench_photos.py` with the signatures above.
- [ ] **Step 4: Run** `python3.14 -I bench_photos_test.py`. Expected: PASS.
- [ ] **Step 5: Commit** `git add bench_photos.py bench_photos_test.py && git commit -m "feat: benchmark photo fingerprints and selection"`

---

### Task 3: Grading through GBIF

**Files:**
- Create: `bench_grading.py`, `bench_grading_test.py`
- Create (by the CLI later): `benchmarks/gbif_cache.json`

**Interfaces:**
- Consumes: `testset.accepted_key(match) -> int | None`
- Produces:
  - `GRADING_VERSION = 1`
  - `class Grader(cache_path: str, fetch=default_fetch)`, where `fetch(url) -> dict` raises on network failure
  - `Grader.truth(gbif_key: str) -> tuple[int | None, int | None]` (accepted species key, genus key), via `/species/{key}`, following `acceptedKey` once
  - `Grader.answer(name: str) -> tuple[int | None, int | None]`, via `/species/match?name=`, species from `testset.accepted_key`, genus from the reply's `genusKey`; names are stripped of parentheses and extra spaces, cache key lower-cased
  - `Grader.grade(gbif_key: str, said: str | None) -> tuple[bool, bool]` (species right, genus right); a species-right answer is genus-right
  - `Grader.save() -> None`, writing sorted, indented JSON through a `.part` file

- [ ] **Step 1: Write the failing tests** with a fake `fetch` that serves canned replies and counts calls: `test_synonym_of_the_label_is_right`, `test_wrong_species_same_genus_is_genus_only`, `test_unmatched_name_is_wrong`, `test_none_answer_is_wrong_without_fetching`, `test_cache_prevents_second_fetch_and_survives_save` (new `Grader` on the saved file makes 0 calls), `test_fetch_failure_raises_and_keeps_earlier_entries` (fetch raises on the second name: `grade` raises `OSError`, and after `save()` the first name is still cached).
- [ ] **Step 2: Run** `python3.14 -I bench_grading_test.py`. Expected: FAIL.
- [ ] **Step 3: Implement** `bench_grading.py`. `default_fetch` reuses `fetch_testset._get` (its retry and `User-Agent`).
- [ ] **Step 4: Run** `python3.14 -I bench_grading_test.py`. Expected: PASS.
- [ ] **Step 5: Commit** `git add bench_grading.py bench_grading_test.py && git commit -m "feat: grade species answers through GBIF with a committed cache"`

---

### Task 4: Providers and the Claude provider

**Files:**
- Create: `bench_providers.py`, `bench_providers_test.py`

**Interfaces:**
- Consumes: `bench_photos.media_type`
- Produces:
  - `PROMPT_VERSION = 1`; `SYSTEM` (the trial's system text from `llm_probe.py`); `ANSWER_SCHEMA` (`scientific_name: str`, `confidence: number`, required, `additionalProperties: False`)
  - `prompt_text(row) -> str`: `"Region: {region with - as space}, near latitude {round(lat)}, longitude {round(lon)}.\nWhat species is this?"`
  - `@dataclass(frozen=True) ModelConfig(provider: str, model: str, settings: tuple[tuple[str, str], ...])` with `slug` (`"claude:claude-opus-5-5:effort=medium"`) and `parse_config(text: str) -> ModelConfig` (missing `effort` becomes `medium` for `claude`)
  - `@dataclass(frozen=True) Answer(status: str, name: str | None, confidence: float | None, tokens_in: int, tokens_out: int, note: str = "")`, `status` one of `ok`, `refusal`, `truncated`
  - `class ClaudeProvider(client=None)`:
    - `request_params(config, row, image: bytes) -> dict` (pure)
    - `answer_from_message(message) -> Answer` (pure)
    - `ask(config, row, image) -> Answer` (raises on API errors)
    - `submit_batches(config, items: list[tuple[str, dict, bytes]]) -> list[str]` (batch ids; items are `(custom_id, row, image)`)
    - `batch_state(batch_id) -> str` (`"ended"` or other)
    - `batch_answers(batch_id) -> dict[str, Answer | Exception]`
  - `chunk_by_size(items: list, size_of, limit: int = MAX_BATCH_BYTES) -> list[list]`
  - `PROVIDERS: dict[str, type] = {"claude": ClaudeProvider}`; `provider_for(config, client=None)`

- [ ] **Step 1: Write the failing tests**: `test_parse_config_defaults_effort`, `test_slug_round_trips`, `test_prompt_rounds_coordinates_and_hides_label` (the label's name is not in the text), `test_request_uses_sniffed_media_type_and_effort` (PNG bytes give `"image/png"`; `output_config == {"effort": "medium", "format": {"type": "json_schema", "schema": ANSWER_SCHEMA}}`; `max_tokens == 16000`; no `fallbacks` key), `test_answer_from_message_ok`, `test_answer_from_refusal_and_max_tokens` (statuses `refusal`, `truncated`, `name` None), `test_tokens_include_cache_reads`, `test_chunk_by_size_respects_limit` (sizes 60, 60, 60 with limit 100 give three chunks; 40, 40, 40 give two), `test_batch_answers_maps_errored_to_exception` (fake client whose `messages.batches.results` yields one succeeded and one errored result).

  Fake messages are `types.SimpleNamespace` objects with `stop_reason`, `stop_details`, `content`, `usage`.

- [ ] **Step 2: Run** `python3.14 -I bench_providers_test.py`. Expected: FAIL.
- [ ] **Step 3: Implement** `bench_providers.py`. `ask` uses `client.messages.create(**request_params(...))`; batches use `client.messages.batches.create(requests=[{"custom_id": ..., "params": ...}])`, `.retrieve(id).processing_status`, `.results(id)`. The client is `anthropic.Anthropic()` created on first use when none was given.
- [ ] **Step 4: Run** `python3.14 -I bench_providers_test.py`. Expected: PASS.
- [ ] **Step 5: Commit** `git add bench_providers.py bench_providers_test.py && git commit -m "feat: benchmark providers, Claude first"`

---

### Task 5: Answer store and pending batches

**Files:**
- Create: `bench_answers.py`, `bench_answers_test.py`

**Interfaces:**
- Consumes: `ModelConfig`, `Answer`, `PROMPT_VERSION`
- Produces:
  - `ROOT = os.path.join(app_repo.BUILD, "benchmark")`
  - `answers_path(config, root=ROOT) -> str`: `<root>/answers/<slug with : and = replaced by _>/prompt-<PROMPT_VERSION>.jsonl`
  - `load_answers(path) -> dict[tuple[str, str], dict]` keyed by `(photo key, sha256)`; later lines win
  - `append_answer(path, key, sha, answer: Answer, batch: bool) -> None` (one JSON line with every `Answer` field, `batch`, and `at` as an ISO timestamp)
  - `pending_path(config, root=ROOT) -> str`; `load_pending(path) -> dict` (`{"batches": [ids], "items": {custom_id: [key, sha]}}`, empty when absent); `save_pending(path, pending)`; `clear_pending(path)`

- [ ] **Step 1: Write the failing tests**: `test_round_trip_and_later_line_wins`, `test_changed_photo_hash_is_a_different_answer`, `test_slug_is_safe_as_a_folder_name` (no `:` or `=` in the path's folder), `test_pending_round_trip_and_clear`.
- [ ] **Step 2: Run** `python3.14 -I bench_answers_test.py`. Expected: FAIL.
- [ ] **Step 3: Implement** `bench_answers.py`.
- [ ] **Step 4: Run** `python3.14 -I bench_answers_test.py`. Expected: PASS.
- [ ] **Step 5: Commit** `git add bench_answers.py bench_answers_test.py && git commit -m "feat: benchmark answer store and pending batches"`

---

### Task 6: Measures

**Files:**
- Create: `bench_measures.py`, `bench_measures_test.py`

**Interfaces:**
- Consumes: `metrics.rate`, `metrics.size_bucket`, `bars.mcnemar_p`
- Produces:
  - `@dataclass(frozen=True) Photo(id, key, group, region, created, page_url, label, in_pack, side, pack: dict, cloud: dict | None)`. `pack` holds the Task 1 fields plus `named_right`, `confident_right`, `confident_wrong`. `cloud` holds `said`, `confidence`, `species_ok`, `genus_ok`, `status`, `tokens_in`, `tokens_out`, `batch`; None when no answer is stored.
  - `fold_of(photo_id: str) -> int`
  - `cutoff_for_coverage(pairs: list[tuple[float, bool]], coverage: float) -> float | None`: the lowest confidence `c` such that the share of pairs with confidence `>= c` is at most `coverage`, as close to it as ties allow; None when nothing can be named at or below it
  - `cutoff_for_precision(pairs, precision: float) -> float | None`: the lowest `c` whose named pairs have precision `>= precision`; None when no `c` reaches it
  - `cross_fit(photos, choose: Callable[[list[Photo]], float | None]) -> dict[str, float | None]`: each photo's cut-off, chosen on the other fold
  - `cost(tokens_in, tokens_out, price: dict, batch: bool) -> float` (`price` has `input`, `output` per million and `batch_discount`)
  - `compare(photos, price: dict) -> dict` with keys `photos`, `top1` (pack and cloud `metrics.Rate` dicts and McNemar `p`), `matched_coverage`, `matched_precision`, `confidently_wrong`, `second_opinion` (`sent`, `combined_coverage`, `combined_precision`, `extra_right`, `p`), `curve` (coverage and precision at cut-offs 0.0, 0.05, ..., 1.0), `cost` (`per_photo_paid`, `per_photo_list`, `per_trip_list` for 500 photos, `second_opinion_per_photo_list`, `per_extra_right_list`, None when `extra_right <= 0`)
  - `compare_both(photos, price) -> dict`: `{"all": compare(photos), "in_pack": compare([p for p in photos if p.in_pack])}`
  - `breakdown(photos, key: Callable[[Photo], str], price) -> dict[str, dict]` (`compare` per group; size key uses `"no box"` when `side` is None)
  - `leakage(photos, cutoff_date: str | None, price) -> dict | None`: `compare` on photos with `created >= cutoff_date` and on the rest, when both have at least 30 photos; None otherwise
  - `lists(photos) -> dict`: `cloud_right_pack_wrong`, `everyone_wrong`, `not_in_pack_cloud_right` (photo dicts with `label`, `page_url`, pack `top_gbif_key`, cloud `said`)

  A cloud answer whose `status` is not `ok`, or whose confidence is None, has confidence `-1` (never named).

- [ ] **Step 1: Write the failing tests** with hand-built photos:
  - `test_fold_is_stable_and_balanced` (1,000 ids split 40 to 60%)
  - `test_cutoff_for_coverage_with_ties` (confidences `[0.9, 0.9, 0.5, 0.1]`, coverage 0.6: cut-off 0.9, which names 2 of 4)
  - `test_cutoff_for_precision` (`[(0.9, True), (0.8, True), (0.7, False), (0.6, True)]`, precision 0.75: cut-off 0.6, since the four named photos have precision exactly 0.75)
  - `test_cross_fit_never_uses_own_fold` (a `choose` that records which ids it saw)
  - `test_second_opinion_rule` (four photos: pack confident and right, kept; pack unnamed with cloud above its cut-off and right, extra right; pack suggested-only with cloud below its cut-off, falls back to the pack; refusal, not named)
  - `test_no_box_photo_counts_as_unnamed` (Review Focus 1)
  - `test_cost_batch_discount` (1,000 in and 500 out at 4/20 per million: 0.014 list, 0.007 paid when batch)
  - `test_per_extra_right_is_none_without_gain`
  - `test_leakage_needs_thirty_each_side`
- [ ] **Step 2: Run** `python3.14 -I bench_measures_test.py`. Expected: FAIL.
- [ ] **Step 3: Implement** `bench_measures.py`. The pack's target coverage and precision are its held-out `named` coverage and `named_right / named` precision over the same photos.
- [ ] **Step 4: Run** `python3.14 -I bench_measures_test.py`. Expected: PASS.
- [ ] **Step 5: Commit** `git add bench_measures.py bench_measures_test.py && git commit -m "feat: benchmark measures with cross-fitted cut-offs"`

---

### Task 7: Report, history and the history page

**Files:**
- Create: `bench_report.py`, `bench_report_test.py`

**Interfaces:**
- Consumes: the dicts from `compare_both`, `breakdown`, `leakage`, `lists`
- Produces:
  - `HISTORY = "benchmarks/history.jsonl"`, `HISTORY_PAGE = "benchmarks/README.md"`
  - `testset_fingerprint(csv_path: str) -> str` (sha256 of the file's bytes)
  - `history_record(meta: dict, figures: dict) -> dict`, where `meta` has `date`, `config`, `pack_version`, `pack_setup`, `testset`, `photos_left_out`, `prompt_version`, `grading_version`, `prices` and `batch`, and `figures` is `compare_both`'s output reduced to headline values with their intervals
  - `series_key(record) -> tuple[str, int, int]` = `(testset, prompt_version, grading_version)`
  - `render_history(records: list[dict]) -> str`: one Markdown table per series (newest series first), rows by date: config, pack version, top-1 pack and cloud, second-opinion extra right, cost per photo (list) and per extra right
  - `render_report(meta, figures_both, breakdowns, leakage, lists) -> str` (the run's `report.md`)

- [ ] **Step 1: Write the failing tests**: `test_series_splits_on_prompt_change` (two records differing only in `prompt_version` render as two tables), `test_history_record_has_every_meta_field`, `test_report_lists_link_inaturalist_pages`, `test_report_states_photos_left_out` (Review Focus 5), `test_rendered_text_has_no_dashes` (no U+2014 or U+2013 in the output).
- [ ] **Step 2: Run** `python3.14 -I bench_report_test.py`. Expected: FAIL.
- [ ] **Step 3: Implement** `bench_report.py`.
- [ ] **Step 4: Run** `python3.14 -I bench_report_test.py`. Expected: PASS.
- [ ] **Step 5: Commit** `git add bench_report.py bench_report_test.py && git commit -m "feat: benchmark report and committed history"`

---

### Task 8: The `benchmark.py` command, prices, docs, retiring the trial

**Files:**
- Create: `benchmark.py`, `benchmark_test.py`, `benchmarks/prices.json`
- Modify: `README.md` (a "Cloud model benchmark" section)
- Delete: `llm_probe.py` (untracked; also remove `build/llm_probe/`)

**Interfaces:**
- Consumes: every module above
- Produces the commands:
  - `python -I benchmark.py fingerprint [--work W] [--force]`: writes `testdata/photo_hashes.csv` from `W/photos` for every test-set row; refuses to overwrite without `--force`
  - `python -I benchmark.py run --pack PACK --models CFG[,CFG...] [--work W] [--limit N] [--direct] [--max-usd X] [--yes]`
  - `python -I benchmark.py report --pack PACK --models CFG[,CFG...] [--work W] [--limit N]` (offline, from stored answers)
  - `W` defaults to `fetch_testset.DEFAULT_WORK`; `per_photo.json` and `results.json` are read from `W` itself, where `score.py` writes Core ML results. Do not import `score` (it loads the whole scoring stack); read the files directly.
- `benchmarks/prices.json`:

```json
{
  "checked": "2026-12-07",
  "models": {
    "claude-haiku-5-5": {"input": 0.10, "output": 0.50, "batch_discount": 0.5, "training_cutoff": null},
    "claude-sonnet-5-5": {"input": 2.00, "output": 10.00, "batch_discount": 0.5, "training_cutoff": null},
    "claude-opus-5-5": {"input": 4.00, "output": 20.00, "batch_discount": 0.5, "training_cutoff": null}
  }
}
```

  `training_cutoff` stays null until the maintainer fills it in; leakage is then reported as "cutoff not recorded".

`run` does, in order: read the manifest, `results.json` and `per_photo.json` and check the pack (Global Constraints); select `compared_rows`, then `trial_subset` if `--limit`; `check_photos` and drop problems; for each config, skip stored answers, collect any pending batches first, then estimate the cost of what is left (stored averages of tokens for that config if any, else 1,600 in and 800 out per photo), print it, stop if over `--max-usd`, ask `y` unless `--yes`; ask (direct when `--limit` or `--direct`, else batches, polling every 60 seconds and saving pending ids right after submitting); store answers; grade; `Grader.save()`; build `Photo`s; write `<ROOT>/report.md`; for runs without `--limit`, append the history record and rewrite `benchmarks/README.md`.

- [ ] **Step 1: Write the failing tests** with a `FakeProvider` registered in `bench_providers.PROVIDERS["fake"]` and a temp work folder holding a tiny manifest, `results.json`, `per_photo.json`, CSV, photos and hashes:
  - `test_run_refuses_mismatched_pack_version`
  - `test_run_refuses_missing_setup_key`
  - `test_limit_run_writes_report_but_not_history`
  - `test_rerun_makes_no_new_calls` (the fake counts calls)
  - `test_pending_batch_is_collected_not_resubmitted` (Review Focus 3: save a pending file first; the fake's `submit_batches` must not be called)
  - `test_changed_photo_is_never_sent` (Review Focus 5)
  - `test_max_usd_stops_before_any_call`
  - `test_api_error_is_not_stored` (Review Focus 2: the fake raises for one photo; that photo has no stored answer and the run reports it)
- [ ] **Step 2: Run** `python3.14 -I benchmark_test.py`. Expected: FAIL.
- [ ] **Step 3: Implement** `benchmark.py`, add `benchmarks/prices.json`, the README section (commands, prerequisites: `fetch_testset.py photos-from-csv`, then `score.py --pack PACK`, then `benchmark.py fingerprint`, credentials via `ANTHROPIC_API_KEY` or `ant auth login`, `pip install anthropic`), and delete `llm_probe.py`.
- [ ] **Step 4: Run** `python3.14 -I benchmark_test.py`. Expected: PASS. Then `python3.14 -I no_dashes.py` on every file this plan created or changed. Expected: exit 0.
- [ ] **Step 5: Commit** `git add -A benchmark.py benchmark_test.py benchmarks/prices.json README.md && git commit -m "feat: cloud model benchmark command"`

---

### Task 9: First real runs (maintainer present)

Operational, no code. Each paid step waits for the maintainer's `y`.

- [ ] **Step 1:** `python -I fetch_testset.py photos-from-csv`. Expected: `3576 of 3576 photos in ...`, or a count of photos that could not be fetched.
- [ ] **Step 2:** `SUBMERSION_APP=../submersion .venv/bin/python -I score.py --pack PACK` with the current published pack. Expected: `wrote .../results.json and report.md`, and `per_photo.json` entries carrying `top1_right`.
- [ ] **Step 3:** `python -I benchmark.py fingerprint`, then commit `testdata/photo_hashes.csv`.
- [ ] **Step 4:** Trial: `benchmark.py run --pack PACK --models claude:claude-haiku-5-5,claude:claude-sonnet-5-5,claude:claude-opus-5-5 --limit 60`. Expected: estimate under $3, report written, no history change.
- [ ] **Step 5:** Full run, same command without `--limit`, by batches. Expected: history record per config, `benchmarks/README.md` regenerated. Commit `benchmarks/` (history, page, GBIF cache).

---

## As built

Built in submersion-app/species-pack#7. Where it differs from the tasks above:

- `pack_photo_fields` also takes the photo's row, so `in_pack` comes from the label and a photo with no box can still be a species the pack carries.
- Cut-offs are chosen once on all compared photos (`cutoffs()`) and reused by every breakdown and by the in-pack view. The second opinion has its own cut-off, chosen only on the photos the pack is not confident about.
- The report and history show the coverage and precision each matched cut-off reached, the pack's own figures, and the whole second opinion.
- Each batch id is saved as soon as its batch exists; a full run with unanswered photos is kept out of the history and exits with status 1.
- An unreadable photo is left out as `unsupported`; a confidence outside 0 to 1 is stored as `invalid` and never counted.
