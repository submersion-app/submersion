# DIN Thread Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task (inline, no subagents). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a `din_thread` choice to regulators and first stages, shown and kept only while `connection` is `din`.

**Architecture:** `EquipmentAttributeDef` gains an optional `shownWhen` dependency. One domain function decides whether a dependency is met and drops unmet dependents; `EquipmentRepositoryImpl.saveAttributes` applies it to every full save, and the editor's form section and the detail page's spec rows read the same rule to hide the field.

**Tech Stack:** Flutter, Drift, Riverpod, ARB l10n (11 locales).

**Spec:** `docs/design/specs/2026-12-18-din-thread-design.md`

## Global Constraints

- Key `din_thread`; choice keys in this order: `g58_200`, `g58_300`, `m26x2`.
- Dependency: parent key `connection`, parent value `din`.
- English: label "DIN thread"; options `G 5/8", 200 bar`, `G 5/8", 300 bar`, `M26×2 (nitrox/O2)`.
- Every locale (ar, de, en, es, fr, he, hu, it, ja, nl, pt, zh) gets all four strings; ARB inserts anchor on `attrChoice_connection_yoke` (files are feature-grouped).
- No migration, no change to `connection`'s choices.
- Only curated attributes are subject to the rule; a custom field named `din_thread` is the diver's own and is never dropped.

## Review Focus

1. Connection switched DIN to Yoke and back to DIN within one edit: the thread is still selected (Task 4 form test).
2. A first stage saved with a thread and no `connection` row at all: the thread is not written (Task 2 repo test).
3. A custom attribute keyed `din_thread` beside Connection Yoke: kept (Task 1 unit test).
4. Re-saving an item whose stored thread was already dropped: no spurious deletion or sync pending for unrelated rows (Task 2 asserts the other rows are untouched).
5. A thread value stored by an older or foreign source that is not one of the three keys, under Connection DIN: the dropdown shows no value instead of asserting (existing choice behaviour; Task 4 test pins it for this key).

---

### Task 1: Catalog dependency and the din_thread definition

**Files:**
- Modify: `lib/features/equipment/domain/constants/equipment_attribute_catalog.dart` (class `EquipmentAttributeDef`, `_connection` area, regulator and firstStage lists)
- Create: `lib/features/equipment/domain/constants/equipment_attribute_dependency.dart`
- Test: `test/features/equipment/domain/constants/equipment_attribute_catalog_din_thread_test.dart`

**Interfaces:**
- Produces:
  - `class AttributeDependency { const AttributeDependency({required String key, required String value}); final String key; final String value; }` (in the catalog file, beside `EquipmentAttributeDef`)
  - `EquipmentAttributeDef.shownWhen` of type `AttributeDependency?`, default null
  - `EquipmentAttrKeys.connection = 'connection'`, `EquipmentAttrKeys.dinThread = 'din_thread'`
  - `bool attributeDependencyMet(EquipmentAttributeDef def, String? Function(String key) curatedTextOf)` (true when `shownWhen` is null or the parent's text equals the required value)
  - `List<EquipmentAttribute> dropUnmetDependents(List<EquipmentAttribute> attributes)` (removes curated attributes whose `defFor(key)?.shownWhen` is unmet by the curated attributes in the same list; order of the rest preserved; custom attributes untouched)

- [ ] **Step 1: Write the failing tests**
  - `regulator and first stage offer din_thread right after connection`: index of `din_thread` in `attributesFor(regulator)` and `attributesFor(firstStage)` is index of `connection` + 1; `defFor('din_thread')!.choiceKeys == ['g58_200', 'g58_300', 'm26x2']`; `shownWhen!.key == 'connection'`, `shownWhen!.value == 'din'`.
  - `din_thread is an offerable catalogue key`: `exportEquipmentAttributeKeys()['firstStage']!['din_thread'] == {'kind': 'choice', 'choices': ['g58_200', 'g58_300', 'm26x2']}`.
  - `dropUnmetDependents keeps the thread under DIN`: `[connection=din, din_thread=m26x2]` unchanged.
  - `dropUnmetDependents drops the thread under Yoke`: `[connection=yoke, din_thread=m26x2, lp_ports=4]` becomes `[connection=yoke, lp_ports=4]`.
  - `dropUnmetDependents drops the thread with no connection`: `[din_thread=g58_300]` becomes `[]`.
  - `dropUnmetDependents keeps a custom din_thread field`: `[connection=yoke, custom din_thread]` unchanged.

- [ ] **Step 2: Run** `flutter test test/features/equipment/domain/constants/equipment_attribute_catalog_din_thread_test.dart`; expected FAIL (undefined names).

- [ ] **Step 3: Implement** the interfaces above. Define `_dinThread` next to `_connection` with a doc comment citing #5808 and EN 144-3; add it after `_connection` in both type lists.

- [ ] **Step 4: Run** the test file; expected PASS. Run `test/features/equipment/data/catalogue/equipment_catalogue_contract_test.dart` with `UPDATE_EQUIPMENT_CATALOGUE_KEYS=1` once to rewrite `test/fixtures/equipment_catalogue/attribute-keys.json`, then without it; expected PASS.

- [ ] **Step 5: Commit** `feat(equipment): DIN thread attribute shown only for DIN connections`

### Task 2: Enforce the rule at save

**Files:**
- Modify: `lib/features/equipment/data/repositories/equipment_repository_impl.dart` (`saveAttributes`)
- Test: `test/features/equipment/data/repositories/equipment_attribute_dependency_save_test.dart` (setup copied from `equipment_attribute_unit_test.dart`)

**Interfaces:**
- Consumes: `dropUnmetDependents` (Task 1)

- [ ] **Step 1: Write the failing tests**
  - `a thread saved under Yoke is not written`: create a first stage with `connection=yoke, din_thread=m26x2`; `getAttributesForEquipment` has no `din_thread`.
  - `changing connection to yoke removes a stored thread`: save `din`+`m26x2`, then save `yoke`+`m26x2`; no `din_thread` row remains, `connection` is `yoke`.
  - `a thread without connection is not written`.
  - `a thread under DIN is kept`.

- [ ] **Step 2: Run** the file; expected FAIL on the first three.

- [ ] **Step 3: Implement**: in `saveAttributes`, run `dropUnmetDependents` over `desired.where((a) => a.hasContent)` before the existing normalization, and extend its doc comment with one sentence on the rule.

- [ ] **Step 4: Run** the file; expected PASS.

- [ ] **Step 5: Commit** `feat(equipment): drop a DIN thread saved without a DIN connection`

### Task 3: Labels in every locale

**Files:**
- Modify: `lib/l10n/arb/app_*.arb` (12 files), `lib/features/equipment/presentation/utils/equipment_attribute_l10n.dart`
- Generated: `lib/l10n/arb/app_localizations*.dart` via `flutter gen-l10n`
- Test: extend Task 1's test file

**Interfaces:**
- Produces: `attrLabel_din_thread`, `attrChoice_din_thread_g58_200`, `attrChoice_din_thread_g58_300`, `attrChoice_din_thread_m26x2`; `attributeLabel(l10n, 'din_thread')` and `attributeChoiceLabel(l10n, 'din_thread', <option>)` return them.

- [ ] **Step 1: Write the failing test** `din_thread has English labels`: label `DIN thread`; the three options read `G 5/8", 200 bar`, `G 5/8", 300 bar`, `M26×2 (nitrox/O2)`.
- [ ] **Step 2: Run**; expected FAIL.
- [ ] **Step 3: Implement**: insert the four keys after `attrChoice_connection_yoke` in each ARB with a python script (UTF-8, `newline=''`), add the four switch arms, run `flutter gen-l10n`. Translations of "DIN thread": de DIN-Gewinde, es Rosca DIN, fr Filetage DIN, it Filettatura DIN, nl DIN-schroefdraad, pt Rosca DIN, hu DIN-menet, ja DINネジ, zh DIN 螺纹, ar لولب DIN, he תבריג DIN. The G 5/8 options stay as in English; the M26 option translates "nitrox" where the locale has its own word (ja ナイトロックス, zh 高氧, ar نيتروكس, he נייטרוקס, de Nitrox).
- [ ] **Step 4: Run**; expected PASS. `grep` the ARB diff for unintended non-ASCII escapes.
- [ ] **Step 5: Commit** `feat(equipment): DIN thread labels in every locale`

### Task 4: Hide the field and the row unless Connection is DIN

**Files:**
- Modify: `lib/features/equipment/presentation/widgets/equipment_attribute_form_section.dart` (`build` loop), `lib/features/equipment/presentation/pages/equipment_detail_page_sections.dart` (spec-row loop at the `attributesFor` filter)
- Test: `test/features/equipment/presentation/widgets/equipment_attribute_form_section_test.dart`, `test/features/equipment/presentation/pages/equipment_detail_page_test.dart`

**Interfaces:**
- Consumes: `attributeDependencyMet` (Task 1)

- [ ] **Step 1: Write the failing tests**
  - Form: `the DIN thread field shows only while connection is din`: with `values` `{connection: yoke}` no `attr-field-din_thread`; with `{connection: din}` it is found; with none it is absent.
  - Form: `switching connection back to din keeps the chosen thread`: a stateful harness holding `values`, starting `{connection: din, din_thread: m26x2}`; pick Yoke, then DIN; the thread dropdown shows `M26×2 (nitrox/O2)`.
  - Form: `an unknown stored thread shows no value`: `{connection: din, din_thread: m26}` renders the field with the no-value label.
  - Detail: `a first stage shows its DIN thread under a DIN connection` and `hides a stored thread under yoke` (an entity built by hand with both rows).
- [ ] **Step 2: Run** both files; expected FAIL on the new tests.
- [ ] **Step 3: Implement**: in both loops, skip a def when `!attributeDependencyMet(def, (k) => <the in-scope value's valueText>)`.
- [ ] **Step 4: Run** both files; expected PASS.
- [ ] **Step 5: Commit** `feat(equipment): show the DIN thread only for a DIN connection`

### Task 5: Checks and screenshots

- [ ] `dart format .`, `flutter analyze` clean.
- [ ] Run only the changed test files by path.
- [ ] After screenshots of the first stage editor (DIN with thread, Yoke) and the detail page, light and dark not needed (no colour change); phone and desktop widths.
