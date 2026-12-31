# Mediterranean Species Batch Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ship catalog version 4 with the red scorpionfish, Mediterranean
parrotfish and two-banded seabream, through a species generator that can be
run once per batch.

**Architecture:** The generator's pure logic (seed validation, batch file
paths, building the next catalog map with `retired` kept) moves into
`tool/src/species_tool_support.dart` with unit tests. The network script
becomes `tool/generate_catalog_species.dart <seed path>`, and batch files live
in `tool/data/species_batches/`. The three species then go through the normal
generator chain.

**Tech Stack:** Dart tools under `tool/`, flutter_test, iNaturalist and GBIF
(network, run by hand), Flutter gen-l10n.

**Spec:** `docs/design/specs/2026-12-04-mediterranean-species-batch-design.md`

## Global Constraints

- Catalog goes from version 3 to version 4; `retired` is written back unchanged.
- A seed id or scientific name already in the catalog is a hard error (StateError), never a skip.
- Ids: `sp_red_scorpionfish` (*Scorpaena scrofa*), `sp_mediterranean_parrotfish` (*Sparisoma cretense*), `sp_two_banded_seabream` (*Diplodus vulgaris*); all `category: fish`, `taxonomyClass: Actinopterygii`.
- Seed English names: Red Scorpionfish, Mediterranean Parrotfish, Two-banded Seabream.
- Descriptions: one sentence in each of the 12 `appLocales`, hand-written, no claim that the sting kills.
- No em-dashes anywhere; no emojis.

## Review Focus

1. A batch seed path that does not end in `_seed.json` gets a clear error, not files written to odd names (test in Task 1).
2. A catalog that has no `retired` key (an older asset) is written back without inventing one (test in Task 1).
3. An iNaturalist name that collides with another species in some locale (two "Papageifisch") is caught by `test/l10n/translation_meaning_fixes_test.dart` (run in Task 2).
4. A new id missing from the lookup switches or ARB files is caught by `species_lookup_coverage_test.dart` (run in Task 2).
5. A new species that GBIF cannot match leaves "Recorded nearby" without it; check the GBIF tool output names a key for all three (Task 2, Step 6).

---

### Task 1: Batch-aware species generator

**Files:**
- Modify: `tool/src/species_tool_support.dart`
- Test: `test/tool/species_tool_support_test.dart`
- Rename: `tool/generate_freshwater_species.dart` to `tool/generate_catalog_species.dart`
- Move (git mv): `tool/data/freshwater_species_{seed,name_overrides,localized}.json` to `tool/data/species_batches/freshwater_{seed,name_overrides,localized}.json`
- Modify: `tool/generate_species_arb_keys.dart`, `scripts/README.md`, `docs/developer/species-catalog.md`

**Interfaces:**
- Produces:
  - `class SpeciesBatchPaths { final String seed; final String overrides; final String localized; }`
  - `SpeciesBatchPaths speciesBatchPaths(String seedPath)`: `x/foo_seed.json` gives overrides `x/foo_name_overrides.json` and localized `x/foo_localized.json`; throws `ArgumentError` unless the basename ends in `_seed.json`. Use `package:path`.
  - `void validateSpeciesSeed(List<Map<String, dynamic>> seed, List<Map<String, dynamic>> catalogRows)`: the checks the script makes today (slug, duplicate in seed, id in catalog, scientific name in catalog, description in every `appLocales` entry), throwing `StateError`.
  - `Map<String, dynamic> nextCatalog(Map<String, dynamic> catalog, List<Map<String, dynamic>> added)`: `{'version': old + 1 (2 when absent, since the app reads a missing version as 1), 'retired': as given (key omitted when absent), 'species': [...old, ...added]}`, key order version, retired, species.

- [ ] **Step 1: Write the failing tests** in `test/tool/species_tool_support_test.dart`:
  - `speciesBatchPaths derives the overrides and localized files`: `speciesBatchPaths(p.join('a','med_seed.json'))` gives `p.join('a','med_name_overrides.json')` and `p.join('a','med_localized.json')`; `speciesBatchPaths('med.json')` throws `isArgumentError`.
  - `validateSpeciesSeed refuses an id or scientific name already in the catalog`: each case throws `isStateError`; a clean seed with all 12 descriptions passes.
  - `validateSpeciesSeed refuses a seed row missing a locale description`.
  - `nextCatalog bumps the version, keeps retired and appends rows`: input `{'version': 3, 'retired': {'sp_old': 'sp_new'}, 'species': [rowA]}` plus `[rowB]` gives version 4, the same retired map, species `[rowA, rowB]`, and `keys` in order `version, retired, species`.
  - `nextCatalog writes no retired key when the catalog had none`.
- [ ] **Step 2: Run** `flutter test test/tool/species_tool_support_test.dart`. Expected: FAIL, the new functions are undefined.
- [ ] **Step 3: Implement** the three functions and the class in `tool/src/species_tool_support.dart`.
- [ ] **Step 4: Run** the same test. Expected: PASS.
- [ ] **Step 5: Rewire the scripts.** `git mv` the generator and the three freshwater files. `generate_catalog_species.dart` takes the seed path as its one required argument (usage message and exit 64 without it), uses `speciesBatchPaths`, `validateSpeciesSeed` and `nextCatalog`, and keeps the iNaturalist loop as it is. `generate_species_arb_keys.dart` requires its localized-path argument (usage and exit 64 without it). Update both header comments.
- [ ] **Step 6: Docs.** `scripts/README.md` names `tool/generate_catalog_species.dart`. `docs/developer/species-catalog.md` "Adding species" describes a batch: write `tool/data/species_batches/<batch>_seed.json` (and overrides if needed), run `dart run tool/generate_catalog_species.dart <seed>`, then the ARB tool with `<batch>_localized.json`, gen-l10n, lookups, GBIF keys, then the tests. Fix its species count and version line to match the asset after Task 2.
- [ ] **Step 7: Check** `dart run tool/generate_catalog_species.dart tool/data/species_batches/freshwater_seed.json` fails fast with "already in the catalog" and leaves `git status` showing no asset change; `python3.14 scripts/checks/check_scripts_index.py` passes; `dart format .` and `flutter analyze` are clean.
- [ ] **Step 8: Commit** `refactor(marine-life): run the species generator once per seed batch`.

### Task 2: Catalog version 4 with the Mediterranean batch

**Files:**
- Create: `tool/data/species_batches/mediterranean_2026_12_seed.json` (and `_name_overrides.json` only if Step 4 needs it)
- Generated: `assets/data/species.json`, `tool/data/species_batches/mediterranean_2026_12_localized.json`, `lib/l10n/arb/app_*.arb`, `lib/l10n/arb/app_localizations*.dart`, `lib/features/marine_life/presentation/species_{name_lookup,description_lookup,ids,scientific_names}.dart`, `assets/data/species_gbif_keys.json`
- Test: `test/features/marine_life/data/species_catalog_asset_test.dart`

**Interfaces:**
- Consumes: `generate_catalog_species.dart <seed>` and `generate_species_arb_keys.dart <localized>` from Task 1.

- [ ] **Step 1: Write the failing test** `carries the Mediterranean species suggested by divers` in `species_catalog_asset_test.dart`: the asset's version is at least 4, and the rows for the three ids have the Global Constraints' scientific names, `fish` and `Actinopterygii`.
- [ ] **Step 2: Run** `flutter test test/features/marine_life/data/species_catalog_asset_test.dart`. Expected: FAIL, ids missing.
- [ ] **Step 3: Write the seed**, three rows with the ids, names and classes above and one-sentence descriptions in all 12 locales, matching the tone and length of existing rows (identification cues: the scorpionfish's mottled red body, head flaps and venomous spines; the parrotfish's sex-dependent colours, red and grey female with a yellow saddle; the seabream's two black bands at the nape and tail base).
- [ ] **Step 4: Run** `dart run tool/generate_catalog_species.dart tool/data/species_batches/mediterranean_2026_12_seed.json > <scratchpad>/gen.txt 2>&1`. Each line names a taxon id. Review the localized names per locale; add overrides for any missing or wrong name and rerun after `git checkout assets/data/species.json`.
- [ ] **Step 5: Run** the ARB tool with the batch's localized file, `flutter gen-l10n`, and `dart run tool/generate_species_lookups.dart`.
- [ ] **Step 6: Run** `dart run tool/generate_species_gbif_keys.dart`; confirm the three ids appear in `species_gbif_keys.json`.
- [ ] **Step 7: Run** `flutter test` on `species_catalog_asset_test.dart`, `species_lookup_coverage_test.dart`, `test/l10n/translation_meaning_fixes_test.dart`, `species_gbif_keys_asset_test.dart` and `test/tool/species_tool_support_test.dart`. Expected: PASS. Then `dart format .` and `flutter analyze`.
- [ ] **Step 8: Commit** `feat(marine-life): add three Mediterranean species to the catalog (v4)`.
