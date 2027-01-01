# Dive Center Affiliation Numbers Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, in the session, with no subagents. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Record an optional number for each of a dive center's affiliations, show it on the center's page, and let any agency the app knows be an affiliation.

**Architecture:** A nullable JSON text column holds affiliation to number pairs next to the untouched `affiliations` text. One pure helper parses, cleans and encodes them, and the repository runs it on every save. The affiliation part of the header editor moves to its own widget, which reuses the certification agency picker.

**Tech Stack:** Flutter, Drift, Riverpod, ARB localization.

**Spec:** [2026-12-23-dive-center-affiliation-numbers-design.md](../specs/2026-12-23-dive-center-affiliation-numbers-design.md)

## Global Constraints

- Schema version 590 (550 until #6087 passed it), checked again against `main` and open PRs before the PR opens. Additive, no backfill. The sync floor rises to 590 (decided in review), so an app that drops the numbers cannot later erase them.
- `affiliations` is never rewritten, and "SDI/TDI" stays one choice.
- A number is at most 40 characters. The page reads `SSI #810100`, or `SSI` with no number.
- The list, table columns, map, filters and search do not show the number.
- New text goes into all 11 ARB files. No em-dashes, no emojis, no AI attribution.
- Spacing, colours and type come from `docs/developer/ui-conventions.md`.
- Run only the test files a task names. Run `dart format .` and `flutter analyze` before the push.

## Review Focus

- Stored text that is not a JSON object, or holds a number instead of a string: the center still opens (Task 1).
- `#810100` or `# 810100` typed with its own hash: the page shows one `#` (Task 1).
- A custom agency with a comma in its name: it stays one affiliation after saving (Task 4).
- An agency deselected by mistake and selected again: the number is still there (Task 4).
- Many affiliations with 40-character numbers on a 360 px phone: nothing overflows, in the editor or on the page (Tasks 4 and 5).

---

### Task 1: The numbers on the entity, and the helper that cleans them

**Files:**
- Create: `lib/features/dive_centers/domain/affiliation_numbers.dart`
- Modify: `lib/features/dive_centers/domain/entities/dive_center.dart`
- Test: `test/features/dive_centers/domain/affiliation_numbers_test.dart`

**Interfaces, produced:**
- `Map<String, String> parseAffiliationNumbers(String? stored)`: never throws.
- `Map<String, String> cleanAffiliationNumbers(Map<String, String> numbers, List<String> affiliations)`
- `String? encodeAffiliationNumbers(Map<String, String> numbers)`: null when empty.
- `DiveCenter.affiliationNumbers`, `Map<String, String>`, default `const {}`, in `copyWith` and `props`.
- `String DiveCenter.affiliationLabel(String affiliation)`

- [ ] **Step 1: Write the failing tests**

```dart
expect(parseAffiliationNumbers('{"SSI":"810100"}'), {'SSI': '810100'});
expect(parseAffiliationNumbers('{"SSI":810100}'), {'SSI': '810100'});
for (final bad in [null, '', 'x{', '[1]', '"a"', '{"SSI":null}', '{"SSI":{}}']) {
  expect(parseAffiliationNumbers(bad), isEmpty, reason: '$bad');
}
expect(
  cleanAffiliationNumbers(
    {'SSI': ' # 810100 ', 'SNSI': '#', 'PADI': ' ', 'GUE': '7'},
    ['SSI', 'SNSI', 'PADI'],
  ),
  {'SSI': '810100'},
);
expect(encodeAffiliationNumbers(const {}), isNull);
expect(parseAffiliationNumbers(encodeAffiliationNumbers({'SSI': '1'})), {'SSI': '1'});
expect(center.affiliationLabel('SSI'), 'SSI #810100');
expect(center.affiliationLabel('PADI'), 'PADI');
```

- [ ] **Step 2:** `flutter test test/features/dive_centers/domain/affiliation_numbers_test.dart`. Expected: FAIL, file not found.
- [ ] **Step 3:** Implement the three functions and the entity members. The label cleans its number, so an unsaved `#810100` also shows one hash.
- [ ] **Step 4:** Run it again. Expected: PASS.
- [ ] **Step 5:** Commit `feat(dive-centers): affiliation numbers on the center`.

### Task 2: The column, its migration and the repository

**Files:**
- Modify: `lib/core/database/tables/site_tables.dart` (`affiliationNumbers`, after `pricesAsOf`), `lib/core/database/database.dart` (version and ladder list), `migrations/ladder/rungs_v454_onward.dart`, `migrations/before_open_child_columns.dart`, `migrations/helpers/site_migrations.dart` (all under `lib/core/database/`)
- Modify: `lib/features/dive_centers/data/repositories/dive_center_repository.dart` (create, update and both row mappers)
- Modify: `lib/features/table_editor/entities/center_table_editor_entity.dart` and `_with` in `dive_center_edit_fields.dart` (pass the numbers through)
- Modify: `lib/features/agent_access/data/documents/site_documents.dart` (`affiliation_numbers`), `docs/developer/database.md`
- Modify: `lib/features/settings/presentation/conflicts/catalogue/site_trip_fields.dart` (`affiliationNumbers`, `FieldKind.shortText`) and the ARB files (`settings_conflict_field_affiliationNumbers`, "Affiliation numbers")
- Regenerate: Drift code, `flutter gen-l10n`, `dart run tool/generate_sql_column_notes.dart`
- Test: `test/core/database/migration_v590_affiliation_numbers_test.dart`, and additions to `dive_center_repository_test.dart`, `center_table_editor_entity_test.dart`, `dive_center_edit_fields_test.dart` and `center_writes_test.dart`

**Interfaces:** consumes Task 1. Produces the SQL column `affiliation_numbers TEXT` and `_assertAffiliationNumbersColumn()`.

- [ ] **Step 1: Write the failing tests**
  - Migration, modelled on `migration_v313_dive_center_closed_test.dart`: 590 is in the ladder; a v465 center upgrades with `affiliation_numbers` null; a database stamped 590 without the column gets it back; the upgraded column matches a fresh one.
  - Repository: create with `{'SSI': '#810100', 'GUE': '7'}` and affiliations `['SSI']` reads back `{'SSI': '810100'}`; an update to affiliations `['PADI']` reads back empty and stores SQL null; `searchDiveCenters` returns the numbers too.
  - Table editor: changing `phone` keeps `{'SSI': '810100'}`.
  - Edit fields: setting the name leaves `session.working.affiliationNumbers` unchanged.
  - Agent writes: a document read after an unrelated write still has `affiliation_numbers`.
- [ ] **Step 2:** Run the five files. Expected: FAIL, no such column or member.
- [ ] **Step 3:** Implement, then regenerate.
- [ ] **Step 4:** Run the five files plus `test/features/agent_access/data/resources/schema_resource_test.dart`. Expected: PASS.
- [ ] **Step 5:** Commit `feat(dive-centers): store affiliation numbers`.

### Task 3: UDDF round trip

**Files:**
- Modify: `lib/core/services/export/uddf/uddf_export_builders.dart`, `uddf_import_parsers.dart`, `lib/features/dive_import/data/services/uddf_entity_importer.dart`
- Test: `test/core/services/export/uddf/uddf_center_affiliation_numbers_round_trip_test.dart`

**Interfaces:** the XML is `<affiliationnumbers><number agency="SSI">810100</number></affiliationnumbers>` inside the center element, written only when there are numbers. The parsed center map carries `'affiliationNumbers'` as `Map<String, String>`.

- [ ] **Step 1: Write the failing tests**, modelled on `uddf_course_cost_round_trip_test.dart`: a center with `{'SSI': '810100', 'SNSI': '2141'}` comes back with both; a center without numbers writes no such element; a file with a `<number>` lacking `agency` imports its other numbers.
- [ ] **Step 2:** Run it. Expected: FAIL, the numbers come back empty.
- [ ] **Step 3:** Implement the three edits.
- [ ] **Step 4:** Run it and `uddf_entity_importer_test.dart`. Expected: PASS.
- [ ] **Step 5:** Commit `feat(dive-centers): affiliation numbers in UDDF`.

### Task 4: The editor

**Files:**
- Create: `lib/features/dive_centers/presentation/editing/dive_center_affiliations_editor.dart` (takes `diveCenterAffiliationChoices` and the chips from the header editor)
- Modify: `dive_center_header_card_editor.dart`, `dive_center_edit_fields.dart`, `lib/features/certification_agencies/presentation/widgets/agency_picker_sheet.dart`, the ARB files, `docs/user/buddies-and-dive-centers.md`
- Test: `test/features/dive_centers/presentation/editing/dive_center_affiliations_editor_test.dart`

**Interfaces, produced:**
- `class DiveCenterAffiliationsEditor extends ConsumerWidget`, `({required EditSession<DiveCenter> session})`
- `EditField<DiveCenter, String> diveCenterAffiliationNumberField(String affiliation)`: id `affiliationNumber:<affiliation>`, header card, compared by its cleaned text. One field per agency, so `FieldTextBinding` serves each text field and the session keeps a hidden field's number.
- `showAgencyPicker(..., {required String selectedId, bool offerOther = true})`
- `String affiliationNameOf(AgencyEntry agency)`: the built-in's `displayName` or the custom name, commas turned into spaces and runs of spaces joined.
- Keys: `dive-center-edit-more-agencies`, `dive-center-edit-affiliation-number-<affiliation>`
- ARB: `diveCenters_action_moreAgencies` "More agencies"; `diveCenters_field_affiliationNumber` "{agency} center number".

- [ ] **Step 1: Write the failing tests**
  - The 11 choices show in order; stored `['PADI', 'TDI']` also shows a selected TDI chip, and tapping it leaves `['PADI']`.
  - No number field without a selection; selecting SSI shows "SSI center number"; typing `810100` puts `{'SSI': '810100'}` in `session.working.affiliationNumbers`.
  - Deselect SSI, select it again: the field still reads `810100`.
  - "More agencies", then SNSI in the picker, adds `SNSI`; picking SSI when it is selected changes nothing; the picker has no Other row.
  - Adding a custom agency named `Reef, Inc` adds the one affiliation `Reef Inc`.
  - Text past 40 characters is cut at 40.
  - At 360 px wide with 12 affiliations and 40-character numbers, `tester.takeException()` is null.
- [ ] **Step 2:** Run it. Expected: FAIL, no such widget.
- [ ] **Step 3:** Implement. Chips are the 11 choices, then other selected affiliations in stored order, then an `ActionChip` with an add icon. Number fields follow the chips in the same order, `Spacing.s16` apart. The custom agency path follows `CertificationAgencyDropdown._pick`.
- [ ] **Step 4:** Run it with `dive_center_header_card_editor_test.dart` and `currency_rule_edit_dialog_agencies_test.dart`. Expected: PASS.
- [ ] **Step 5:** Update the guide's Affiliations row: any agency through More agencies, an optional number for each, shown on the chip.
- [ ] **Step 6:** Commit `feat(dive-centers): choose any agency and enter its center number`.

### Task 5: The center's page

**Files:**
- Modify: `lib/features/dive_centers/presentation/pages/dive_center_detail_page.dart:310` (chip text becomes `center.affiliationLabel(affiliation)`)
- Test: `test/features/dive_centers/presentation/pages/dive_center_detail_page_affiliations_test.dart`, using the setup in `dive_center_detail_page_closed_test.dart`

- [ ] **Step 1: Write the failing tests:** affiliations `['SSI', 'PADI']` with `{'SSI': '810100'}` show `SSI #810100` and `PADI`; at 360 px wide, 12 affiliations with 40-character numbers raise no exception.
- [ ] **Step 2:** Run it. Expected: FAIL, only `SSI` is found.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run it. Expected: PASS.
- [ ] **Step 5:** Commit `feat(dive-centers): show affiliation numbers on the center's page`.

### Task 6: Pictures and final checks

- [ ] **Step 1:** Before Task 1 touches any code, take the before pictures of the editor and the page at phone and desktop width, with a throwaway golden test in `test/_pr_shots/` that is never committed. The dev app is not launched, because it shares its container with a synced log.
- [ ] **Step 2:** After Task 5, take the after pictures the same way and look at each one, then delete the folder.
- [ ] **Step 3:** Fetch `main`, check that 590 is still free there and in open PRs, and renumber if not.
- [ ] **Step 4:** `dart format .` and `flutter analyze`. Expected: no changes left unstaged and no issues.
