# Naked Gauge Mount Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Instruments (SPG, gauges) offer Mount = Naked; dive computers and compasses do not.

**Architecture:** A second catalog definition for instruments reuses the key `mount` with an in-order superset of the shared choices. The key-only lookup (`defFor('mount')`) is pinned to that superset, and the agent write validator checks choices against the item type's own definition.

**Tech Stack:** Flutter, Dart, flutter_test, ARB localization (12 app locales).

**Spec:** `docs/design/specs/2026-12-06-naked-gauge-mount-design.md`

## Global Constraints

- Choice key: `naked`. Instrument Mount choices, in order: `['wrist', 'console', 'hud', 'naked']`.
- Computer and compass Mount choices stay `['wrist', 'console', 'hud']`.
- String key `attrChoice_mount_naked`; English value "Naked". Translate in the sense "bare on the hose, without a boot or console", never the personal sense.
- No database migration; stored values are untouched.
- No em-dashes anywhere, including ARB descriptions.

## Review Focus

- An agent write of `mount: naked` on a dive computer: refused with the computer's own three choices named (Task 2).
- The active-filter label for a saved Mount = Naked condition: shows "Naked", not the raw key (Task 1, via `defFor`).
- A naked instrument on the diver figure: console zone first, same as console (Task 1).
- Existing items with Mount = Console or blank: unchanged in every view (covered by the existing catalog and figure tests staying green).
- A locale with no translation: generated l10n staleness check fails the push, so every ARB file gets the key (Task 3).

---

### Task 1: Catalog definition, key-only lookup, figure variant

**Files:**
- Modify: `lib/features/equipment/domain/constants/equipment_attribute_catalog.dart` (new `_instrumentMount` beside `_mount`, used in `EquipmentType.instrument`; `_byKey` pins `'mount'`)
- Modify: `lib/features/equipment/figure/domain/figure_placement.dart` (`variantAttributeSets` gains `{_mount: 'naked'}`)
- Test: `test/features/equipment/domain/equipment_attribute_catalog_test.dart`
- Test: `test/features/equipment/figure/domain/figure_placement_test.dart`

**Interfaces:**
- Produces: `EquipmentAttributeCatalog.attributesFor(EquipmentType.instrument)` Mount def with `choiceKeys == ['wrist','console','hud','naked']`; `EquipmentAttributeCatalog.defFor('mount')!.choiceKeys` equal to the same list.

- [ ] **Step 1: Write the failing tests**

In the catalog test, a group `mount attribute (issue #1808)`:
- `test('an instrument offers Naked after the shared mounts')`: the `mount` def from `attributesFor(EquipmentType.instrument)` has `choiceKeys` `['wrist', 'console', 'hud', 'naked']`.
- `test('a computer and a compass keep the three shared mounts')`: for each type, the `mount` def's `choiceKeys` is `['wrist', 'console', 'hud']`.
- `test('a lookup by key alone resolves to the full list')`: `defFor('mount')!.choiceKeys` is `['wrist', 'console', 'hud', 'naked']`, and each type's list is an in-order prefix of it.

In the figure test: `test('a naked instrument hangs where a console does')`: `FigurePlacement.forType(EquipmentType.instrument, attributes: {'mount': 'naked'})` has `zones.first == FigureZone.console` and `piecesFor(FigureZone.console) == ['computer_console_front']`.

- [ ] **Step 2: Run them; the catalog tests fail (no `naked`), the figure test passes already (default path)**

Run: `flutter test test/features/equipment/domain/equipment_attribute_catalog_test.dart test/features/equipment/figure/domain/figure_placement_test.dart`

- [ ] **Step 3: Implement**

`static const _instrumentMount = EquipmentAttributeDef(key: 'mount', kind: AttributeKind.choice, choiceKeys: ['wrist', 'console', 'hud', 'naked']);` with a doc comment saying why (bare SPG on the hose, issue #1808, and that it must stay an in-order superset of `_mount`). Replace `_mount` with `_instrumentMount` in the instrument list. In `_byKey`, add a final entry `_instrumentMount.key: _instrumentMount` after the loops, commented as the key-only lookup's pin. Add `{_mount: 'naked'}` to `variantAttributeSets` after `hud`.

- [ ] **Step 4: Run Step 2's command; all pass**

- [ ] **Step 5: Commit** `feat(equipment): naked mount choice for instruments`

### Task 2: Agent writes check the type's own choices

**Files:**
- Modify: `lib/features/agent_access/data/writes/families/equipment_item_rules.dart` (`attributeProblem`)
- Create: `test/features/agent_access/data/writes/families/equipment_item_rules_mount_test.dart`

**Interfaces:**
- Consumes: Task 1's defs. `attributeProblem(Object parsed, EquipmentType type) -> String?`, where `parsed` is a JSON string of attribute objects (`key`, `value_text`).

- [ ] **Step 1: Write the failing tests**

- `naked is accepted on an instrument`: `attributeProblem('[{"key":"mount","value_text":"naked"}]', EquipmentType.instrument)` is null.
- `naked is refused on a dive computer, naming its own choices`: same with `EquipmentType.computer` returns `'attributes: mount takes one of wrist, console, hud.'`.
- Same refusal for `EquipmentType.compass`.

- [ ] **Step 2: Run; the computer and compass tests fail (validator reads the pinned superset)**

Run: `flutter test test/features/agent_access/data/writes/families/equipment_item_rules_mount_test.dart`

- [ ] **Step 3: Implement**: in `attributeProblem`, take the def for the choice and unit checks from `ofType` (first def whose key matches) instead of `defFor(key)`; keep `defFor`/`isSystemKey` for the system-key check.

- [ ] **Step 4: Run Step 2's command; all pass**

- [ ] **Step 5: Commit** `fix(agent-access): check attribute choices against the item type`

### Task 3: Label in every locale

**Files:**
- Modify: `lib/l10n/arb/app_*.arb` (the 12 app locales): `attrChoice_mount_naked` after `attrChoice_mount_hud`
- Modify: `lib/features/equipment/presentation/utils/equipment_attribute_l10n.dart`: `'mount_naked' => l10n.attrChoice_mount_naked`
- Regenerate: `flutter gen-l10n`
- Test: `test/features/equipment/domain/equipment_attribute_catalog_test.dart`

- [ ] **Step 1: Failing test** `every instrument Mount choice has a label`: for each choice of the instrument's `mount` def, `attributeChoiceLabel(l10n, 'mount', option)` is not `option`, and `attributeChoiceLabel(l10n, 'mount', 'naked') == 'Naked'`.
- [ ] **Step 2: Run; fails on `naked`**
- [ ] **Step 3: Add the ARB entries (English with an `@` description), the switch arm, and run `flutter gen-l10n`**
- [ ] **Step 4: Run; passes. Also run `flutter analyze`.**
- [ ] **Step 5: Commit** `feat(equipment): translate the naked mount`

### Task 4: Equipment catalogue contract fixture

**Files:**
- Modify: `test/fixtures/equipment_catalogue/attribute-keys.json` (regenerated)

- [ ] **Step 1: Run** `UPDATE_EQUIPMENT_CATALOGUE_KEYS=1 flutter test test/features/equipment/data/catalogue/equipment_catalogue_contract_test.dart`
- [ ] **Step 2: Check the diff is only `naked` added to the instrument's `mount` choices; rerun without the variable; passes**
- [ ] **Step 3: Commit** `test(equipment): naked mount in the catalogue key contract`

### Task 5: Verify and screenshots

- [ ] `dart format .`, `flutter analyze`, and the test files above by path.
- [ ] After shots with the throwaway golden (`test/_pr_shots/`, never committed), then delete that folder.
