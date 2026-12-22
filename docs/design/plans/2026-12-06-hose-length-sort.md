# Hose Length Sort Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Let the Equipment page sort by hose length and show each hose's length on its row while that sort is active (issue #2149).

**Architecture:** One new `EquipmentSortField.hoseLength` value, ordered in memory by `equipmentSortComparator` from the curated `hose_length_m` attribute that list reads already hydrate. A small label helper formats the length; the list passes a flag to the tiles, which show the label in place of the type word.

**Tech Stack:** Flutter, Riverpod, ARB localization.

**Spec:** `docs/design/specs/2026-12-06-hose-length-sort-design.md`

## Global Constraints

- No schema, sync, repository or query change.
- The dive gear arrangement (`EquipmentItemSortField`) is not touched.
- UI copy: "Hose Length" in English, Title Case like the sibling sort options ("Service Due"); the other 11 ARB files reuse their existing hose length field label.
- Lengths display through `formatAttributeValue` (item unit first, then the diver's short-length unit).
- No literals for colours or type styles (`docs/developer/ui-conventions.md`).

## Review Focus

- A hose whose length attribute row exists with a null `valueNum` (a unit picked, no number): treated as no length, sorts last, row shows "Hose". Test in Task 1 and Task 2.
- Descending direction: no-length items stay last, not first. Test in Task 1.
- A non-hose that somehow carries a stray `hose_length_m` row (retyped from hose): it sorts by that length like a hose; acceptable, and the label shows only for `EquipmentType.hose`. Test in Task 2.
- Older saved sort strings still decode (Name, Service Due unaffected); an unknown name falls back. Existing codec tests cover this; Task 1 adds a round-trip for `hoseLength`.
- Other sorts never show lengths on rows. Test in Task 3.

---

### Task 1: Sort field and comparator

**Files:**
- Modify: `lib/core/constants/sort_options.dart` (`EquipmentSortField`)
- Modify: `lib/core/constants/sort_options_display.dart` (localized name)
- Modify: `lib/features/equipment/domain/constants/equipment_attribute_catalog.dart` (`EquipmentAttrKeys.hoseLength = 'hose_length_m'`, used by the hose def)
- Modify: `lib/features/equipment/presentation/providers/equipment_providers.dart` (`equipmentSortComparator`)
- Modify: `lib/l10n/arb/app_*.arb` (12 files): `enum_sortField_hoseLength`
- Test: `test/features/equipment/presentation/providers/equipment_sort_test.dart`

**Interfaces:**
- Produces: `EquipmentSortField.hoseLength('Hose Length', Icons.straighten)`; `EquipmentAttrKeys.hoseLength`; `l10n.enum_sortField_hoseLength`.

- [ ] **Step 1: Write failing tests** in a `group('hoseLength', ...)`:
  - `ascending orders hoses shortest first, no-length items last by name`: hoses 0.56 m "B", 0.15 m "A", none "C hose", a non-hose "Fins" gives `[A(0.15), B(0.56), C hose, Fins]`.
  - `descending orders longest first, no-length items still last`: same input gives `[B, A, C hose, Fins]`.
  - `equal lengths fall back to name`: two 0.56 m hoses "Zed", "Abe" give `[Abe, Zed]` in both directions.
  - `a length row with no number counts as no length`: attribute with `valueNum: null, valueUnit: 'inches'` sorts with the no-length tail.
  - `hoseLength round-trips through the sort codec`: `decodeSortState(encodeSortState(SortState(field: hoseLength, ...)), EquipmentSortField.values)` equals the input.
- [ ] **Step 2: Run** `flutter test test/features/equipment/presentation/providers/equipment_sort_test.dart`; expected FAIL (no `hoseLength`).
- [ ] **Step 3: Implement.** Add the enum value after `serviceDue`. In the comparator, read `item.attrNum(EquipmentAttrKeys.hoseLength)`, cached per id like `lowerNames`; put the missing-value check beside the date one (missing last regardless of direction); primary is the length compare. Add the ARB key with a description, then `flutter gen-l10n`. Fix every exhaustive `switch` the analyzer flags (`sort_options_display.dart`).
- [ ] **Step 4: Run** the test file; expected PASS. `flutter analyze` clean.
- [ ] **Step 5: Commit** `feat(equipment): sort the Equipment page by hose length`.

### Task 2: Hose length label helper

**Files:**
- Create: `lib/features/equipment/presentation/utils/hose_length_label.dart`
- Test: `test/features/equipment/presentation/utils/hose_length_label_test.dart`

**Interfaces:**
- Produces: `String? hoseLengthLabel(EquipmentItem item, UnitFormatter units, AppLocalizations l10n)`: null unless `item.type == EquipmentType.hose` and the `hoseLength` attribute has a `valueNum`; otherwise `formatAttributeValue(attr, EquipmentAttributeCatalog.defFor(EquipmentAttrKeys.hoseLength), units, l10n)`.

- [ ] **Step 1: Write failing tests:** a 0.5588 m hose gives `22 in` for an imperial formatter and `56 cm` for a metric one (match whatever exact spacing `formatAttributeValue` produces for the same input; assert against a call to it, plus a `contains('22')` sanity check); an item unit `cm` on an imperial diver gives cm; no attribute gives null; `valueNum` null gives null; a `fins` item carrying the attribute gives null.
- [ ] **Step 2: Run**; expected FAIL (file missing).
- [ ] **Step 3: Implement** the function.
- [ ] **Step 4: Run**; expected PASS.
- [ ] **Step 5: Commit** with Task 3.

### Task 3: Rows show the length while sorted by it

**Files:**
- Modify: `lib/features/equipment/presentation/widgets/equipment_list_tile.dart` (new `final bool showHoseLength` param, default false; `_buildTrailing`'s `typeLabel` text becomes `hoseLengthLabel(...) ?? type name` when set)
- Modify: `lib/features/equipment/presentation/widgets/dense_equipment_list_tile.dart` (same param; the 80 px type column)
- Modify: `lib/features/equipment/presentation/widgets/equipment_list_content.dart` (pass `showHoseLength: ref.watch(equipmentSortProvider).field == EquipmentSortField.hoseLength` to both tiles)
- Test: `test/features/equipment/presentation/widgets/equipment_tile_hose_length_test.dart`

**Interfaces:**
- Consumes: `hoseLengthLabel` (Task 2), `EquipmentSortField.hoseLength` (Task 1).
- Produces: `EquipmentListTile.showHoseLength`, `DenseEquipmentListTile.showHoseLength`.

- [ ] **Step 1: Write failing widget tests** (follow the harness in `equipment_tile_location_test.dart` / `dense_equipment_list_tile_test.dart`):
  - `detailed tile shows the length in place of Hose when showHoseLength`: finds the label text, finds no `Hose` text.
  - `detailed tile shows Hose when showHoseLength is false`.
  - `hose without a length keeps Hose under showHoseLength`.
  - `dense tile shows the length when showHoseLength`.
- [ ] **Step 2: Run**; expected FAIL (no param).
- [ ] **Step 3: Implement** the params and the list wiring (tiles read `unitFormatterProvider` for the label).
- [ ] **Step 4: Run** the new test, `equipment_sort_test.dart`, `hose_length_label_test.dart`, `dense_equipment_list_tile_test.dart`, `equipment_list_content_test.dart`; expected PASS. `dart format .`, `flutter analyze` clean.
- [ ] **Step 5: Commit** `feat(equipment): show each hose length while sorted by it`.
