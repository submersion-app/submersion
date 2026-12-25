# Cylinders in Gas Order Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** List a dive's or a plan's cylinders in gas order on every screen, with matching cylinder numbers.

**Architecture:** One pure function in the dive log's domain sorts cylinders by role group, whole-percent O2, whole-percent helium, then stored order. Listing sites call it at display time. `CylinderNamer` calls it internally, so numbers agree on every screen. Loaded lists and `tank_order` are never reordered.

**Tech Stack:** Flutter, Riverpod, Drift, `pdf`.

**Spec:** `docs/design/specs/2026-12-23-cylinder-gas-order-design.md`

## Global Constraints

- Groups: diluent, O2 supply, every other breathed cylinder, suit inflation. Decided by role, never by dive mode.
- Within a group: lowest O2, then highest helium (both in whole percent), then stored order.
- No write to `tank_order`, no migration, no setting, no manual reorder.
- Calculations, UDDF and other data exports, planner gas results and the slate keep their current order.
- `tanks.first` readers are not touched, including the Avelo lookup in `cylinders_card.dart` and Dive Lab's default selection.
- Files stay under 800 lines (`cylinders_card.dart` is at 807 already: do not grow it).
- Run only the test files named here. No em-dashes in any text.

## Review Focus

- A sidemount pair analysed at slightly different mixes: left and right keep stored order (Task 1).
- Two cylinders sharing one `tank_order`, as on a dive from two computers: list order decides, the same on card, legend and data quality (Tasks 1, 2, 5).
- A stored mix that cannot be a gas (3200% O2, NaN): sorts last in its group, never throws (Task 1).
- A sync that adds or changes a cylinder while the editor is open: rows on screen hold still, the new one goes last (Task 4).
- Saving an unrelated edit on a dive whose gas order differs from stored order: `tank_order` is unchanged (Task 4).

---

### Task 1: The order

**Files:**
- Create: `lib/features/dive_log/domain/services/cylinder_gas_order.dart`
- Test: `test/features/dive_log/domain/services/cylinder_gas_order_test.dart`

**Interfaces (produces):**
- `typedef CylinderGasKey = ({TankRole role, double o2, double he, int order});`
- `List<T> sortedByGas<T>(Iterable<T> items, CylinderGasKey Function(T item) keyOf)`: a new list; full ties keep the given order.
- `extension CylinderGasOrder on Iterable<DiveTank> { List<DiveTank> get inGasOrder; }`

- [ ] **Step 1: Write the failing tests**, comparing ids of `inGasOrder`:
  - the issue's CCR dive, stored as O2 bailout, EAN50, 18/42, 9/71, diluent 8/75, O2 supply, gives `['dil', 'o2supply', '9/71', '18/42', 'ean50', 'o2']`
  - open circuit: O2, 21/35, EAN50, 18/45 gives 18/45, 21/35, EAN50, O2
  - equal O2: 18/60 before 18/45 before 18/0
  - 32.1 (order 0, left) and 31.8 (order 1, right) stay left, right
  - equal gas and equal `order` keep list order
  - suit inflation with `GasMix(o2: 0)` is last, after pure O2
  - `GasMix(o2: 3200)` and `GasMix(o2: double.nan)` sort after O2 without throwing
  - the input list is unchanged
- [ ] **Step 2: Run** `flutter test test/features/dive_log/domain/services/cylinder_gas_order_test.dart`. Expected: FAIL, file missing.
- [ ] **Step 3: Implement.** Compare `roundToDouble()` values with `double.compareTo` (`round()` throws on NaN; `compareTo` puts NaN last). Break full ties on the input index, since `List.sort` is not stable.
- [ ] **Step 4: Run again.** Expected: PASS.
- [ ] **Step 5: Commit** `feat(dive-log): a gas order for cylinders`

### Task 2: Numbers, profile legend and chart options

**Files:**
- Modify: `lib/features/dive_log/presentation/utils/cylinder_namer.dart`, `.../widgets/legend_candidates.dart`, `.../widgets/active_legend_entries.dart`, `.../widgets/chart_options_dialog.dart`, `.../widgets/dive_profile_chart.dart`, `lib/features/media/presentation/widgets/perdix_overlay/perdix_face_resolver.dart`
- Test: `cylinder_namer_test.dart`, `legend_candidates_test.dart`, `chart_options_dialog_rows_test.dart`, `perdix_face_resolver_test.dart`

**Interfaces:**
- Consumes: `inGasOrder`.
- Produces: `List<String> sortTankIdsByGas(Iterable<String> tankIds, List<DiveTank>? tanks)`, replacing `sortTankIdsByOrder`. Ids without a tank go last, in the order given. `tankListIndex` has no other caller and is removed with its tests.

- [ ] **Step 1: Write the failing tests**
  - namer: back gas EAN32 (order 0) and air (order 1), same preset: `title(air) == 'Cylinder 1'`, `title(ean32) == 'Cylinder 2'`, the same for either input order
  - namer: two EAN50 stages with the same `order` number "Stage 1", "Stage 2" in list order
  - `sortTankIdsByGas(['unknown', 'o2', 'air'], tanks)` gives `['air', 'o2', 'unknown']`; the existing tie test (#5500) still passes under the new name
  - chart options: the Cylinders section lists 18/45 above EAN50 when stored the other way round
  - Perdix face: slots follow gas order
- [ ] **Step 2: Run the four files.** Expected: the new tests FAIL.
- [ ] **Step 3: Implement.** `CylinderNamer` sets `_tanks` and `_numbers` from `tanks.inGasOrder`. Update its doc comment: a number is the cylinder's place in gas order.
- [ ] **Step 4: Run again.** Expected: PASS. An older expectation may change only where its cylinders' gases differ.
- [ ] **Step 5: Commit** `feat(dive-log): number and chart cylinders in gas order`

### Task 3: Cylinders card and pickers

**Files:**
- Modify: `cylinders_card.dart` (the rows in `rowsAt`), `tank_series_reassign_sheet.dart`, `pickers/reassign_tank_picker.dart`
- Test: `cylinders_card_test.dart`, `tank_series_reassign_sheet_test.dart`, `reassign_tank_picker_test.dart`

- [ ] **Step 1: Write the failing tests.** The card's rows, compared by vertical position, show the issue's CCR dive in the Task 1 order. The sheet and picker each list EAN50 stored before 18/45 as 18/45, EAN50.
- [ ] **Step 2: Run the three files.** Expected: the new tests FAIL.
- [ ] **Step 3: Implement** with `inGasOrder` at each listing loop only. The sheet's two-cylinder swap is symmetric and needs no change.
- [ ] **Step 4: Run again, plus the other `cylinders_card_*_test.dart` files by path.** Expected: PASS.
- [ ] **Step 5: Commit** `feat(dive-log): list the dive page's cylinders in gas order`

### Task 4: The cylinder editor

**Files:**
- Create: `lib/features/dive_log/presentation/widgets/dive_detail/editing/held_cylinder_order.dart`
- Modify: `lib/features/dive_log/presentation/widgets/dive_detail/editing/dive_tanks_card_editor.dart`, `dive_tank_gas_switches.dart` beside it

**Interfaces (produces):** `class HeldCylinderOrder { HeldCylinderOrder(List<DiveTank> atOpen); List<DiveTank> arrange(List<DiveTank> tanks); }`
- Test: `test/features/dive_log/presentation/widgets/dive_detail/editing/dive_tanks_card_test.dart`

- [ ] **Step 1: Write the failing tests**
  - opens in gas order, with row numbers 1..n from the top
  - changing the top row's O2 to 100 leaves every row where it was
  - Add cylinder puts the new row last, even when its gas would sort first
  - a stored change that adds a cylinder while open puts it last and moves nothing else
  - the gas switch menu, the "Starts on" line, the sidemount sheet and the configuration dialog number cylinders as the rows do
  - changing one pressure and saving leaves each cylinder's `order` as stored
- [ ] **Step 2: Run the file.** Expected: the new tests FAIL, except the last, which pins current behaviour.
- [ ] **Step 3: Implement.** The state keeps the row ids taken from `inGasOrder` when it is created. `_cylinderRows` shows known ids in that order, then the rest in list order. `_session` still receives lists in stored order.
- [ ] **Step 4: Run again, plus `dive_tanks_card_sidemount_test.dart`.** Expected: PASS.
- [ ] **Step 5: Commit** `feat(dive-log): open the cylinder editor in gas order`

### Task 5: Data quality numbers

**Files:**
- Create: `lib/features/dive_log/data/repositories/cylinder_numbers_query.dart`
- Modify: `quality_finding_subject_query.dart` (`tanks`), `quality_finding_subjects.dart`, `quality_finding_message.dart`, `duplicate_cylinder_service.dart` (`numberOf`), `use_as_bailout_flow.dart` (`tankNumber`), `resync_tank_identity.dart` (`cylinderNumbers`), `trip_cylinder_repository.dart` and `trip_cylinder_record_view.dart`, `dive_readout_rows.dart` and its scene data
- Test: the existing test of each, beside it

**Interfaces (produces):** `Future<Map<String, int>> cylinderNumbersOfDives(AppDatabase db, Iterable<String> diveIds)`, each cylinder's number from 1 in gas order, keyed by tank id.

- [ ] **Step 1: Write the failing tests.** In each file, a dive storing EAN50 first and 18/45 second numbers 18/45 as 1 and EAN50 as 2. A finding whose stored `tankPosition` disagrees shows the live number, and its stored one only when the cylinder is gone. The existing rowid tie test stays unchanged.
- [ ] **Step 2: Run the files.** Expected: the new tests FAIL.
- [ ] **Step 3: Implement.** `cylinderNumbersOfDives` reads the dives' cylinders sorted by `tank_order, rowid` and numbers them with `sortedByGas`.
- [ ] **Step 4: Run again.** Expected: PASS.
- [ ] **Step 5: Commit** `feat(data-quality): number cylinders as the dive page does`

### Task 6: Printed logbook

**Files:**
- Modify: `lib/core/services/pdf_templates/pdf_template_detailed.dart` (`_cylinderSection`, `_buildCylinderRow`)
- Test: `test/core/services/pdf_templates/pdf_detailed_content_test.dart`

- [ ] **Step 1: Write the failing test.** Two unnamed cylinders stored EAN50, 18/45 print "Tx 18/45" before "EAN50", numbered 1 and 2.
- [ ] **Step 2: Run the file.** Expected: FAIL.
- [ ] **Step 3: Implement.** Iterate `inGasOrder` and pass the row's place as `required int number`, replacing `tank.order + 1`.
- [ ] **Step 4: Run again.** Expected: PASS.
- [ ] **Step 5: Commit** `feat(export): print a dive's cylinders in gas order`

### Task 7: Planner, Dive Lab and rental card

**Files:**
- Modify: `plan_tank_list.dart` (`_chips`), `segment_editor.dart`, `plan_waypoint_menu.dart`, `plan_saved_tanks_bar.dart`, `logged_dive_tanks_card.dart`, `logged_dive_carry_card.dart`, `plan_source_dive_compare_strip.dart`, `lab_add_intervention_sheet.dart` (three menus), `rental_memory_card.dart`
- Test: `plan_tank_list_test.dart`, `segment_editor_test.dart`, `plan_saved_tanks_bar_test.dart`, `plan_source_dive_compare_strip_test.dart`, `lab_add_intervention_sheet_test.dart`, `rental_memory_card_test.dart`; create `plan_waypoint_menu_test.dart`, `logged_dive_tanks_card_test.dart` and `logged_dive_carry_card_test.dart` beside their siblings

- [ ] **Step 1: Write the failing tests.** Each listing shows EAN50 stored before 18/45 as 18/45, EAN50. For a CCR plan, two bailouts sort within the bailout group and the loop group stays diluent, O2.
- [ ] **Step 2: Run the files.** Expected: the new tests FAIL.
- [ ] **Step 3: Implement** with `inGasOrder` at each listing loop only.
- [ ] **Step 4: Run again, plus `plan_slate_results_test.dart` and `tank_usage_order_test.dart` unchanged.** Expected: PASS.
- [ ] **Step 5: Commit** `feat(planner): list cylinders in gas order`

### Task 8: Bulk edit hint and full check

**Files:**
- Modify: `diveLog_bulkEdit_tankRolesByPositionHint` in every `lib/l10n/arb/app_*.arb`, then `flutter gen-l10n`; user docs under `docs/` that describe cylinder order, if any
- Test: the bulk edit test that shows the hint

- [ ] **Step 1: Change the expectation** to "Only dives with exactly {count} cylinders get these roles, in the order they were logged." The singular form stays. Run it. Expected: FAIL.
- [ ] **Step 2: Update all locales,** each translated, and regenerate.
- [ ] **Step 3: Run it again.** Expected: PASS.
- [ ] **Step 4: Check everything:** `dart format .`, `flutter analyze` (no issues), and every test file named in this plan.
- [ ] **Step 5: Commit** `feat(bulk-edit): say positions follow the logged order`
