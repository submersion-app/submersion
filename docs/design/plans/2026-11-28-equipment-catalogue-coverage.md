# Equipment catalogue coverage (phase 2) Implementation Plan

> **For agentic workers:** Execute inline with superpowers:executing-plans (the maintainer's rule: implementation is native, in the session). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Four new spec facts in the app's attribute catalogue, and catalogue records for every gear type from the main makers, researched and cited in six batches.

**Architecture:** App: entries in `equipment_attribute_catalog.dart`, labels and helper texts, the attribute-key contract fixture regenerated. Catalogue repository: `schema/attribute-keys.json` updated, then one researched data PR per batch, each validated and spot-checked.

**Tech Stack:** Flutter (app); Python 3.14 standard library (catalogue tools); research passes over makers' own pages.

**Spec:** `docs/design/specs/2026-11-28-equipment-catalogue-coverage-design.md`. Issue #5145. Stacked on PR #5125's branch.

## Global Constraints

- No em-dashes; nothing written to the repository or GitHub names the AI tool.
- No schema change: attributes are rows; a new key is a catalogue entry plus labels.
- Every new string in all 12 ARB files; `flutter gen-l10n`.
- Units through the attribute dimensions: burn time `durationH`, depth `depthM`, weight `massKg`; mask volume is millilitres, no dimension.
- Catalogue sourcing rules from phase 1: maker's own page first, terms that forbid reuse are not used, values restated, every field cited, https only, ids permanent.
- Local test runs: only the test files written or changed, by path.

## Review Focus

1. A reused key reading wrong on a new type: `pocket_capacity_kg` labelled "Capacity" beside a BCD's lift capacity. Give it a helper text that reads right on both types.
2. A light already holding a custom field named "Burn time": the curated key must not collide with or hide it (custom and curated attributes are separate rows; a test pins that a custom field of the same name survives).
3. A regulator set and its first stage both offering ports: the same model sold as both is two records only when the maker sells both.
4. A batch where most of a maker's pages give no spec values: records with links only are fine; a record with neither links nor values is dropped.
5. Port counts typed as decimals: the field follows `o2_cell_count` (a plain number); the catalogue validator rejects non-integer port counts.

---

### Task 1: The four keys in the app

**Files:**
- Modify: `lib/features/equipment/domain/constants/equipment_attribute_catalog.dart`
- Modify: `lib/features/equipment/presentation/utils/equipment_attribute_l10n.dart`
- Modify: all 12 `lib/l10n/arb/app_*.arb`
- Regenerate: `test/fixtures/equipment_catalogue/attribute-keys.json` (`UPDATE_EQUIPMENT_CATALOGUE_KEYS=1`)
- Test: `test/features/equipment/data/catalogue/equipment_catalogue_contract_test.dart`, `test/features/equipment/domain/constants/equipment_attribute_catalog_phase2_test.dart`

- [ ] **Step 1: Failing tests:** `a light may be offered burn time and depth rating`; `a first stage and a regulator set may be offered sealing and port counts`; `a BCD may be offered its integrated weight capacity`; `a mask may be offered its internal volume`; `every new key has a label and the reused ones a helper that reads right on each type`; `burn time shows in hours and depth in the diver's unit` (through `formatAttributeValue`); `a custom field named like a new key stays the diver's`.
- [ ] **Step 2:** Add `light: [_lumens, _beamType, _burnTime, _depthRating]` (share a `_burnTime` def with the DPV entry), `regulator` and `firstStage` gain `environmentally_sealed` (flag), `lp_ports`, `hp_ports` (number), `bcd` gains `pocket_capacity_kg` (`massKg`), `mask` gains `internal_volume_ml` (number). Labels `attrLabel_environmentally_sealed` "Environmentally sealed", `attrLabel_lp_ports` "LP ports", `attrLabel_hp_ports` "HP ports", `attrLabel_internal_volume_ml` "Internal volume (mL)"; helpers `attrHelper_burn_time_h` "At full power, as the maker states it", `attrHelper_pocket_capacity_kg` "The weight its pockets hold".
- [ ] **Step 3:** Regenerate the fixture; tests pass; `flutter analyze`; commit `feat(equipment): spec fields for lights, first stages, BCDs and masks`.

### Task 2: Catalogue repository contract

- [ ] Copy the fixture to `schema/attribute-keys.json`; add a validator rule and test that `lp_ports` and `hp_ports` are whole numbers; PR `Attribute keys for phase 2`, merge on green.

### Task 3: Data batches A to F

For each batch (A regulators and instruments; B BCDs, wings, plates and harnesses; C suits and exposure gear; D fins, masks and snorkels; E lights and underwater camera gear; F rebreathers, DPVs, transmitters, SMBs, reels and tanks):

- [ ] Research per maker (the spec's maker list): product, manual and support links and the type's curated values, each read on the maker's page, quoted, nothing inferred.
- [ ] Assemble into `data/<maker>.json` with sources naming every field; `python3.14 -m ecat.validate` passes; `python3.14 tests/run_tests.py` passes.
- [ ] Spot-check about one record in ten against its pages with a fresh pass; any wrong value means that maker's records are re-checked in full.
- [ ] PR per batch listing makers covered and dropped; merge on green; the release publishes.

### Task 4: App PR

- [ ] Take the latest catalogue release with the intake script; after screenshots of the new fields in the editor, on the gear page, and a review sheet offering them; push; PR from the template with `Closes #5145`; tracker; bind; two review rounds; Copilot; Auto-fix.
