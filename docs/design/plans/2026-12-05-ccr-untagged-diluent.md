# CCR roles for computers that tag no diluent: implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** On a CCR dive whose computer tags no gas as diluent, infer the diluent so the #1752 bailout ranking stops labelling it Bailout; and make the McLean Extreme parser tag its own diluent.

**Architecture:** A private helper in a new part file of `parsed_tank_resolver.dart` picks the inferred diluent gas index; the resolver's entry points swap in a gas-mix list where that gas carries `usage == 2`, so every downstream reader treats it as a real tag. A CCR dive left with no diluent at all keeps the open-circuit threshold instead of the ranking. The fork's McLean parser records, per gas, whether a sample breathed it on the loop.

**Tech Stack:** Dart/Flutter, pigeon `ParsedDive`/`GasMix`, C (libdivecomputer fork), CMake/ctest.

**Spec:** `docs/design/specs/2026-12-05-ccr-untagged-diluent-design.md`

## Global Constraints

- Dives from parsers that tag a diluent (`usage == 2` on any gas mix) resolve exactly as before.
- SCR, OC and gauge dives are untouched.
- No migration, no backfill: existing dives change only on re-parse.
- `parsed_tank_resolver.dart` stays under 800 lines (the new logic goes in the part file).
- No em-dashes anywhere; no tool attribution in commits, the fork PR, or the PR.

## Review Focus

- The first breathed gas carries another tag (oxygen 1, sidemount 3): no inference, never overwrite a tag. Test in Task 1.
- A sample carries an out-of-range gas index before the first real one: `breathedGasSequence` already skips it, so the first valid gas wins. Test in Task 1.
- `sensorlessTankRole` (universal import) and `resolveParsedTanks` give the inferred diluent the same role. Test in Task 1.
- An untagged transmitter tank holding the inferred diluent is Diluent; a tagged tank keeps its own role. Test in Task 1.
- McLean: a gas breathed on the loop for one sample and open circuit after is still diluent; a gas only breathed open circuit is not. Test in Task 2.

---

### Task 1: Inferred diluent in the resolver

**Files:**
- Create: `lib/features/dive_computer/data/services/parsed_tank_resolver_ccr_diluent.dart` (`part of 'parsed_tank_resolver.dart';`)
- Modify: `lib/features/dive_computer/data/services/parsed_tank_resolver.dart` (add `part`; `sensorlessTankRole` at :131; `_resolveCylinders` at :148-321; `_inferSensorlessRoles` at :415-477; `_unusedOcGasTest` at :486)
- Create test: `test/features/dive_computer/data/services/parsed_tank_resolver_untagged_ccr_test.dart`
- Modify test: `test/features/dive_computer/data/services/parsed_tank_resolver_test.dart:537-604` (the four #1752 ranking tests)

**Interfaces:**
- Produces (private, in the part file):
  - `int? _inferredDiluentGasIndex(pigeon.ParsedDive parsed)`: null unless `parsed.diveMode == 'ccr'`, `parsed.gasMixes` is non-empty and no gas mix has `usage == 2`. Then: the `gasIndex` of the first entry of `breathedGasSequence(parsed)`, or `0` when that sequence is empty and there is exactly one gas mix, else null. Returns null when the chosen gas has any non-null usage other than 0 (it is tagged as something else).
  - `List<pigeon.GasMix> _gasMixesWithInferredDiluent(pigeon.ParsedDive parsed, int? inferred)`: `parsed.gasMixes` itself when `inferred` is null; otherwise a new list where position `inferred` is a new `pigeon.GasMix(index:, o2Percent:, hePercent:, usage: 2)` copied from the original. Never mutates the original.
- Changes:
  - `_resolveCylinders`: compute `inferred` once, use `_gasMixesWithInferredDiluent` as `gasMixes` throughout (including `_breathedDiluentIndex`, `_resolveTankGasIndex`, `_inferSensorlessRoles`). In the tank loop, when `tank.usage` is null or 0 and `gasIndex == inferred`, the role is `TankRole.diluent.name`.
  - `_unusedOcGasTest(parsed, gasMixes)`: takes the effective list, so its "any diluent tagged" guard sees the inferred one.
  - `sensorlessTankRole`: passes the effective list.
  - `_inferSensorlessRoles`: on `ccr`, when no gas in `gasMixes` has `usage == 2`, untagged gases take `_inferRole(null, o2)` (the threshold) instead of the ranking. Update its doc comment.

- [ ] **Step 1: Write the failing tests** in the new test file (own `makeParsedDive` and `sample` builders, copied from `parsed_tank_resolver_test.dart:625-660`). Gases unless stated: `0` 10/50 diluent, `1` 18/45, `2` 50/0, all untagged, `diveMode: 'ccr'`.
  - `'untagged CCR: the first breathed gas is the diluent, the rest are ranked'`: samples gas 0 at t=0, gas 1 at t=1200. Expect roles `diluent`, `bailout`, `deco`; `resolveDiluentGas(tanks)` is `(o2: 10.0, he: 50.0)`.
  - `'untagged CCR: the diluent is the first gas breathed, not the first listed'`: same gases, samples start on gas 1. Expect gas 1 `diluent`, gas 0 `bailout`, gas 2 `deco`.
  - `'untagged CCR: an out-of-range sample gas index is skipped'`: first sample gasMixIndex 4294967295, then gas 0. Expect gas 0 `diluent`.
  - `'untagged CCR with one gas and no sample gas: that gas is the diluent'`: one gas 21/0, no samples. Expect `diluent`.
  - `'untagged CCR with several gases and no sample gas: open-circuit threshold, no Bailout'`: the three gases, no samples. Expect `backGas`, `backGas`, `deco`.
  - `'a first breathed gas tagged sidemount is not made the diluent'`: gas 0 `usage: 3`, starts on gas 0. Expect gas 0 `backGas`, and no tank `diluent`.
  - `'a tagged diluent elsewhere wins: no inference'`: gas 2 changed to 21/0 `usage: 2`, starts on gas 0. Expect gas 2 `diluent`, gas 0 `bailout`, gas 1 `stage`.
  - `'an untagged transmitter holding the inferred diluent is Diluent'`: one `TankInfo(index: 0, gasMixIndex: 0, startPressureBar: 200, endPressureBar: 150, transmitterSerial: 77)` with no usage; samples on gas 0 tank 0. Expect tank 0 role `diluent`.
  - `'sensorlessTankRole agrees with resolveParsedTanks'`: for each gas index of the first test, `sensorlessTankRole(parsed, i).name` equals that gas's role from `resolveParsedTanks`.
  - `'OC and SCR untagged dives are unchanged'`: same gases and samples, `diveMode: 'oc'` and `'scr'`. Expect `backGas`, `backGas`, `deco`.

- [ ] **Step 2: Run and see them fail**
  Run: `flutter test test/features/dive_computer/data/services/parsed_tank_resolver_untagged_ccr_test.dart`
  Expected: the inference tests FAIL (diluent reported as `bailout`); OC/SCR and tagged-diluent tests pass.

- [ ] **Step 3: Implement** the part file and the resolver changes above.

- [ ] **Step 4: Update the four #1752 ranking tests** (`parsed_tank_resolver_test.dart:537-604`): each gains a tagged diluent `pigeon.GasMix(index: N, o2Percent: 21.0, hePercent: 0.0, usage: 2)` appended at the next index, so they keep testing the ranking (which now needs a known diluent). Their existing expectations stay as they are; the "every tank is bailout" assertions become "every non-diluent tank is bailout".

- [ ] **Step 5: Run the resolver tests and the files that build untagged CCR dives**
  Run: `flutter test test/features/dive_computer/data/services/parsed_tank_resolver_untagged_ccr_test.dart test/features/dive_computer/data/services/parsed_tank_resolver_test.dart test/features/dive_computer/data/services/parsed_tank_resolver_ccr_transmitters_test.dart test/features/dive_computer/data/services/parsed_tank_resolver_pressure_drop_test.dart test/features/dive_computer/data/services/parsed_tank_resolver_mix_recorded_test.dart test/features/dive_computer/data/services/parsed_tank_resolver_unused_gas_test.dart test/features/dive_computer/data/services/parsed_dive_mapper_test.dart test/features/dive_computer/data/services/reparse_service_test.dart test/features/dive_computer/data/services/reparse_service_unused_gas_test.dart test/features/universal_import/data/services/parsed_dive_profile_mapper_test.dart test/features/dive_log/data/services/ccr_backup_computer_gas_test.dart`
  Expected: PASS. Any other test whose expectation changes encoded the old untagged behaviour: give it a tagged diluent the same way as Step 4 if it tests the ranking, or update the expectation if it tests the untagged case, and list each in the PR.

- [ ] **Step 6: `dart format .`, `flutter analyze`, commit**
  `feat(dive-computer): infer the diluent on CCR dives whose computer tags none`

### Task 2: McLean Extreme tags its diluent (fork patch 0013)

**Files:**
- Modify (fork, `packages/libdivecomputer_plugin/third_party/libdivecomputer`): `src/mclean_extreme_parser.c` (struct at :52-59, `create` at :95-99, `DC_FIELD_GASMIX` at :206-210, samples loop at :236-321)
- Create: `packages/libdivecomputer_plugin/patches/0013-mclean-extreme-diluent-usage.patch`
- Create: `packages/libdivecomputer_plugin/test/native/test_mclean_extreme_diluent_usage.c`
- Modify: `packages/libdivecomputer_plugin/test/native/CMakeLists.txt` (target modelled on `test_halcyon_symbios_trim` at :406-422, plus `add_test`)
- Create: `docs/design/findings/2026-12-05-ccr-gas-usage-audit.md` (the spec's audit table, per-parser line references, and the McLean outcome)

**Interfaces:**
- Parser: `unsigned int loop[NGASMIXES]` in `mclean_extreme_parser_t` and the local cache, zeroed in `create`; set `loop[idx] = 1` for the current gas on every sample with `ccr`; `DC_FIELD_GASMIX` reports `DC_USAGE_DILUENT` when `parser->loop[flags]`, else `DC_USAGE_NONE`. Mark the changes `/* Submersion patch (McLean diluent) */`.

- [ ] **Step 1: Write the failing native test.** Build a record by hand: `SZ_HEADER` 0x5E bytes, divemode byte `data[0x2C] = 2` (CCR), density index `data[0x23] = 2`, atmospheric `data[0x1E..0x1F] = 1013` LE, gas table `data[0x01 + 2*id] = o2`, `data[0x02 + 2*id] = he`, sample count u16 LE at `0x5C`, then 4-byte samples (depth u16 LE, temperature, flags: `0x80` loop, `(id << 2) & 0x1C` gas id). Descriptor: vendor `McLean`, product `Extreme`. Cases, each asserting `dc_parser_get_field(DC_FIELD_GASMIX, i)` usage:
  - `test_loop_gas_is_diluent`: gas id 0 (10/50) on loop x3, then gas id 1 (18/45) open circuit x2. Expect mix 0 `DC_USAGE_DILUENT`, mix 1 `DC_USAGE_NONE`.
  - `test_diluent_breathed_open_circuit_later_stays_diluent`: gas id 0 on loop x2, then gas id 0 open circuit x2. Expect mix 0 `DC_USAGE_DILUENT`.
  - `test_oc_dive_tags_nothing`: divemode 0 (REC), no loop flag. Expect every mix `DC_USAGE_NONE`.

- [ ] **Step 2: Run and see it fail**
  Run: `cmake -B build/native-test packages/libdivecomputer_plugin/test/native && cmake --build build/native-test --target test_mclean_extreme_diluent_usage && ./build/native-test/test_mclean_extreme_diluent_usage`
  Expected: assertion failure on the first case (usage is `DC_USAGE_NONE`).

- [ ] **Step 3: Implement** the parser change.

- [ ] **Step 4: Run it again.** Expected: three `PASS` lines.

- [ ] **Step 5: Fork side** (needs the maintainer's go-ahead): in the submodule, branch `mclean-diluent-usage` from the current gitlink, commit, write `git diff` of that commit to the 0013 patch file (bare `diff --git`, like 0012), push, open a PR into `submersion-patches` titled "Tag the McLean Extreme diluent" whose body ends "Submersion side: submersion-app/submersion, issue 1801 (patch `0013-mclean-extreme-diluent-usage.patch`)". Merge with a merge commit once green; fast-forward the gitlink to that merge commit.

- [ ] **Step 6: Write the findings doc, commit** patch, native test, CMake change, findings doc and gitlink:
  `feat(dive-computer): tag the McLean Extreme diluent from its on-the-loop flag`
