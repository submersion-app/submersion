# Surface Supply Tank Role Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline in one session. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A diver can mark a dive's gas row as Surface Supply (a hose from the
surface), which is breathed for deco and oxygen exposure but is never a
cylinder: no size, no pressures, no consumption, no place on the diver.

**Architecture:** One new `TankRole` value whose getters carry the behaviour
(`isCylinder`, `isPlannable`, `pressureMeasuresGasUse`). Sites ask the getters
rather than naming the role. A single companion helper enforces the storage
rule at every write to `dive_tanks`. The editor and the cylinders card hide
what a hose lacks.

**Tech Stack:** Flutter, Riverpod, Drift, ARB localization, the equipment icon
font built by `scripts/artwork/build_equipment_icon_font.py` (needs fontTools,
available under the system `python3`, not `python3.14`).

**Spec:** `docs/design/specs/2026-12-19-surface-supply-tank-role-design.md`

## Global Constraints

- Enum value `TankRole.surfaceSupply('Surface Supply')`, declared last.
- No schema change; every affected `dive_tanks` column is already nullable.
- Cylinder-only columns, cleared for a hose row on every write: `volume`,
  `working_pressure`, `start_pressure`, `end_pressure`, `tank_material`,
  `preset_name`, `surface_breathing_duration`, `trip_cylinder_id`,
  `passport_id`, `twin_passport_id`, `equipment_id`, `transmitter_serial`.
- New l10n keys: `enum_tankRole_surfaceSupply` ("Surface Supply"),
  `diveLog_cylinders_surfaceSupplyNote` ("Fed from the surface, so it has no
  gas used figure."), `insights_gas_tankConfig_surfaceSupply`
  ("Surface supply"), in all 25 ARB files, translated (German role name
  "Oberflaechenversorgung" spelled with the umlaut).
- No em-dashes anywhere; colours, spacing and type from
  `docs/developer/ui-conventions.md`; units through `UnitFormatter`.
- Run only the test files written or changed, by path; never a folder.

## Review Focus

1. A downloaded tank row converted to a hose, then re-parsed: the role and
   the nulls must survive (Task 4 test `reparse keeps a hose row empty`).
2. A bulk spec edit (volume or pressure ticked, role not) across dives that
   include a hose row must not write a size onto the hose (Task 4 test
   `bulk spec edit skips cylinder columns on a hose row`).
3. A Hydrotank still shows its water figure and note after the audit, and a
   hose shows neither (Task 3 tests).
4. A hose-only dive in Insights, the What-if sheet and the planner's saved
   tank bar: no crash, no zero-volume cylinder planned (Tasks 9 and 10).
5. Switching a row to Surface Supply and back inside one edit restores the
   size and pressures the diver typed (Task 5 test).

---

### Task 1: Surface Supply glyph

**Files:**
- Modify: `scripts/artwork/equipment_glyphs.py` (append after `shorts`)
- Modify: `assets/fonts/submersion-equipment.ttf` (rebuilt)
- Modify: `lib/core/icons/submersion_icons.dart`
- Test: the existing icon-font tests that cover glyph count and code points
  (find with `grep -rln "submersion-equipment\|SubmersionIcons" test/core`)

**Interfaces:**
- Produces: `SubmersionIcons.tankSurfaceSupply` (`IconData(0xe921)`).

- [ ] **Step 1:** Append `add("tank_surface_supply", "Surface Supply", "A coiled hose ending in a second stage.", ...)` built from the existing primitives (`bar`, `circle`, `rrect`, and the shapes `second_stage` uses), within the 24-unit grid and stroke weights of the tank glyphs. Code point is `0xE921` because it is declared last.
- [ ] **Step 2:** `python3 scripts/artwork/build_equipment_icon_font.py && python3 scripts/artwork/build_equipment_icon_font.py --verify`. Expected: OK, 34 glyphs (one more than before).
- [ ] **Step 3:** Add the constant with a doc comment naming #5753.
- [ ] **Step 4:** Run the icon-font tests found above; update any pinned glyph count. Expected: PASS.
- [ ] **Step 5:** Commit `feat(dive-log): Surface Supply glyph`.

### Task 2: The role and its getters

**Files:**
- Modify: `lib/core/constants/app_enums.dart`
- Modify: `lib/features/dive_log/presentation/widgets/tank_enum_display.dart`
- Modify: `lib/features/dive_log/domain/services/trim/trim_placement.dart`
- Modify: `lib/features/equipment/figure/domain/figure_composer.dart`
- Modify: `lib/features/insights/domain/role_consumption.dart`
- Modify: `lib/features/planner/domain/services/tank_mod.dart`
- Modify: `lib/features/cylinder_configs/domain/services/main_supply.dart`
- Modify: all 25 `lib/l10n/arb/app_*.arb` (role name key), then regenerate
- Test: `test/core/constants/tank_role_surface_supply_test.dart` (new)

**Interfaces:**
- Produces: `TankRole.surfaceSupply`; `bool get isCylinder` (false only for
  `surfaceSupply`); `bool get isPlannable => isBreathingGas && isCylinder`;
  `pressureMeasuresGasUse` false for it; `isUnmeasuredBreathingGas` true for
  it; `mainSupplyRoles` contains it.

- [ ] **Step 1: Write the failing test**

```dart
test('surface supply is breathed bottom gas, not a cylinder', () {
  const r = TankRole.surfaceSupply;
  expect(r.isBreathingGas, isTrue);
  expect(r.isBottomGas, isTrue);
  expect(r.pressureMeasuresGasUse, isFalse);
  expect(r.isUnmeasuredBreathingGas, isTrue);
  expect(r.isCylinder, isFalse);
  expect(r.isPlannable, isFalse);
  expect(TankRole.fromName('surfaceSupply'), r);
  expect(mainSupplyRoles, contains(r));
});
test('every other role is a cylinder', () {
  for (final r in TankRole.values.where((r) => r != TankRole.surfaceSupply)) {
    expect(r.isCylinder, isTrue, reason: r.name);
    expect(r.isPlannable, r.isBreathingGas, reason: r.name);
  }
});
test('consumption group and deco limit', () {
  expect(consumptionRoleGroupOf(TankRole.surfaceSupply), isNull);
  expect(usesDecoLimit(TankRole.surfaceSupply, const GasMix(o2: 32)), isFalse);
});
```

- [ ] **Step 2:** Run it. Expected: FAIL, `surfaceSupply` undefined.
- [ ] **Step 3:** Add the value and getters; give every exhaustive switch its arm per the spec's table (figure zones `const []`, trim grouped with back tank, consumption `null`, deco limit `false`, `localizedName` the new key, `icon` `SubmersionIcons.tankSurfaceSupply`). Add the ARB key to every locale and run `flutter gen-l10n`.
- [ ] **Step 4:** `flutter analyze` (catches any switch the table missed), then run the test. Expected: no issues, PASS.
- [ ] **Step 5:** Commit `feat(dive-log): Surface Supply tank role`.

### Task 3: Separate "Avelo water" from "unmeasured"

**Files:**
- Modify: each reader of `isUnmeasuredBreathingGas` / `pressureMeasuresGasUse`
  that is about water, starting with
  `lib/features/dive_log/presentation/widgets/cylinders_card.dart` and
  `cylinders_card_figures.dart`; list from
  `grep -rn "isUnmeasuredBreathingGas\|pressureMeasuresGasUse" lib`
- Test: `test/features/dive_log/presentation/widgets/cylinders_card_hydrotank_test.dart` (extend)

- [ ] **Step 1:** Add test `a hose row gets no water label or Hydrotank note`: card with a Surface Supply row and the existing Hydrotank fixture; expect `Key('tank-hydrotank-note-hydro')` present and no `tank-hydrotank-note-hose`, no `tank-water-label-hose`.
- [ ] **Step 2:** Run. Expected: FAIL (the hose gets the note).
- [ ] **Step 3:** At each water-about site replace the getter with `role == TankRole.hydrotank`; leave measurability sites on the getter. Note each site and its class for the PR body.
- [ ] **Step 4:** Run the extended test and the existing Hydrotank card and figures tests. Expected: PASS.
- [ ] **Step 5:** Commit `fix(dive-log): keep the Avelo water figure to the Hydrotank`.

### Task 4: Storage rule

**Files:**
- Create: `lib/features/dive_log/data/services/hose_row_values.dart`
- Modify: `lib/features/dive_log/data/repositories/dive_repository_impl.dart` (createDive batch insert, updateDive update and insert, the tank companion builder near line 9420, the bulk spec loop near line 9570)
- Modify: `lib/features/dive_log/data/repositories/dive_child_row_repository.dart` (`insertTank`, `updateTank`)
- Modify: `lib/features/equipment/data/services/dive_set_bundle_applier.dart`
- Modify: `lib/features/dive_log/data/repositories/tank_role_repair_repository.dart`
- Modify: `lib/features/dive_computer/data/services/reparse_service_cylinders.dart` (the write of `_computerCylinderValues` over a stored row) and any other re-parse or download write over an existing row found by `grep -rn "DiveTanksCompanion" lib/features/dive_computer lib/features/dive_import`
- Modify: `lib/features/cylinder_configs/data/repositories/cylinder_config_repository.dart` (config items: null size fields for the role)
- Test: `test/features/dive_log/data/services/hose_row_values_test.dart` (new), `test/features/dive_log/data/repositories/dive_repository_surface_supply_test.dart` (new), `test/features/dive_computer/data/services/reparse_service_surface_supply_test.dart` (new)

**Interfaces:**
- Produces: `DiveTanksCompanion withHoseRowRule(DiveTanksCompanion values, {String? storedRole})`. The effective role is `values.tankRole` when present, else `storedRole`. When it is `'surfaceSupply'`, every cylinder-only column (Global Constraints) is set to `Value(null)`; otherwise `values` is returned unchanged.

- [ ] **Step 1: Write the failing tests**
  - `hose_row_values_test.dart`: `clears every cylinder column when the role is set to surfaceSupply`; `clears when only the stored role is surfaceSupply` (values carry `volume: Value(12)`, no role); `leaves a back gas write alone` (identical companion).
  - Repository test (in-memory DB as the other repository tests do): `createDive stores a hose row empty` (tank with volume 12, pressures 200/50, preset `al80`); `updateDive clears a row changed to Surface Supply`; `bulk role change clears the size`; `bulk spec edit skips cylinder columns on a hose row` (volume ticked, role not; hose row stays null, back gas row gets it).
  - Re-parse test: `reparse keeps a hose row empty`: a downloaded dive whose tank 0 the diver set to Surface Supply; re-parse with a parsed tank carrying volume 11.1 and pressures; expect role `surfaceSupply`, volume and pressures null.
- [ ] **Step 2:** Run the three files. Expected: FAIL.
- [ ] **Step 3:** Implement the helper and wrap each listed write. Where the write is over an existing row, pass that row's `tankRole` as `storedRole`.
- [ ] **Step 4:** Run the three files plus the existing tests of each modified repository file. Expected: PASS.
- [ ] **Step 5:** Commit `feat(dive-log): store no cylinder data for a Surface Supply row`.

### Task 5: Hose-aware tank editor

**Files:**
- Modify: `lib/features/dive_log/presentation/widgets/tank_editor.dart`
- Test: `test/features/dive_log/presentation/widgets/tank_editor_surface_supply_test.dart` (new)

- [ ] **Step 1: Write the failing tests** (pump as `tank_editor_surface_breathing_test.dart` does):
  - `a hose row shows role, regulator, gas and MOD only`: expect `Key('tank-preset-dropdown')`, the volume field, start pressure field, `Key('tank-from-own-cylinder')`, `Key('tank-scan-tag')` and "Save as preset" absent; role dropdown, O2 field and the MOD text present.
  - `switching back restores what was typed`: start as back gas with volume 12 and pressures 200/50, pick Surface Supply, expect `changes.last.volume`, `startPressure` null; pick Back Gas, expect 12 and 200/50 again.
- [ ] **Step 2:** Run. Expected: FAIL.
- [ ] **Step 3:** Gate the hidden controls on `_role.isCylinder`; in `_currentTank()` emit the cylinder-only fields as null while `!_role.isCylinder`, keeping editor state untouched.
- [ ] **Step 4:** Run the new file and `tank_editor_test.dart`. Expected: PASS.
- [ ] **Step 5:** Commit `feat(dive-log): hose-aware tank editor row`.

### Task 6: Cylinder configurations

**Files:**
- Modify: `lib/features/cylinder_configs/presentation/widgets/cylinder_config_item_editor.dart`
- Test: `test/features/cylinder_configs/presentation/widgets/cylinder_config_item_editor_surface_supply_test.dart` (new), plus a main-supply case in the existing `main_supply` test file

- [ ] **Step 1:** Tests `a hose item hides preset and size` and, in the main-supply test, `a hose plus pony configuration replaces the starter cylinder`.
- [ ] **Step 2:** Run. Expected: FAIL (editor shows size fields; main supply passes already from Task 2, keep it as a guard).
- [ ] **Step 3:** Gate the item editor's preset and size fields on `tankRole.isCylinder`, emitting nulls as in Task 5.
- [ ] **Step 4:** Run both files. Expected: PASS.
- [ ] **Step 5:** Commit `feat(cylinder-configs): Surface Supply in configurations`.

### Task 7: Cylinders card and profile chart

**Files:**
- Modify: `lib/features/dive_log/presentation/widgets/cylinders_card.dart`
- Modify: `lib/features/dive_log/presentation/providers/chart_tank_pressures_provider.dart`
- Modify: all 25 ARB files (note key), regenerate
- Test: `test/features/dive_log/presentation/widgets/cylinders_card_surface_supply_test.dart` (new), the chart provider's existing test file (extend)

- [ ] **Step 1: Write the failing tests**
  - `a hose row has no figure, shows MOD, MND and the note`: card with hose plus AL40 bailout; expect no `TankFigure` under the hose row, `Key('tank-surface-supply-note-hose')` with the note text, "MOD " and "MND " for both rows, no "Gas used" for the hose even with a stale `CylinderSac` row for it.
  - Chart provider: `draws no pressure line for a hose row` (a series stored on the hose's tank id is left out).
- [ ] **Step 2:** Run. Expected: FAIL.
- [ ] **Step 3:** For `!tank.role.isCylinder`, put a `SizedBox(width: figureWidth)` in the figure slot and add the muted note under the details; skip such tanks in the chart provider.
- [ ] **Step 4:** Run both files and `cylinders_card_test.dart`. Expected: PASS.
- [ ] **Step 5:** Commit `feat(dive-log): hose-aware row on the cylinders card`.

### Task 8: Not on the diver: trim, gear, transmitters

**Files:**
- Modify: `lib/features/dive_log/domain/services/trim/trim_scene_builder.dart` (`_tanks`)
- Modify: `lib/features/equipment/domain/services/tank_cylinder_matching.dart`
- Modify: `lib/features/transmitters/presentation/pages/transmitter_edit_page.dart`, `lib/features/agent_access/data/writes/families/transmitter_writes.dart`
- Modify: `lib/features/dive_computer/data/services/transmitter_registry_matcher.dart` (never assign a serial to a non-cylinder row)
- Test: the existing test file of each (extend), one case each

- [ ] **Step 1:** Tests: `a hose row adds no trim element` (even with a volume in the input); `a hose row suggests no gear cylinder`; `the transmitter role picker leaves out Surface Supply`; `the transmitter write codec rejects surfaceSupply`; `the registry leaves a hose row's serial empty`.
- [ ] **Step 2:** Run. Expected: FAIL.
- [ ] **Step 3:** Filter on `role.isCylinder` at each site; pickers and codecs use `TankRole.values.where((r) => r.isCylinder)`.
- [ ] **Step 4:** Run the extended files. Expected: PASS.
- [ ] **Step 5:** Commit `feat(dive-log): keep a Surface Supply row off the diver's gear`.

### Task 9: Planner and Dive Lab

**Files:**
- Modify: `lib/features/planner/domain/services/plan_breathing_tanks.dart`, `dive_to_plan_converter.dart`, `lib/features/planner/presentation/widgets/plan_source_dive_compare_strip.dart`, `lib/features/dive_planner/presentation/providers/dive_planner_providers.dart`, `lib/features/dive_planner/presentation/widgets/plan_saved_tanks_bar.dart`, `lib/features/agent_access/data/writes/families/dive_plan_fields.dart`
- Modify: `lib/features/dive_lab/presentation/widgets/lab_add_intervention_sheet.dart` (`_isLosable`)
- Modify: the SnackBar text that reports a left-out suit cylinder, so it reads for any left-out row (new key only if the current text names the suit bottle)
- Test: existing test files of `plan_breathing_tanks`, `dive_to_plan_converter`, `plan_saved_tanks_bar`, and the Dive Lab sheet (extend)

- [ ] **Step 1:** Tests: `breathingPlanParts strips a hose row and moves its segments`; `What-if on a hose-only dive plans a new plan's cylinder`; `the saved tank bar leaves out a hose item`; `applying a hose plus pony configuration to a plan keeps the starter tank and reports the hose`; `Dive Lab cannot lose a hose row`.
- [ ] **Step 2:** Run. Expected: FAIL.
- [ ] **Step 3:** Switch each planner site from `isBreathingGas` to `isPlannable` (add `Dive.plannableTanks` beside `breathingTanks` for the converter and compare strip); the agent plan codec offers `TankRole.values.where((r) => r.isPlannable)`; `_isLosable` requires `isCylinder`.
- [ ] **Step 4:** Run the extended files. Expected: PASS.
- [ ] **Step 5:** Commit `feat(planner): leave a Surface Supply row out of plans`.

### Task 10: Insights tank configuration

**Files:**
- Modify: `lib/features/insights/domain/tank_configuration/tank_configuration.dart` (add `surfaceSupply` after `rebreather`)
- Modify: `tank_configuration_classifier.dart` (`_base`: after the rebreather check, `if (tanks.any((t) => t.role == TankRole.surfaceSupply)) return surfaceSupply;`)
- Modify: `lib/features/insights/presentation/formatters/tank_configuration_labels.dart`, `lib/features/dive_log/presentation/widgets/refine/groups/refine_gas_equipment_group.dart`, any SQL or label map the compiler or `grep -rn "TankBaseConfiguration\." lib` finds
- Modify: all 25 ARB files (`insights_gas_tankConfig_surfaceSupply`), regenerate
- Test: the classifier's existing test file (extend)

- [ ] **Step 1:** Tests: `hose only is surface supply`; `hose plus bailout is surface supply with no extras`; `hose plus deco cylinder adds decoGas`; `a CCR dive with a hose row stays rebreather`.
- [ ] **Step 2:** Run. Expected: FAIL.
- [ ] **Step 3:** Implement and wire the label.
- [ ] **Step 4:** `flutter analyze`, run the test. Expected: PASS.
- [ ] **Step 5:** Commit `feat(insights): Surface supply tank configuration`.

### Task 11: Data quality

**Files:**
- Modify: detectors in `lib/features/data_quality/domain/detectors/` that read size or pressure (at least `pressure_anomaly_detector.dart`, `cylinder_left_check.dart`, `starter_cylinder_detector.dart`, `tank_assignment_detector.dart`, `crossed_pressure_series.dart`; audit the rest)
- Test: each changed detector's existing test file (extend)

- [ ] **Step 1:** For each changed detector, a test `a hose row raises no finding` with a dive whose hose row has the data that detector reacts to.
- [ ] **Step 2:** Run. Expected: FAIL for each detector that needs the change.
- [ ] **Step 3:** Skip rows with `!role.isCylinder` in those detectors.
- [ ] **Step 4:** Run the changed test files. Expected: PASS.
- [ ] **Step 5:** Commit `feat(data-quality): no cylinder findings for a Surface Supply row`.

### Task 12: Import and export

**Files:**
- Modify: `lib/features/universal_import/data/services/divinglog_cylinder_systems.dart`
- Modify: the Subsurface XML exporter's cylinder `use` mapping (find with `grep -rn "OC-gas\|diluent" lib --include='*export*'`), only if it switches on role
- Test: the Diving Log systems test file (extend); a UDDF round-trip case in the UDDF importer's test file

- [ ] **Step 1:** Tests: `code 5 imports as Surface Supply and writes no note` (and the row's stored size, if any, is cleared on save by Task 4); `a Logbook code 5 no cylinder carries still writes its note`; `UDDF round trip keeps surfaceSupply`.
- [ ] **Step 2:** Run. Expected: FAIL on the first.
- [ ] **Step 3:** `_role`: `_surface => TankRole.surfaceSupply`; `_unmapped`: return null for `_surface`, with the Logbook-only branch keeping `': Surface'`.
- [ ] **Step 4:** Run the extended files. Expected: PASS.
- [ ] **Step 5:** Commit `feat(universal-import): Diving Log surface supply imports as the role`.

### Finish

- [ ] `dart format .`, `flutter analyze` (whole repo), the test files written or changed in this plan, by path.
- [ ] After screenshots (throwaway golden, `kHoseRole = TankRole.surfaceSupply`, `kStage = 'after'`), then delete the throwaway test and its goldens.
