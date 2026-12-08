# Sidemount with a stand-in gas Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, in this session. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A dive computer setting that turns a stand-in second gas (Air plus EAN22 on a G2 HUD) back into a sidemount pair at download, re-parse, in a sweep of past dives, and from a dive's cylinders card.

**Architecture:** One pure rule in the dive log domain decides whether a dive's cylinders qualify and what each becomes. Thin adapters apply it to parsed `TankData` (download, re-parse) and to stored rows (sweep), and a second pure helper serves the dive action on `DiveTank`s. The setting is three synced columns on `dive_computers`; roles the rule writes carry a new `TankRoleSource.sidemountStandIn` so a re-parse can set or take them back.

**Tech Stack:** Flutter, Dart, Drift, Riverpod, flutter_test.

**Spec:** `docs/design/specs/2026-12-07-sidemount-stand-in-gas-design.md` (issue #5484, release v1.8.8).

## Global Constraints

- Close mixes: O2 within `kStandInGasMaxDifferencePct = 3.0` points AND helium within 3.0 points. Identical mixes qualify.
- Transmitter 1 is parsed tank index 0 / `sourceTankIndex` 0; Transmitter 2 is index 1. A null `sourceTankIndex` means the same as `tankOrder`.
- Qualifying (automatic paths): open-circuit dive; exactly two breathing (`TankRole.isBreathingGas`) cylinders with transmitter readings (a start or end pressure from the computer, or a pressure series) from this computer, slots 0 and 1; mixes close. A gas with no readings neither blocks nor joins the pair (changed by the final review, I1).
- Setting defaults: off, real gas slot 0, left slot 0. Columns `sidemount_stand_in INTEGER NOT NULL DEFAULT 0`, `stand_in_real_slot INTEGER NOT NULL DEFAULT 0`, `stand_in_left_slot INTEGER NOT NULL DEFAULT 0`.
- Schema v424 (renumber with `currentSchemaVersion` and `migrationVersions` if main moves). Additive; the sync floor does not move. Tables and rungs never go in `database.dart` beyond the version constant and the list entry.
- Never overwrite a cylinder field marked hand-set (`CylinderHandSetField.gasMix`), nor a role the diver chose (null `roleSource` and not the parser's `openCircuitGasRole` guess).
- Pressures, series, serials, sizes, names and gas switch times are never changed by the rule.
- Strings in all 12 locales (ar, de, en, es, fr, he, hu, it, ja, nl, pt, zh); Arabic plurals carry zero/one/two/few/many/other. Run `flutter test test/l10n` before pushing ARB edits.
- No em-dashes anywhere. UI colours, type and spacing from `docs/developer/ui-conventions.md` APIs.
- Run only the test files you add or change, by path.

## Review Focus

1. A real deco gas (Air + EAN50) on a computer with the setting on: untouched. Test in Task 1.
2. Single-cylinder dive where the second gas was configured but its transmitter never reported: no Sidemount Right appears. Test in Task 1 and Task 4.
3. Re-download of an already-fixed dive (Air/Air stored): each logged switch keeps its own cylinder, none collapse onto cylinder 1. Test in Task 5.
4. Setting turned off then re-parse of a swept dive: back whole to Air Back Gas + EAN22 Back Gas, never Air Left + EAN22 Right. Test in Task 6.
5. A diver who hand-set cylinder 2's gas, then the sweep runs: that gas stays, its role still becomes the sidemount role only if it was the O2 guess. Test in Task 7.

---

### Task 1: The rule

**Files:**
- Create: `lib/features/dive_log/domain/services/sidemount_stand_in.dart`
- Test: `test/features/dive_log/domain/services/sidemount_stand_in_test.dart`

**Interfaces:**
- Produces:
  - `const double kStandInGasMaxDifferencePct = 3.0;`
  - `typedef StandInSetting = ({int realSlot, int leftSlot});`
  - `typedef StandInCylinder = ({int slot, double o2, double he, bool breathing, bool hasReadings});`
  - `typedef StandInChange = ({int slot, double o2, double he, TankRole role});`
  - `bool mixesAreClose(double o2a, double hea, double o2b, double heb)`
  - `List<StandInChange>? sidemountStandInChanges(List<StandInCylinder> cylinders, StandInSetting setting, {required DiveMode mode})`: null when the dive does not qualify, else exactly two changes (slot 0 and slot 1), the stand-in taking the real slot's o2/he, the left slot `sidemountLeft`, the other `sidemountRight`.
  - `typedef SidemountPair = ({DiveTank first, DiveTank second});`
  - `SidemountPair? sidemountPairOf(List<DiveTank> tanks, DiveMode mode)`: the unique close pair among breathing tanks (in list order), null when there is none, more than one, the mode is not OC, or the pair already is Left+Right on one mix.
  - `List<DiveTank> withSidemountPair(List<DiveTank> tanks, {required String realTankId, required String leftTankId})`: the stand-in takes the real tank's `GasMix`, left/right roles set, `roleSource` null, every other tank and field unchanged.

- [ ] **Step 1: Write the failing tests** (`sidemount_stand_in_test.dart`)

```dart
const air = (o2: 21.0, he: 0.0);
StandInCylinder cyl(int slot, double o2, {double he = 0, bool readings = true, bool breathing = true}) =>
    (slot: slot, o2: o2, he: he, breathing: breathing, hasReadings: readings);
const t1RealT1Left = (realSlot: 0, leftSlot: 0);

test('Air with EAN22: T2 takes air, T1 left, T2 right', () {
  final c = sidemountStandInChanges([cyl(0, 21), cyl(1, 22)], t1RealT1Left, mode: DiveMode.oc)!;
  expect(c, [
    (slot: 0, o2: 21.0, he: 0.0, role: TankRole.sidemountLeft),
    (slot: 1, o2: 21.0, he: 0.0, role: TankRole.sidemountRight),
  ]);
});
test('real gas on T2 and T1 on the right', () {
  final c = sidemountStandInChanges([cyl(0, 20), cyl(1, 21)], (realSlot: 1, leftSlot: 1), mode: DiveMode.oc)!;
  expect(c.map((x) => (x.slot, x.o2, x.role)), [(0, 21.0, TankRole.sidemountRight), (1, 21.0, TankRole.sidemountLeft)]);
});
test('identical mixes qualify', () => expect(sidemountStandInChanges([cyl(0, 21), cyl(1, 21)], t1RealT1Left, mode: DiveMode.oc), isNotNull));
test('3 points apart qualifies, 3.5 does not', () {
  expect(sidemountStandInChanges([cyl(0, 32), cyl(1, 35)], t1RealT1Left, mode: DiveMode.oc), isNotNull);
  expect(sidemountStandInChanges([cyl(0, 32), cyl(1, 35.5)], t1RealT1Left, mode: DiveMode.oc), isNull);
});
test('Air with EAN50 never qualifies', () => expect(sidemountStandInChanges([cyl(0, 21), cyl(1, 50)], t1RealT1Left, mode: DiveMode.oc), isNull));
test('helium 4 points apart does not qualify', () => expect(sidemountStandInChanges([cyl(0, 21, he: 35), cyl(1, 21, he: 31)], t1RealT1Left, mode: DiveMode.oc), isNull));
test('T2 with no readings does not qualify', () => expect(sidemountStandInChanges([cyl(0, 21), cyl(1, 22, readings: false)], t1RealT1Left, mode: DiveMode.oc), isNull));
test('one cylinder, or three breathing, does not qualify', () {
  expect(sidemountStandInChanges([cyl(0, 21)], t1RealT1Left, mode: DiveMode.oc), isNull);
  expect(sidemountStandInChanges([cyl(0, 21), cyl(1, 22), cyl(2, 50)], t1RealT1Left, mode: DiveMode.oc), isNull);
});
test('a non-breathing third cylinder is ignored', () => expect(sidemountStandInChanges([cyl(0, 21), cyl(1, 22), cyl(2, 0, breathing: false)], t1RealT1Left, mode: DiveMode.oc), isNotNull));
test('slots other than 0 and 1 do not qualify', () => expect(sidemountStandInChanges([cyl(0, 21), cyl(2, 22)], t1RealT1Left, mode: DiveMode.oc), isNull));
test('CCR and SCR never qualify', () {
  for (final m in [DiveMode.ccr, DiveMode.scr]) {
    expect(sidemountStandInChanges([cyl(0, 21), cyl(1, 22)], t1RealT1Left, mode: m), isNull);
  }
});
// sidemountPairOf / withSidemountPair
test('pair found among three tanks with a real deco gas', ...);       // Air, EAN22, EAN50 -> (Air, EAN22)
test('two close pairs: no action', ...);                               // Air, EAN22, EAN32, EAN30 -> null
test('already Left+Right on one mix: no action', ...);
test('withSidemountPair copies the real mix and sets roles, roleSource null, other fields kept', ...);
```

- [ ] **Step 2: Run** `flutter test test/features/dive_log/domain/services/sidemount_stand_in_test.dart`. Expected: FAIL, file not found.
- [ ] **Step 3: Implement** the file. Pure Dart, no Flutter imports beyond the domain entities and `enums.dart`.
- [ ] **Step 4: Run** the same test. Expected: PASS.
- [ ] **Step 5: Commit** `feat(dive-log): the sidemount stand-in gas rule`.

---

### Task 2: The role source

**Files:**
- Modify: `lib/core/constants/app_enums.dart` (`TankRoleSource`: add `sidemountStandIn` with a doc comment: set by the computer's sidemount stand-in setting, re-parse may set or remove it, never shown as unconfirmed)
- Modify: `lib/features/settings/presentation/conflicts/conflict_enum_labels.dart` (label arm)
- Modify: `lib/features/dive_log/data/repositories/tank_role_repair_repository.dart:47` (`tank.roleSource == null` becomes "not `transmitterName`")
- Modify: `lib/features/import_wizard/data/adapters/dive_computer_adapter.dart:1208` (`t.roleSource != null` becomes `== TankRoleSource.transmitterName.name`)
- Modify: ARB files, key `enum_tankRoleSource_sidemountStandIn` ("Sidemount setting of the dive computer"), 12 locales.
- Test: `test/features/dive_log/data/repositories/tank_role_repair_repository_test.dart` (add a case), `test/features/settings/presentation/conflicts/conflict_enum_labels_test.dart` (runs as is).

**Interfaces:**
- Produces: `TankRoleSource.sidemountStandIn`, stored by name in `dive_tanks.role_source`.

- [ ] **Step 1: Failing test:** `useAsBailout` on a row whose `roleSource` is `'sidemountStandIn'` returns null and writes nothing.
- [ ] **Step 2: Run** `flutter test test/features/dive_log/data/repositories/tank_role_repair_repository_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement** the enum value, the label, the two reader tightenings, the ARB strings, then `flutter gen-l10n`.
- [ ] **Step 4: Run** that test and `flutter test test/features/settings/presentation/conflicts/conflict_enum_labels_test.dart test/l10n`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(dive-log): a role source for the sidemount stand-in setting`.

---

### Task 3: The setting on the computer record (schema v424)

**Files:**
- Modify: `lib/core/database/tables/dive_profile_tables.dart` (three columns on `DiveComputers`, documented)
- Create: `lib/core/database/migrations/helpers/dive_computer_stand_in_migrations.dart` (`_assertDiveComputerStandInColumns()`, three `_addColumnIfMissing` calls), registered as a `part` in `app_database_migrations.dart`
- Modify: `lib/core/database/migrations/ladder/rungs_v340_onward.dart` (v424 rung), `lib/core/database/migrations/before_open_child_columns.dart` (backstop), `lib/core/database/database.dart` (`currentSchemaVersion = 422`, list entry 422 with comment)
- Modify: `lib/features/dive_log/domain/entities/dive_computer.dart` (fields `sidemountStandIn` bool, `standInRealSlot` int, `standInLeftSlot` int; constructor defaults false/0/0; `copyWith`; `props`; getter `StandInSetting? get standInSetting`)
- Modify: `lib/features/dive_log/data/repositories/dive_computer_repository_impl.dart` (insert companions near 405 and 495, row mapper near 2931, new `Future<void> setSidemountStandIn(String id, {required bool enabled, required int realSlot, required int leftSlot})` modelled on `setAutoDownloadDisabled`)
- Modify: `lib/features/dive_log/data/repositories/dive_computer_merge_repository.dart` (658, 687), `lib/features/dive_computer/domain/services/dive_computer_merge_rules.dart` (on wins; the first record with it on, survivor first, supplies both slots)
- Modify: `lib/features/settings/presentation/conflicts/catalogue/equipment_fields.dart` (`sidemountStandIn` boolean, `standInRealSlot` and `standInLeftSlot` as integers, labels from Task 8's strings: add those three keys here first)
- Modify: `lib/features/agent_access/data/writes/families/dive_computer_writes.dart` (`sidemount_stand_in` flag, `stand_in_real_slot` and `stand_in_left_slot` integers 0..1, written through `setSidemountStandIn` with the stored values for any not given), `lib/features/agent_access/data/documents/logbook_documents.dart`, then `dart run tool/generate_sql_column_notes.dart`
- Test: Create `test/core/database/migration_v424_dive_computer_stand_in_test.dart` (copy `migration_v420_dive_type_order_test.dart`'s shape for `dive_computers`), add cases to `test/features/dive_computer/domain/services/dive_computer_merge_rules_test.dart` and the repository's `dive_computer_repository_impl_test.dart`.

**Interfaces:**
- Consumes: `StandInSetting` (Task 1).
- Produces: `DiveComputer.standInSetting` (null when off), `DiveComputerRepository.setSidemountStandIn(...)`.

- [ ] **Step 1: Failing tests:** v424 in the ladder, floor unmoved; upgrading from v421 adds the three columns at 0 and keeps the row; a database already carrying them keeps their values; `setSidemountStandIn('c', enabled: true, realSlot: 1, leftSlot: 0)` reads back as `standInSetting == (realSlot: 1, leftSlot: 0)` and marks the record pending; merge of off survivor + on duplicate (real 1, left 1) gives on, 1, 1.
- [ ] **Step 2: Run** those test files. Expected: FAIL.
- [ ] **Step 3: Implement** all files above; run `dart run build_runner build --delete-conflicting-outputs` in the background and wait for it.
- [ ] **Step 4: Run** the new and changed tests plus `test/core/database/fresh_schema_declared_columns_test.dart`, `test/features/settings/presentation/conflicts/conflict_field_catalogue_coverage_test.dart`, `test/features/agent_access/data/resources/schema_resource_test.dart`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(dive-computer): store the sidemount stand-in setting on the computer`.

---

### Task 4: Download applies the rule

**Files:**
- Create: `lib/features/dive_computer/data/services/sidemount_stand_in_tanks.dart`
- Modify: `lib/features/dive_computer/data/services/dive_import_service.dart` (`_importNewDive` near 860-893, `_updateExistingDive` near 1048, `attachToPlannedDive` near 1171)
- Test: Create `test/features/dive_computer/data/services/dive_import_service_stand_in_test.dart` (copy `dive_import_service_unused_gas_test.dart`'s setup)

**Interfaces:**
- Consumes: Task 1 rule, Task 2 role source, Task 3 `standInSetting` via `_repository.getComputerById(computerId)`.
- Produces: `List<TankData> applySidemountStandIn(List<TankData> tanks, StandInSetting? setting, {required DiveMode mode})`: maps each `TankData` to `StandInCylinder` (slot = `index`, breathing = role is breathing gas, hasReadings = `startPressure != null || endPressure != null`), returns the tanks with the two changed ones carrying the new `o2Percent`/`hePercent`, `role` name and `roleSource: TankRoleSource.sidemountStandIn.name`; returns `tanks` unchanged when `setting` is null or the rule returns null.

- [ ] **Step 1: Failing tests:** a new download from a computer with the setting on (Air T1, EAN22 T2, both with pressures) stores Air Left + Air Right, role source `sidemountStandIn`, and the logged switches on their own cylinders; setting off stores Air + EAN22 Back Gas; a dive whose T2 has no pressure keeps its tanks as parsed; with a default tank preset set, both cylinders still get its size (the rule runs after `applyDefaultPresetToTanks`); a download attached to a planned dive is fixed too.
- [ ] **Step 2: Run** the test file. Expected: FAIL.
- [ ] **Step 3: Implement** the adapter and the three call sites. In `_importNewDive` apply it to `tanks` after `applyDefaultPresetToTanks`. In `_updateExistingDive` apply it to the parsed `tanks` before `importProfile` (stored rows are kept by that path's contract; the sweep and re-parse fix them). In `attachToPlannedDive` apply it before `importProfile`. Load the setting once per call with `(await _repository.getComputerById(computerId))?.standInSetting`.
- [ ] **Step 4: Run** the new file and `dive_import_service_test.dart`, `dive_import_service_unused_gas_test.dart`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(dive-computer): downloads turn a stand-in gas into a sidemount pair`.

---

### Task 5: Re-download links switches by slot when the mix is shared

**Files:**
- Modify: `lib/features/dive_log/data/repositories/dive_computer_repository_impl.dart` (the existing-dive branch near 2117-2175 and the switch insert near 2349-2354)
- Test: Create `test/features/dive_log/data/repositories/dive_computer_repository_shared_mix_switch_test.dart`

**Interfaces:**
- Produces: in `importProfile`, on an existing dive with `addMissingTanks`, a switch whose parsed gas is held by two or more of this computer's claimed rows links to `tankIdsByIndex[sw.toTankIndex]` (the row matched by source index); otherwise the existing `tankIdByGas` lookup is unchanged.

- [ ] **Step 1: Failing test:** an existing dive with two stored Air cylinders (source indices 0 and 1, this computer) re-imported with switches to index 1 at 600 s and index 0 at 1200 s stores the 600 s switch on the index-1 row and the 1200 s switch on the index-0 row. A second case: a single Air plus EAN50 dive re-imported links by gas exactly as before.
- [ ] **Step 2: Run** it. Expected: FAIL (both switches land on the first Air row).
- [ ] **Step 3: Implement:** while building `tankIdByGas` from claimed rows, also count rows per mix; in the switch loop, for a non-new dive, take `tankIdsByIndex[sw.toTankIndex]` when that mix's count is above one and the index is mapped.
- [ ] **Step 4: Run** it plus `dive_computer_repository_existing_dive_source_test.dart` and `dive_computer_repository_import_attribution_test.dart`. Expected: PASS.
- [ ] **Step 5: Commit** `fix(dive-computer): a re-download keeps a sidemount pair's switches on their own cylinders`.

---

### Task 6: Re-parse applies and withdraws the rule

**Files:**
- Modify: `lib/features/dive_computer/data/services/reparse_service.dart` (`_carryOverTanks` near 1308-1385 and the role write below 1480)
- Modify: `lib/features/dive_computer/data/services/guessed_tank_role.dart` (new predicate)
- Test: Create `test/features/dive_computer/data/services/reparse_service_stand_in_test.dart` (copy `reparse_service_corrected_gas_role_test.dart`'s setup with a Uwatec-like two-gas parse)

**Interfaces:**
- Consumes: Task 4's `applySidemountStandIn`, read from `db` (the `dive_computers` row for `computerId`).
- Produces: `bool roleGuessedForStandIn(DiveTank row, TankData parsed)`: true when `parsed.roleSource == 'sidemountStandIn'`, `row.roleSource == null` and `row.tankRole == openCircuitGasRole(row.o2Percent)`.

- [ ] **Step 1: Failing tests** (setting read from the computer row):
  - Setting on, a dive stored as Air Back Gas + EAN22 Back Gas: re-parse gives Air Left + Air Right, both source `sidemountStandIn`.
  - Setting off, a dive stored as Air Left + Air Right with source `sidemountStandIn`: re-parse gives Air Back Gas + EAN22 Back Gas, sources null.
  - Setting on, cylinder 1's role set by the diver to Stage (source null): it stays Stage; cylinder 2 still takes air and Sidemount Right.
  - Setting on, cylinder 2's gas marked hand-set as EAN25: gas stays 25 and is reported kept.
- [ ] **Step 2: Run** it. Expected: FAIL.
- [ ] **Step 3: Implement:** apply the rule to `parsedTanks` right after `applyTransmitterRegistry`; in `roleIsComputers` add `TankRoleSource.fromName(existing.roleSource) == TankRoleSource.sidemountStandIn` and `roleGuessedForStandIn(existing, parsed)` for the parsed tank at that index; where the role is written for a computer-owned role, write `roleSource` from the parsed tank (the stand-in value, or null).
- [ ] **Step 4: Run** it plus `reparse_service_corrected_gas_role_test.dart` and `reparse_service_cylinder_hand_set_test.dart`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(dive-computer): re-parse applies the sidemount stand-in setting, and takes it back when it is off`.

---

### Task 7: The sweep of past dives

**Files:**
- Create: `lib/features/dive_computer/data/services/sidemount_stand_in_sweep.dart`
- Modify: `lib/core/services/change_log/change_log_scope.dart` (`ChangeLogLabels.sidemountStandIn = 'sidemount_stand_in'`), `lib/features/change_log/presentation/change_log_labels.dart` (arm), ARB key `changeLog_label_sidemountStandIn` ("Sidemount pairs from a stand-in gas"), 12 locales
- Test: Create `test/features/dive_computer/data/services/sidemount_stand_in_sweep_test.dart`

**Interfaces:**
- Consumes: Task 1 rule, Task 2 source, Task 3 setting.
- Produces: class `SidemountStandInSweep({required AppDatabase db})` with `Future<int> countQualifying(String computerId, StandInSetting setting)` and `Future<int> apply(String computerId, StandInSetting setting)` (returns dives changed). Reads this computer's cylinders: `dive_tanks.computer_id = id`, or null with `dives.computer_id = id`; skips planned dives (`is_planned`); slot = `source_tank_index ?? tank_order`; readings = start/end pressure or a pressure series row. Writes, per changed cylinder, `o2_percent`/`he_percent` unless `gasMix` is marked hand-set, and `tank_role` + `role_source = 'sidemountStandIn'` only when the stored role is computer-owned (source `sidemountStandIn`, or null and equal to `openCircuitGasRole(o2)`). Restamps the dive for sync as `bulkUpdateTankSpecs` does. All inside one `ChangeLogScope.run(source: ChangeLogSource.manual, label: ChangeLogLabels.sidemountStandIn)`.

- [ ] **Step 1: Failing tests:** three dives from the computer (one qualifying, one Air+EAN50, one single cylinder) and one from another computer: count is 1, apply changes 1 and only it; a hand-set EAN25 on cylinder 2 stays while roles change; a diver-set Stage role stays; the change log holds one operation with the label, and reverting it restores the rows.
- [ ] **Step 2: Run** it. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** it. Expected: PASS.
- [ ] **Step 5: Commit** `feat(dive-computer): fix past dives from a computer with the sidemount stand-in setting`.

---

### Task 8: The settings card, the offer after Save, Apply to past dives

**Files:**
- Modify: `lib/features/dive_computer/presentation/editing/dive_computer_settings_sitting.dart` (`DiveComputerSettings` gains `({bool on, int realSlot, int leftSlot}) standIn`; `storedDiveComputerSettings` fills it; the held write calls `setSidemountStandIn` when it changed; new `bool standInTurnedOn(EditSession<EquipmentItem> session)` read before Save: held on and stored off)
- Modify: every record literal of `DiveComputerSettings` (header star, auto-download card, clock sync card) to pass `standIn: shown.standIn`
- Create: `lib/features/dive_computer/presentation/widgets/dive_computer_stand_in_card.dart` (`DiveComputerStandInCard({required DiveComputer computer, DiveComputerSettingsControl? control, DiveComputerOperations? operations})`: a `SwitchListTile` keyed `dive_computer_stand_in`, then, while on, two dropdown rows keyed `stand_in_real_slot` and `stand_in_left_slot` ("Transmitter 1"/"Transmitter 2", "Left"/"Right"), and a `TextButton` keyed `stand_in_apply_past` that runs the sweep through `runDiveComputerOperation`, shown only when the stored setting is on)
- Create: `lib/features/dive_computer/presentation/widgets/stand_in_sweep_offer.dart` (`Future<void> offerStandInSweep(BuildContext context, {required String computerId, required StandInSetting setting, required SidemountStandInSweep sweep})`: counts; at zero shows nothing; else a dialog "Fix {count} past dives from this computer?" with Fix and Not now; on Fix applies and shows a snackbar "{count} dives fixed")
- Modify: `lib/features/dive_computer/presentation/widgets/dive_computer_controls.dart` (card after the clock sync card, always shown)
- Modify: `lib/features/equipment/presentation/editing/gear_item_sitting_host.dart` (read `standInTurnedOn` before the write, offer after it when mounted, best effort via `logFailure`)
- Modify: ARB, 12 locales: `diveComputer_standIn_title` "Sidemount with a stand-in gas", `diveComputer_standIn_subtitle` "For a computer with no sidemount mode. On a dive with two close mixes, the other cylinder takes the real gas.", `diveComputer_standIn_realGas` "Real gas is on", `diveComputer_standIn_transmitter1Side` "Transmitter 1 is", `diveComputer_standIn_transmitter` "Transmitter {number}", `diveComputer_standIn_left` "Left", `diveComputer_standIn_right` "Right", `diveComputer_standIn_applyPast` "Apply to past dives", `diveComputer_standIn_offerTitle` "Fix past dives?", `diveComputer_standIn_offerBody` plural "Fix {count} past dives from this computer?", `diveComputer_standIn_fix` "Fix", `diveComputer_standIn_notNow` "Not now", `diveComputer_standIn_fixed` plural "{count} dives fixed", `diveComputer_standIn_noneToFix` "No past dives to fix"
- Test: Create `test/features/dive_computer/presentation/widgets/dive_computer_stand_in_card_test.dart` (harness of `dive_computer_controls_clock_sync_test.dart`)

**Interfaces:**
- Consumes: Task 3 setter and `standInSetting`, Task 7 sweep.

- [ ] **Step 1: Failing tests:** the card shows the switch off and no picks by default; turning it on in an open card holds `standIn.on == true` and shows both picks at Transmitter 1 / Left; choosing Transmitter 2 holds `realSlot: 1`; Back to stored releases the change; Apply to past dives is absent while stored off, present while stored on; `offerStandInSweep` with count 0 shows no dialog, with count 3 shows "Fix 3 past dives from this computer?" and Fix calls `apply`.
- [ ] **Step 2: Run** it. Expected: FAIL.
- [ ] **Step 3: Implement** all files and strings; `flutter gen-l10n`.
- [ ] **Step 4: Run** it plus `dive_computer_controls_clock_sync_test.dart`, `dive_computer_controls_auto_download_test.dart`, `dive_computer_controls_test.dart`, `test/l10n`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(dive-computer): a sidemount stand-in gas setting on the computer's page`.

---

### Task 9: Make sidemount pair on the cylinders card

**Files:**
- Create: `lib/features/dive_log/presentation/widgets/dive_detail/editing/sidemount_pair_sheet.dart` (`Future<({String realTankId, String leftTankId})?> showSidemountPairSheet(BuildContext context, {required SidemountPair pair, required String Function(DiveTank) nameOf, ({String realTankId, String leftTankId})? initial})`: two segmented choices naming the two cylinders as the card does, Apply and Cancel)
- Modify: `lib/features/dive_log/presentation/widgets/dive_detail/editing/dive_tanks_card_editor.dart` (a `TextButton.icon` keyed `make_sidemount_pair` beside the reassign button, shown when `sidemountPairOf(tanks, mode)` is non-null; defaults from the dive computer's `standInSetting` mapped by `sourceTankIndex` when both tanks are that computer's slots 0 and 1, else first tank real and left; applies `withSidemountPair` through `setTanks(_session, ...)`)
- Modify: ARB, 12 locales: `diveLog_tank_makeSidemountPair` "Make sidemount pair", `diveLog_tank_sidemountSheetTitle` "Sidemount pair", `diveLog_tank_sidemountRealGas` "Real gas is in", `diveLog_tank_sidemountLeft` "Left cylinder", `diveLog_tank_sidemountApply` "Apply"
- Test: add to `test/features/dive_log/presentation/widgets/dive_detail/editing/dive_tanks_card_test.dart`

**Interfaces:**
- Consumes: Task 1 `sidemountPairOf`, `withSidemountPair`; `diveComputerByIdProvider` for the defaults.

- [ ] **Step 1: Failing tests:** an Air + EAN22 Back Gas dive shows the button; Apply with the defaults holds Cylinder 2 at 21% and roles Left/Right, sitting dirty, and Save marks cylinder 2's gas hand-set; an Air + EAN50 dive shows no button; an Air Left + Air Right dive shows no button; choosing Cylinder 2 as real gas copies 22% onto cylinder 1.
- [ ] **Step 2: Run** the test file. Expected: FAIL.
- [ ] **Step 3: Implement**; `flutter gen-l10n`.
- [ ] **Step 4: Run** it plus `test/l10n`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(dive-log): make a sidemount pair from a dive's cylinders card`.

---

### Task 10: What reads the corrected dive

**Files:**
- Test: add to `test/core/deco/gas_switch/gas_switch_efficiency_analyzer_test.dart` and to the tank configuration classifier's test under `test/features/insights/domain/tank_configuration/`
- Modify only if a test fails: `lib/core/deco/gas_switch/gas_switch_efficiency_analyzer.dart`, the classifier

- [ ] **Step 1: Tests:** an Air/Air dive with alternating switches and a deco obligation yields no late or missed switch rows (`notEvaluated` or empty windows); two cylinders Sidemount Left + Sidemount Right classify as `TankConfiguration.sidemount`.
- [ ] **Step 2: Run** them. Expected: PASS (if one fails, fix the reader so a switch between one gas's cylinders is never assessed, and re-run).
- [ ] **Step 3: Commit** `test(dive-log): a sidemount pair on one gas reads as sidemount and raises no switch findings`.

---

### Task 11: User guide and final checks

**Files:**
- Modify: `docs/user/dive-computer.md` (under "Your computer's page": a "Sidemount on a computer without a sidemount mode" subsection: the workaround, the setting, the picks, what qualifies, Apply to past dives, the cylinders card action, turning it off)

- [ ] **Step 1:** Write the section.
- [ ] **Step 2:** `dart format .`, `flutter analyze` (no issues), `python3.14 scripts/checks/check_docs_links.py`.
- [ ] **Step 3:** Run every test file this plan added or changed, by path.
- [ ] **Step 4: Commit** `docs(dive-computer): sidemount with a stand-in gas`.
