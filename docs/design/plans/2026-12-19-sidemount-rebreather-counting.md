# Sidemount Rebreather Counting Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline in one session. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Count a rebreather dive whose linked rebreather item is sidemount-mounted under a new Sidemount rebreather Configuration row, with a matching Refine chip and `tankConfig` value, and show the mount on the dive detail (issue #5785).

**Architecture:** One shared predicate in the equipment domain says "this item is a sidemount rebreather"; the gear figure and a new seventh SQL-function argument both use its constants, so counting and drawing agree. The classifier gains a `sidemountRebreather` base; every label, chip and query value follows the enum.

**Tech Stack:** Flutter, Dart, Drift (SQLite custom functions), Riverpod, ARB l10n (12 locales).

**Spec:** `docs/design/specs/2026-12-19-rebreather-mount-design.md`

## Global Constraints

- No schema change, no new column, no migration rung.
- A dive is a sidemount rebreather dive only when the classifier's existing rebreather test passes (mode CCR or SCR, or a Diluent or Oxygen supply cylinder) AND a linked item matches the rule below.
- The rule: an item the dive's gear figure draws on its own, that is a root of `GearTree.build` (a link with no `via_equipment_id`, or whose `via_equipment_id` names an item not on the dive), of type `rebreather`, whose curated (`is_custom = 0`) attribute `mount_configuration` has `value_text = 'sidemount'`. Any one such item is enough. `equipment.parent_equipment_id` (installed in) is not read, as the dive figure does not read it.
- Correction (final review, PR #5955): this plan first excluded installed children and every assembly part, which copied the equipment-set figure instead of the dive figure. The rule above is the corrected one; the task text below keeps the original wording where it names the replaced tests.
- Every Refine chip and `tankConfig` value matches exactly the dives its card row counts. `rebreather` excludes sidemount rebreather dives.
- Every new ARB key is added to all 12 locale files with a real translation, inserted next to a neighbouring key of the same feature group. `info_*_body` strings are at most 2 sentences in every locale.
- No em-dashes anywhere (code, comments, ARB values, commits).
- Colours, type and spacing come from the APIs in `docs/developer/ui-conventions.md`.
- Run only the test files this plan names, by path; never a folder or the suite.

## Review Focus

- A custom attribute named `mount_configuration` set to `sidemount` must not count (Task 3 test `custom attribute row does not count`).
- A sidemount rebreather item attached as a part of an assembly that is on the dive must not count, while an orphaned part and an item installed in another item do count, matching the dive figure (Task 3 tests `assembly part does not count`, `orphaned assembly part counts`, `installed child linked to the dive counts`).
- A sidemount rebreather item on a plain OC dive with no rebreather cylinder leaves the classification unchanged (Task 2 test and Task 3 test `oc dive with item stays single`).
- Changing an item's mount from back to sidemount reclassifies existing dives with no dive edit: the SQL reads attributes live, and `kTankConfigurationTables` lists the equipment tables (Task 3 test `kTankConfigurationTables lists the equipment tables`).
- A dive with two rebreather items (back and sidemount) counts as sidemount rebreather and the detail row lists both mounts (Task 3 test `back and sidemount rebreathers count as sidemount rebreather`, Task 5 test `two rebreathers list both mounts`).

---

### Task 1: Shared sidemount rebreather predicate

**Files:**
- Modify: `lib/features/equipment/domain/constants/equipment_attribute_catalog.dart` (add `EquipmentAttrKeys.mountConfiguration`)
- Create: `lib/features/equipment/domain/services/rebreather_mount.dart`
- Modify: `lib/features/equipment/figure/domain/figure_placement.dart:84,108-115,482` (use the new key constant and predicate)
- Test: `test/features/equipment/domain/services/rebreather_mount_test.dart`

**Interfaces:**
- Produces:
  - `EquipmentAttrKeys.mountConfiguration = 'mount_configuration'`
  - `const String kSidemountMountChoice = 'sidemount';`
  - `bool isSidemountRebreather(EquipmentType type, Map<String, String?> attributes)`
  - `List<String> rebreatherMountsOf(Iterable<GearLink> gear)`: distinct `mount_configuration` choice keys of top-level (`link.isTopLevel`), uninstalled (`item.parentEquipmentId == null`) rebreather items, in gear order, curated attributes only (`item.attrText`).

- [ ] **Step 1: Write the failing tests**

```dart
test('a rebreather with sidemount mount is a sidemount rebreather', () {
  expect(isSidemountRebreather(EquipmentType.rebreather,
      {'mount_configuration': 'sidemount'}), isTrue);
});
test('back, chest and unset are not', () {
  for (final v in ['back', 'chest', null]) {
    expect(isSidemountRebreather(EquipmentType.rebreather,
        {'mount_configuration': v}), isFalse);
  }
});
test('another type with the same value is not', () {
  expect(isSidemountRebreather(EquipmentType.bcd,
      {'mount_configuration': 'sidemount'}), isFalse);
});
test('rebreatherMountsOf lists distinct mounts of top-level rebreathers', () {
  // gear: rebreather back, rebreather sidemount, rebreather back again,
  // rebreather sidemount via an assembly (viaEquipmentId set),
  // rebreather chest installed in another item (parentEquipmentId set),
  // rebreather with a CUSTOM mount_configuration attribute only,
  // a bcd.
  expect(rebreatherMountsOf(gear), ['back', 'sidemount']);
});
```

- [ ] **Step 2: Run to verify they fail**

Run: `flutter test test/features/equipment/domain/services/rebreather_mount_test.dart`
Expected: FAIL, `isSidemountRebreather` not defined.

- [ ] **Step 3: Implement** the key, the constant, both functions, and switch `FigurePlacement.contributesSidemountRig` and the rebreather case of `forType` to `EquipmentAttrKeys.mountConfiguration` and `isSidemountRebreather`; delete `_mountConfiguration` (keep it in `variantAttributeSets` through the new key).

- [ ] **Step 4: Run the new test and the figure tests**

Run: `flutter test test/features/equipment/domain/services/rebreather_mount_test.dart test/features/equipment/figure/domain/figure_placement_test.dart test/features/equipment/figure/domain/figure_composer_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit** `feat(equipment): share the sidemount rebreather rule`

### Task 2: Classifier base `sidemountRebreather`

**Files:**
- Modify: `lib/features/insights/domain/tank_configuration/tank_configuration.dart` (enum value after `rebreather`; `TankConfigurationDive.hasSidemountRebreather`, `bool`, default `false`)
- Modify: `lib/features/insights/domain/tank_configuration/tank_configuration_classifier.dart` (`_base`; `_breathingOnly` copies the flag)
- Test: `test/features/insights/domain/tank_configuration/tank_configuration_classifier_test.dart`

**Interfaces:**
- Produces: `TankBaseConfiguration.sidemountRebreather`; `TankConfigurationDive({..., bool hasSidemountRebreather = false})`.

- [ ] **Step 1: Write the failing tests** in a new group `sidemount rebreather (issue #5785)`, giving the local `classify` helper a `bool sidemountRebreather = false` parameter:
  - `ccr with a sidemount rebreather item` gives base `sidemountRebreather`.
  - `scr with a sidemount rebreather item` gives `sidemountRebreather`.
  - `oc with a diluent cylinder and the item` gives `sidemountRebreather`.
  - `ccr without the item` gives `rebreather`.
  - `oc single back gas with the item` gives `singleBackmount`.
  - `oc sidemount pair with the item` gives `sidemount`.
  - `extras are unchanged`: ccr with the item plus a bailout cylinder breathed on a switch has the same extras as without the item.

- [ ] **Step 2: Run to verify they fail**

Run: `flutter test test/features/insights/domain/tank_configuration/tank_configuration_classifier_test.dart`
Expected: FAIL (no `sidemountRebreather`).

- [ ] **Step 3: Implement**: in `_base`, the rebreather branch returns `dive.hasSidemountRebreather ? sidemountRebreather : rebreather`. Fix the resulting exhaustive-switch error in `tank_configuration_labels.dart` by adding the label (Task 4 adds the ARB key; until then this task adds the English ARB key so the build compiles, Task 4 adds the other 11 locales).

- [ ] **Step 4: Run to verify they pass** (same command). Expected: PASS.

- [ ] **Step 5: Commit** `feat(insights): a sidemount rebreather base configuration`

### Task 3: SQL functions read the linked rebreather

**Files:**
- Modify: `lib/features/insights/data/tank_configuration_sql.dart` (`_argumentsSql` gains a seventh argument; both functions `AllowedArgumentCount(7)`; `_classify` passes `hasSidemountRebreather: arguments[6] == 1`; `kTankConfigurationTables` adds `'dive_equipment'`, `'equipment'`, `'equipment_attributes'`)
- Test: `test/features/insights/data/tank_configuration_sql_test.dart`

**Interfaces:**
- Consumes: `EquipmentAttrKeys.mountConfiguration`, `kSidemountMountChoice` (Task 1); `hasSidemountRebreather` (Task 2).
- Produces: the seventh argument, an `EXISTS (SELECT 1 FROM dive_equipment de JOIN equipment e ON e.id = de.equipment_id JOIN equipment_attributes a ON a.equipment_id = e.id WHERE de.dive_id = $dive.id AND de.via_equipment_id IS NULL AND e.parent_equipment_id IS NULL AND e.type = 'rebreather' AND a.attr_key = 'mount_configuration' AND a.is_custom = 0 AND a.value_text = 'sidemount')`, with the key, choice and `EquipmentType.rebreather.name` interpolated from constants.

- [ ] **Step 1: Write the failing tests** in a new group `sidemount rebreather (issue #5785)`, with helpers `insertEquipment(id, type, {parent})`, `insertAttr(equipmentId, key, value, {custom = false})`, `linkGear(diveId, equipmentId, {via})`, and `expectClassified` gaining `bool sidemountRebreather = false` that it passes to the direct classifier:
  - `ccr dive with a sidemount rebreather linked` is `sidemountRebreather` by SQL and directly.
  - `back mounted rebreather stays rebreather`.
  - `custom attribute row does not count`: same key and value with `is_custom = 1` gives `rebreather`.
  - `assembly part does not count`: linked with `via_equipment_id` set gives `rebreather`.
  - `installed child linked to the dive counts` (corrected from `installed child does not count`): item with `parent_equipment_id` set gives `sidemountRebreather`.
  - `orphaned assembly part counts`: linked with `via_equipment_id` naming an item not on the dive gives `sidemountRebreather`.
  - `oc dive with item stays single`: OC, one back gas, item linked, gives `singleBackmount`.
  - `back and sidemount rebreathers count as sidemount rebreather`: two linked items, one of each, gives `sidemountRebreather`.
  - `kTankConfigurationTables lists the equipment tables`: contains all three names.

- [ ] **Step 2: Run to verify they fail**

Run: `flutter test test/features/insights/data/tank_configuration_sql_test.dart`
Expected: FAIL.

- [ ] **Step 3: Implement** per Interfaces.

- [ ] **Step 4: Run the SQL test, the parity test and the query test**

Run: `flutter test test/features/insights/data/tank_configuration_sql_test.dart test/features/insights/data/tank_configuration_parity_test.dart test/features/dive_log/query/dive_query_tank_configuration_test.dart test/features/insights/data/repositories/insights_repository_tank_configuration_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit** `feat(insights): count sidemount rebreather dives from the linked rebreather`

### Task 4: Labels, card info term, Refine chip, chip and row parity

**Files:**
- Modify: `lib/features/insights/presentation/formatters/tank_configuration_labels.dart`
- Modify: `lib/features/insights/presentation/widgets/tank_configuration_card.dart` (`_info` takes the stats and adds a Sidemount rebreather `InfoEntry` when `baseCounts[sidemountRebreather] > 0`, like the deco gas term)
- Modify: `lib/features/dive_log/presentation/widgets/refine/groups/refine_gas_equipment_group.dart:33-41` (`_tankConfigurationOptions` adds `sidemountRebreather` right after `sidemount`)
- Modify: all 12 `lib/l10n/arb/app_*.arb`, then regenerate l10n
- Test: `test/features/insights/presentation/formatters/tank_configuration_labels_test.dart`, `test/features/insights/presentation/widgets/tank_configuration_card_test.dart`, `test/features/dive_log/presentation/widgets/refine/groups/refine_gas_equipment_group_test.dart`, `test/features/insights/data/tank_configuration_parity_test.dart`

**Interfaces:**
- Produces ARB keys (English):
  - `insights_gas_tankConfig_sidemountRebreather`: `Sidemount rebreather`
  - `info_insights_tankConfig_sidemountRebreatherBody`: `Counts rebreather dives whose rebreather, in the dive's equipment, is set to a sidemount mount. Other rebreather dives count under Rebreather.`

- [ ] **Step 1: Write the failing tests**:
  - labels: `sidemountRebreather` labels as `Sidemount rebreather`.
  - card: `shows the sidemount rebreather row` with stats `{sidemountRebreather: 3}`; `explains sidemount rebreather in the info sheet when counted` (term present), and absent when the count is 0.
  - Refine: `tank configuration chips include Sidemount rebreather after Sidemount` (order of chip labels).
  - parity: a CCR dive with a linked sidemount rebreather; the card's `sidemountRebreather` count is 1, the `sidemount` count is 0, and the dive list filtered by `tankConfigurations: [sidemountRebreather]` returns exactly that dive while `[sidemount]` and `[rebreather]` do not.

- [ ] **Step 2: Run to verify they fail**

Run: `flutter test test/features/insights/presentation/formatters/tank_configuration_labels_test.dart test/features/insights/presentation/widgets/tank_configuration_card_test.dart test/features/dive_log/presentation/widgets/refine/groups/refine_gas_equipment_group_test.dart test/features/insights/data/tank_configuration_parity_test.dart`
Expected: FAIL.

- [ ] **Step 3: Implement**; add both keys to all 12 ARB files with translations; `flutter gen-l10n`.

- [ ] **Step 4: Run the four tests plus the l10n guards for the new strings**

Run: the Step 2 command, then `flutter test` on each `test/l10n/*_test.dart` file that guards new values (list them with `ls test/l10n` and run them by path).
Expected: PASS.

- [ ] **Step 5: Commit** `feat(insights): show Sidemount rebreather on the card and in Refine`

### Task 5: Dive detail Rebreather mount row

**Files:**
- Modify: `lib/features/dive_log/presentation/widgets/dive_detail/dive_detail_details_section.dart:83-86` (a `DiveDetailRow` after the Dive mode row)
- Modify: all 12 ARB files (one key), regenerate l10n
- Test: `test/features/dive_log/presentation/widgets/dive_details_section_copy_test.dart` (or a new `dive_detail_rebreather_mount_row_test.dart` beside it if that file's harness does not fit)

**Interfaces:**
- Consumes: `rebreatherMountsOf` (Task 1); `attributeChoiceLabel(l10n, EquipmentAttrKeys.mountConfiguration, key)`.
- Produces ARB key `diveLog_detail_label_rebreatherMount`: `Rebreather mount`.
- Row shown only when `dive.diveMode` is CCR or SCR and `rebreatherMountsOf(dive.gear)` is non-empty; value is the labels joined with `, `.

- [ ] **Step 1: Write the failing tests**:
  - `ccr dive with a sidemount rebreather shows Rebreather mount: Sidemount`.
  - `two rebreathers list both mounts`: back and sidemount give `Back mount, Sidemount`.
  - `oc dive hides the row` even with the item linked.
  - `ccr dive with no rebreather item hides the row`.

- [ ] **Step 2: Run to verify they fail.** Expected: FAIL.

- [ ] **Step 3: Implement**; add the key to all 12 ARB files; `flutter gen-l10n`.

- [ ] **Step 4: Run to verify they pass.** Expected: PASS.

- [ ] **Step 5: Commit** `feat(dive-log): show the rebreather mount on the dive detail`

### Task 6: Whole-change checks

- [ ] `dart format .` then `flutter analyze` with no issues.
- [ ] Run the files under `test/architecture/` that guard new `lib/` files, by path (the new `rebreather_mount.dart`).
- [ ] Grep the diff for U+2014 and for non-ASCII added outside ARB files; fix any.
- [ ] After screenshots (see the build-feature Screenshots section): Insights Gas page card with the new row and its info sheet, the Refine chip row, and the dive detail row; light, phone and desktop.
