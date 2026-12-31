# Localized names for pack species Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline in one session. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Species created from species pack suggestions get a name in the
app's language when the pack has one, and existing pack species still named
in English are renamed once.

**Architecture:** The pack pipeline writes a `names.json` (GBIF key to
locale to name) beside the unchanged candidate files, and republishes the
live pack version's manifest with it. The app adopts that manifest by
downloading only `names.json`, reads it into a `PackNames` value, and uses it
wherever a candidate's name is shown or stored, plus a launch-time rename
pass and a once-a-day background manifest check.

**Tech Stack:** Python 3.14 (species-pack pipeline, `unittest`), Flutter /
Dart with Riverpod and Drift (app).

**Spec:** `docs/design/specs/2026-12-06-pack-species-localized-names-design.md`

## Global Constraints

- App locales: `ar, de, en, es, fr, he, hu, it, ja, nl, pt, zh`; `names.json`
  never carries `en`.
- `candidates.json`, `text_embeddings.f16`, `regions.bin` stay byte for byte;
  `names.json` is never added to `CONTENT_FILES`.
- The pack version stays `2026.11.20.0513`; no new pack version.
- `names.json` is a manifest `files` entry with engine `all`.
- Fallback order for a name: names file entry for the language, then
  `candidate.commonName` (English, else scientific name).
- The rename only goes from the exact English pack name to a localized name,
  for `isBuiltIn == false` species.
- Background check: only with a pack installed, at most once per 24 hours,
  never downloads a new pack version.
- Publishing a pack release is outward-facing: wait for the maintainer's
  explicit go.
- No em-dashes anywhere; no AI attribution in commits, PRs or files.
- App: run only the test files you changed, by path; `dart format .` and
  `flutter analyze` before each commit.

## Review Focus

1. A names file missing, empty, or malformed (truncated download, a manual
   edit): the pack must still load and name crops, with English names.
2. A diver who renamed a pack species to their own text, including a rename
   that differs only in case: the rename pass must not touch it.
3. Two custom species with the same scientific name (one renamed, one not):
   only the unrenamed one changes.
4. An installed pack whose republished manifest drops `names.json` again:
   the local file goes and names fall back to English, nothing crashes.
5. The app language set to `system` with an unsupported system language:
   English names, no lookup of a nonexistent locale key.

Each has a test in the task that owns the code (Tasks 4, 6, 9, 10).

---

## Part A: species-pack (repo `submersion-app/species-pack`)

Work in a new worktree of that repo, never its main checkout:

```bash
git -C /Users/ericgriffin/repos/submersion-app/species-pack worktree add ../species-pack-wt-5448 -b feat-5448-localized-names origin/main
```

Its PR references `submersion-app/submersion#5448` and lands before the
republish.

### Task 1: Name selection rule

**Files:**
- Create: `names.py`
- Test: `names_test.py`

**Interfaces:**
- Produces:
  - `LOCALES: dict[str, tuple[tuple[str, ...], tuple[str, ...]]]`: app
    locale to (GBIF ISO 639-3 codes, iNaturalist locale codes in preference
    order), e.g. `"zh": (("zho",), ("zh-CN", "zh"))`, `"de": (("deu",), ("de",))`.
  - `normalise(name: str) -> str` (first entry of a comma list, stripped,
    first letter upper-cased; empty string when nothing is left).
  - `pick_name(gbif: list[dict], inat_preferred: str | None) -> str | None`:
    `gbif` holds GBIF vernacular entries already filtered to one locale
    (`{"vernacularName", "source"}`).
  - `names_for(candidate: dict, gbif_results: list[dict], inat_names: list[dict]) -> dict[str, str]`:
    one candidate's `{locale: name}` without `en`, dropping a name equal
    (case ignored) to the candidate's `commonName` or `scientificName`.

- [ ] **Step 1: Write the failing tests** in `names_test.py`:
  - `test_inat_preferred_wins_when_gbif_lists_it`: gbif
    `[{"vernacularName": "Glasgrundel", "source": "A"}, {"vernacularName": "Riffgrundel", "source": "B"}, {"vernacularName": "Riffgrundel", "source": "C"}]`,
    inat `"glasgrundel"` gives `"Glasgrundel"`.
  - `test_most_datasets_win_without_inat_match`: same gbif, inat `"Other"`
    gives `"Riffgrundel"`.
  - `test_same_dataset_twice_counts_once`: `Glassgrundel` from sources A and
    A, `Glasgrundel` from B and C gives `"Glasgrundel"`.
  - `test_tie_goes_to_worms_then_col`: one name from a source containing
    `"World Register of Marine Species"`, one from `"Catalogue of Life"`;
    WoRMS wins; with only CoL and `"EUNIS"`, CoL wins; with two other
    sources, the alphabetically first name wins.
  - `test_inat_alone_when_gbif_has_none`: gbif `[]`, inat `"Glasgrundel"`
    gives `"Glasgrundel"`; both empty gives `None`.
  - `test_normalise`: `"glass goby, clear goby"` gives `"Glass goby"`;
    `"  "` gives `""`.
  - `test_names_for_drops_english_and_scientific_duplicates`: a German name
    equal to `commonName` ignoring case, and a French name equal to
    `scientificName`, are both absent; `en` never appears.
  - `test_names_for_maps_zho_and_prefers_zh_cn`: iNat names with `zh-TW` and
    `zh-CN` entries pick the `zh-CN` one.
- [ ] **Step 2: Run** `python3.14 -m unittest names_test -v`. Expected: FAIL (no module `names`).
- [ ] **Step 3: Implement** the four functions in `names.py`. Ranking key for
  GBIF names after normalising: (number of distinct `source` values
  descending, source priority ascending where WoRMS = 0, Catalogue of Life
  = 1, other = 2 taken as the best of its sources, name ascending).
  iNaturalist entries are `{"name", "locale", "is_valid", "position"}`; the
  preferred one for a locale is the valid entry with the lowest `position`
  for the first locale code in the preference order that has one.
- [ ] **Step 4: Run** the tests again. Expected: PASS.
- [ ] **Step 5: Commit** `feat: pick one common name per app language`.

### Task 2: Fetching names and the pack build

**Files:**
- Modify: `names.py` (fetchers), `build_pack.py` (write `names.json`, list
  it, credits)
- Test: `names_test.py`, `build_pack_test.py`

**Interfaces:**
- Consumes: Task 1's `names_for`, `candidates._get_json(url, cache_path)`.
- Produces:
  - `fetch_gbif_vernacular(key: int, work: str) -> list[dict]` (cached at
    `<work>/vernacular/<key>.json`, the path `fetch_species` already uses).
  - `fetch_inat_names(scientific_name: str, work: str) -> list[dict]`:
    `GET https://api.inaturalist.org/v1/taxa?q=<name>&rank=species&all_names=true&per_page=10`,
    cached at `<work>/inat/<sha1 of name>.json`, returns the `names` of the
    result whose `name` equals the scientific name exactly (case ignored),
    else `[]`. At most one uncached request per second.
  - `build_names(rows: list[dict], work: str) -> dict[str, dict[str, str]]`:
    for each row without `catalogId`, `str(gbifKey)` to `names_for(...)`,
    omitting empty results.
  - `write_names(path: str, names: dict) -> None`: `json.dump(names, fh, ensure_ascii=False, sort_keys=True, separators=(",", ":"))`.
  - `build_pack.NAMES_CREDITS`: two credit entries (`name`, `licence`,
    `text`): GBIF vernacular names ("each name keeps the licence of the
    checklist it comes from") and iNaturalist common names. Check
    iNaturalist's current terms for taxon names and state that licence in
    the credit; if it is non-commercial, note it for the maintainer when
    asking to publish.

- [ ] **Step 1: Write failing tests:**
  `test_build_names_skips_catalogue_rows_and_empty_entries` (stub fetchers
  via `unittest.mock.patch`), `test_write_names_is_stable` (writing the same
  dict twice gives identical bytes, keys sorted), and in `build_pack_test.py`
  `test_credits_include_name_sources` (`credits_for(...)` ends with
  `NAMES_CREDITS`).
- [ ] **Step 2: Run** `python3.14 -m unittest names_test build_pack_test -v`. Expected: FAIL.
- [ ] **Step 3: Implement** the fetchers and `build_names`; in `build_pack.main`
  after step 3 (candidates) write `names.json` beside `candidates.json`, add
  `mf.file_entry(names_path, "all")` to `files`, and append
  `NAMES_CREDITS` in `credits_for`.
- [ ] **Step 4: Run** the tests. Expected: PASS. Also
  `python3.14 -m unittest manifest_test contract_test -v` to confirm the
  measured bars logic is untouched. Expected: PASS.
- [ ] **Step 5: Commit** `feat: write localized names with every pack`.

### Task 3: Republishing the live pack with names

**Files:**
- Create: `add_names.py`
- Modify: `manifest.py` (`add_names(published, names_entry, credits) -> dict`)
- Test: `manifest_test.py`

**Interfaces:**
- Produces: `manifest.add_names(published: dict, names_entry: dict, credits: list[dict]) -> dict`:
  a copy of `published` with any existing `names.json` entry replaced by
  `names_entry` and the credits not already present appended. Raises
  `ValueError` if `names_entry["name"] != "names.json"` or its engine is not
  `"all"`. Nothing else changes.
- CLI: `python3.14 add_names.py --manifest published.json --candidates candidates.json --work <dir> --out <dir>`
  writes `<out>/names.json` and `<out>/manifest.json`.

- [ ] **Step 1: Write failing tests:** `test_add_names_changes_only_files_and_credits`
  (every key but `files` and `credits` equal; pack version equal),
  `test_add_names_replaces_an_earlier_names_entry`,
  `test_add_names_refuses_another_file`.
- [ ] **Step 2: Run** `python3.14 -m unittest manifest_test -v`. Expected: FAIL.
- [ ] **Step 3: Implement** `manifest.add_names` and `add_names.py` (reads the
  candidates, `names.build_names`, `names.write_names`, `mf.file_entry`,
  `manifest.add_names`, writes both files).
- [ ] **Step 4: Run** the tests. Expected: PASS.
- [ ] **Step 5: Commit** `feat: add localized names to a published pack`, push,
  open the species-pack PR (body: what, why, `Refs submersion-app/submersion#5448`).
- [ ] **Step 6: Generate** the live pack's names in the background
  (download the published `manifest.json` and `candidates.json` of
  `2026.11.20.0513` into the scratchpad first, then run `add_names.py`; about
  8,500 iNaturalist requests at one per second). Record per-locale coverage
  and the file size. Do not publish: ask the maintainer, quoting the iNat
  licence, and only then upload `names.json` and the new `manifest.json` to
  release `2026.11.20.0513` and compare digests.

## Part B: app (this worktree)

### Task 4: PackNames and the localized candidate name

**Files:**
- Create: `lib/features/species_id/domain/entities/pack_names.dart`
- Test: `test/features/species_id/domain/pack_names_test.dart`

**Interfaces:**
- Produces:
  - `class PackNames extends Equatable` with `const PackNames(Map<int, Map<String, String>> byKey)`,
    `static const PackNames empty`, `String? nameFor(int gbifKey, String languageCode)`.
  - `PackNames parsePackNames(String source)`: throws `PackManifestException(PackManifestFailure.malformed, ...)`
    for non-JSON, a non-object root, a non-integer key, or a non-object
    entry; skips individual non-string or empty names.
  - `String localizedCandidateName(PackCandidate candidate, PackNames names, String languageCode)`:
    `names.nameFor(candidate.gbifKey, languageCode) ?? candidate.commonName`.
    `languageCode` is a language code such as `de`; `AppLocalizations.localeName`
    (`de`, `zh`) is passed straight in.

- [ ] **Step 1: Write failing tests:** parse a fixture
  `{"2347127": {"de": "Glasgrundel", "fr": "Gobie"}}` and read `de`;
  `nameFor` for an absent key or language is null;
  `localizedCandidateName` falls back to `commonName` for `en` and for a
  missing key; malformed inputs (`"[]"`, `"{"`, `{"x": {}}`) throw
  `PackManifestException`; an entry `{"de": 3, "fr": ""}` yields no names.
- [ ] **Step 2: Run** `flutter test test/features/species_id/domain/pack_names_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** again. Expected: PASS.
- [ ] **Step 5: Commit** `feat(species-id): read localized pack names`.

### Task 5: Manifest knows the names file

**Files:**
- Modify: `lib/features/species_id/domain/entities/species_pack_manifest.dart`
- Test: `test/features/species_id/domain/species_pack_manifest_test.dart`

**Interfaces:**
- Produces: `static const String namesFile = 'names.json';`,
  `PackFile? get namesEntry` (the `all` engine entry named `namesFile`), and
  `adoptableFrom` that also ignores the names file in `_withoutAdoptable`
  (the engine's files minus `namesFile`).

- [ ] **Step 1: Write failing tests:** a published manifest equal to the
  installed one plus a `names.json` entry is adoptable; one that only changes
  the names digest is adoptable; one that drops it is adoptable; one that
  also changes `candidates.json` is not; a manifest without names has
  `namesEntry == null`.
- [ ] **Step 2: Run** `flutter test test/features/species_id/domain/species_pack_manifest_test.dart`. Expected: FAIL on the new tests.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run.** Expected: PASS.
- [ ] **Step 5: Commit** `feat(species-id): a republished manifest may add pack names`.

### Task 6: Store reads names and adopts them

**Files:**
- Modify: `lib/features/species_id/data/pack/species_pack_store.dart`
- Test: `test/features/species_id/data/species_pack_store_test.dart`

**Interfaces:**
- Consumes: Task 4 `parsePackNames`, Task 5 `namesFile`.
- Produces:
  - `Future<PackNames> readNames(InstalledPack pack)`: `PackNames.empty` when
    the file is absent or malformed (logged), never throws.
  - `Future<List<PackCandidate>> readCandidates(InstalledPack pack)`.
  - `adoptManifest(InstalledPack pack, SpeciesPackManifest manifest, {File? names})`:
    when `names` is given, renames it to `<pack dir>/names.json` before the
    manifest is written; when `manifest.namesEntry == null`, deletes
    `<pack dir>/names.json` after the manifest is written.
  - `String namesDownloadPath(InstalledPack pack)`: `<pack dir>/names.json.download`.

- [ ] **Step 1: Write failing tests:** `readNames` with a valid file, no file,
  and `"{"` (empty, no throw); `adoptManifest` with `names` moves the file in
  and writes the manifest; with a manifest lacking names deletes an existing
  `names.json`; `install` keeps `names.json` from staging.
- [ ] **Step 2: Run** `flutter test test/features/species_id/data/species_pack_store_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement.** `load` is unchanged: names are read separately.
- [ ] **Step 4: Run.** Expected: PASS.
- [ ] **Step 5: Commit** `feat(species-id): keep pack names beside the pack`.

### Task 7: Adoption downloads names, and the names provider

**Files:**
- Modify: `lib/features/species_id/presentation/providers/species_pack_controller.dart`,
  `lib/features/species_id/presentation/providers/species_id_providers.dart`
- Test: `test/features/species_id/presentation/species_pack_controller_test.dart`,
  `test/features/species_id/presentation/species_id_providers_test.dart`

**Interfaces:**
- Consumes: Task 5, Task 6.
- Produces:
  - `final packNamesProvider = FutureProvider<PackNames>`: the installed
    pack's `readNames`, `PackNames.empty` without a pack. Watches
    `installedSpeciesPackProvider`.
  - `PackNames packNamesNow(WidgetRef ref)` and `PackNames packNamesFrom(Ref ref)`:
    `ref.watch(packNamesProvider).value ?? PackNames.empty` (widget and
    provider variants).
  - In `_refresh`, when adoptable and `published.namesEntry` differs from the
    installed one and is not null, download it with
    `speciesPackDownloaderProvider` to `store.namesDownloadPath(installed)`
    (verified by the downloader), then `adoptManifest(..., names: file)`. A
    download failure logs and skips adoption (retried next check).

- [ ] **Step 1: Write failing tests** (with the file's existing fakes):
  adopting a manifest that adds names downloads only `names.json` (the
  fake downloader records one file) and `packNamesProvider` then returns its
  names; a failed names download leaves the old manifest installed;
  `packNamesProvider` is empty without a pack.
- [ ] **Step 2: Run** both test files. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run.** Expected: PASS.
- [ ] **Step 5: Commit** `feat(species-id): download pack names without the pack`.

### Task 8: Every candidate name on screen

**Files:**
- Modify: `lib/features/species_id/presentation/widgets/suggested_species_section.dart`
  (`candidateDisplayName`), and its callers:
  `identification_labels.dart:161,297`, `species_crop_sheet.dart:107`,
  `species_review_row.dart:22`, `suggested_species_section.dart:223,356`,
  `lib/features/media/presentation/camera/live_label_overlay.dart:49`,
  `lib/features/media/presentation/export/overlay_timeline_builder.dart:390`
  (`exportPillName` gains a `PackNames names` parameter, passed by its
  callers), `lib/features/media/presentation/widgets/media_species_chips_row.dart:210,212`.
- Test: `test/features/species_id/presentation/widgets/suggested_species_section_test.dart` (create if absent).

**Interfaces:**
- Consumes: Task 4 `localizedCandidateName`, Task 7 `packNamesNow`.
- Produces: `String candidateDisplayName(AppLocalizations l10n, PackCandidate candidate, PackNames names)`:
  catalogue candidates as today; others
  `localizedCandidateName(candidate, names, l10n.localeName)`.

- [ ] **Step 1: Write failing tests:** with German l10n, a non-catalogue
  candidate with a German name shows it; without one shows `commonName`; a
  catalogue candidate still shows the ARB name; English l10n shows
  `commonName`. One widget test pumps the suggestion section with
  `packNamesProvider` overridden and finds the German name.
- [ ] **Step 2: Run** the test file. Expected: FAIL.
- [ ] **Step 3: Implement** the signature change and update every caller
  (`flutter analyze` lists any missed one).
- [ ] **Step 4: Run** the new test plus each touched widget's existing test
  file by path. Expected: PASS.
- [ ] **Step 5: Commit** `feat(species-id): show suggestions in the app's language`.

The review page's sort (`species_review_rules.dart` `_name`) orders by
stored English names for catalogue species too; it stays as is (changing it
for candidates alone would not make the order right).

### Task 9: Accepting a suggestion stores the localized name

**Files:**
- Modify: `lib/features/species_id/data/services/suggestion_acceptor.dart`,
  `lib/features/species_id/presentation/providers/species_id_providers.dart:595`,
  `lib/features/species_id/presentation/scratch/scratch_scope.dart:78`
- Test: `test/features/species_id/data/suggestion_acceptor_test.dart`

**Interfaces:**
- Produces: `SuggestionAcceptor({required SpeciesRepository species, String Function(PackCandidate)? nameFor})`,
  default `(c) => c.commonName`; `createSpecies(commonName: _nameFor(candidate), ...)`.
  Providers pass `(c) => localizedCandidateName(c, packNamesFrom(ref), l10nForLocaleTag(ref.read(localeProvider)).localeName)`,
  reading at call time.

- [ ] **Step 1: Write failing tests:** a `nameFor` returning `"Glasgrundel"`
  creates the species under that name; an existing species found by
  scientific name is returned unchanged (not renamed); default keeps
  `commonName`; with `localeProvider` `system` and an unsupported platform
  language the provider-built acceptor stores `commonName` (Review Focus 5).
- [ ] **Step 2: Run** the test file. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run.** Expected: PASS.
- [ ] **Step 5: Commit** `feat(species-id): name new species in the app's language`.

### Task 10: One-time rename of existing pack species

**Files:**
- Create: `lib/features/species_id/data/services/pack_species_renamer.dart`
- Modify: `lib/features/species_id/presentation/providers/species_id_providers.dart`
  (`renamePackSpeciesAtLaunch`, called in `runIdentificationLaunchSteps`
  after the pack check of Task 11, and from the controller after an adoption
  that brought names)
- Test: `test/features/species_id/data/pack_species_renamer_test.dart`

**Interfaces:**
- Consumes: Task 6 `readNames`, `readCandidates`; `SpeciesRepository.getAllSpecies`, `updateSpecies`.
- Produces: `class PackSpeciesRenamer { PackSpeciesRenamer({required SpeciesRepository species}); Future<int> rename({required List<PackCandidate> candidates, required PackNames names, required String languageCode}); }`
  returning how many species it renamed. Matches by scientific name trimmed
  and lower-cased against candidates without `catalogId`; requires
  `species.commonName == candidate.commonName` exactly and a name for the
  language; renames with `species.copyWith(commonName: ...)`.
  `renamePackSpeciesAtLaunch(ProviderContainer)` never throws and does
  nothing without a pack, without names, or for `en`.

- [ ] **Step 1: Write failing tests** (in-memory database as the existing
  repository tests set it up): renames an unrenamed pack species; leaves one
  renamed to other text; leaves one whose name differs only in case; with two
  species of one scientific name renames only the unrenamed; leaves built-in
  species; does nothing for a language without a name; a second run renames
  nothing.
- [ ] **Step 2: Run** the test file. Expected: FAIL.
- [ ] **Step 3: Implement** the service and launch step.
- [ ] **Step 4: Run.** Expected: PASS.
- [ ] **Step 5: Commit** `feat(species-id): rename pack species still named in English`.

### Task 11: Once-a-day background pack check

**Files:**
- Modify: `lib/features/species_id/presentation/providers/species_pack_controller.dart`
  (`Future<void> checkInBackground({DateTime Function() now = DateTime.now})`),
  `lib/features/settings/presentation/providers/settings_providers.dart`
  (`SettingsKeys.speciesPackLastCheck = 'species_pack_last_check'`),
  `species_id_providers.dart` (`checkSpeciesPackAtLaunch(ProviderContainer)`
  first in the pack-related launch steps)
- Test: `test/features/species_id/presentation/species_pack_controller_test.dart`

**Interfaces:**
- Produces: `checkInBackground` returns at once when no pack is installed,
  when busy, or when the stored last check is under 24 hours ago; otherwise
  calls `refresh()` and stores `now()` only when the published manifest was
  fetched. Never throws. The rename of Task 10 runs after it.

- [ ] **Step 1: Write failing tests:** no pack, no fetch; last check 23 h
  ago, no fetch; 25 h ago, fetch and adoption of a names-only manifest; a
  failed fetch stores nothing; a newer pack version is reported as an update
  but nothing is downloaded.
- [ ] **Step 2: Run** the test file. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run.** Expected: PASS.
- [ ] **Step 5: Commit** `feat(species-id): check the pack once a day in the background`.

### Task 12: Finish

- [ ] `dart format .`, `flutter analyze` (whole repo), `flutter test
  test/architecture/` is left to the pre-push hook (new `lib/` files).
- [ ] Copy the generated `names.json` stats into the PR description
  (coverage per locale from Task 3 Step 6).
- [ ] After screenshots (headless widget golden of the German species list
  and suggestion section, the same setup as the before shots).
