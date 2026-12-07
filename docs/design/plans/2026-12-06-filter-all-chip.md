# "All" chip on multi-select filter rows Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task (inline). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Lead every multi-select chip row in a filter sheet with an "All" chip that is ticked while the row is clear and clears the row in one tap (issue #2028).

**Architecture:** One stateless shared widget, `AllFilterChip`, placed as the first child of each row's `Wrap`. Each row passes whether it is clear and a callback that clears it through its own existing state (setState sets, draft `copyWith`, or the section's `onChanged`). No filter state, provider or repository changes.

**Tech Stack:** Flutter, Riverpod, flutter_test, gen-l10n ARB files.

**Spec:** `docs/design/specs/2026-12-06-filter-all-chip-design.md`

## Global Constraints

- New l10n key `common_filter_all`, English value "All", translated in all 11 non-en ARBs (ar de es fr he hu it ja nl pt zh); run `flutter gen-l10n` after every ARB has its translation.
- The chip never changes what a filter matches; it only empties the row's own selection.
- On rows with an extra "unset" chip (water type "Not recorded", role "Not set", location "No location") the chip is ticked only when that chip is off too, and clears it too.
- Tapping the chip while ticked does nothing.
- Single-select rows and rows outside filter sheets are untouched.

## Review Focus

- A stale selection (a tag or place since deleted or archived, still held in the filter): "All" must still read unticked and clear it. The chip reads the held state, never the visible chips; Task 2's tag test seeds a held id with no matching tag to pin this.
- A row that renders nothing (no tags, no places, no choice fields): no lone "All" chip appears. Each row adds the chip inside its existing `Wrap`, after its existing empty-return; tests in Task 2 and 4 pin the empty case for one row each.
- Duplicate ids in an imported filter (equipment ids twice): clearing empties the list fully. The clear writes an empty list, never removes by value.
- Keyed tests that count `FilterChip`s in a row (`findsNWidgets`) break when a chip is added. Grep each touched widget's tests for `find.byType(FilterChip)` counts and update them in the owning task.
- Pinned `find.text('All')` assertions in sheets that already show an "All" chip (equipment owner "All", media type "All") now match two widgets. Use `find.byKey` for the new chip in tests; check the existing ones still pass.

---

### Task 1: `AllFilterChip` shared widget and its string

**Files:**
- Create: `lib/shared/widgets/all_filter_chip.dart`
- Modify: `lib/l10n/arb/app_*.arb` (12 files), regenerated `lib/l10n/arb/app_localizations*.dart`
- Test: `test/shared/widgets/all_filter_chip_test.dart`

**Interfaces:**
- Produces: `class AllFilterChip extends StatelessWidget { const AllFilterChip({super.key, required bool selected, required VoidCallback onClear}); }`, label `context.l10n.common_filter_all`. Each placement passes its own `key` (`ValueKey('<row>_all')`) for tests.

- [ ] **Step 1: Write the failing tests** (`all_filter_chip_test.dart`, pumped under a `MaterialApp` with `AppLocalizations` delegates and `locale: Locale('en')`):
  - `shows All, ticked when selected` : `FilterChip.selected == true`, `find.text('All')` finds one.
  - `tapping it while unticked calls onClear once` : counter == 1.
  - `tapping it while ticked does nothing` : counter == 0.
  - `uses the French label` with `locale: Locale('fr')`: `find.text('Tous')`.
- [ ] **Step 2: Run** `flutter test test/shared/widgets/all_filter_chip_test.dart`. Expected: FAIL, file does not exist.
- [ ] **Step 3: Add the key** `common_filter_all` beside `common_action_*` keys in `app_en.arb` with an `@` description ("Leading chip of a multi-select filter row; ticked when the row filters nothing, tapping it clears the row"), and translations: ar الكل, de Alle, es Todos, fr Tous, he הכול, hu Összes, it Tutti, ja すべて, nl Alle, pt Todos, zh 全部 (check each against the locale's existing `*_filter_all` values and match them). Then `flutter gen-l10n`.
- [ ] **Step 4: Implement** `AllFilterChip`: a `FilterChip` whose `onSelected: (on) { if (on) onClear(); }`.
- [ ] **Step 5: Run** the test file. Expected: PASS.
- [ ] **Step 6: Commit** `feat(shared): add an All chip for multi-select filter rows`.

### Task 2: Site filter sheet (site type, tags)

**Files:**
- Modify: `lib/features/dive_sites/presentation/widgets/site_filter_sheet.dart` (`_buildSiteTypeSection`, `_buildTagSection`)
- Test: `test/features/dive_sites/presentation/widgets/site_filter_sheet_test.dart`

**Interfaces:**
- Consumes: `AllFilterChip` (Task 1). Keys `ValueKey('site_filter_type_all')`, `ValueKey('site_filter_tag_all')`.

- [ ] **Step 1: Write the failing tests** in a new `group('All chip (issue #2028)')`, reusing `classificationContainer`:
  - `leads the site type row, ticked with no type chosen`: the All chip's left edge equals the row's left; `selected == true`.
  - `clears chosen types in one tap`: filter `siteTypeIds: {'wreck','lake'}`; All unticked; tap it; the Wreck and Lake chips read unselected; Apply; `container.read(siteFilterProvider).siteTypeIds` is empty.
  - Same pair for tags (`tagIds: {'site-tag'}`).
  - `a held tag with no chip still unticks All`: `tagIds: {'gone'}`; All unticked; tap, Apply; `tagIds` empty.
  - `no All chip when there are no site tags`: only the dive-scoped tag; `find.byKey(ValueKey('site_filter_tag_all'))` finds nothing.
- [ ] **Step 2: Run** the test file. Expected: the new tests FAIL.
- [ ] **Step 3: Implement**: first child of each `Wrap` is `AllFilterChip(selected: _siteTypeIds.isEmpty, onClear: () => setState(() => _siteTypeIds = {}))`, likewise `_tagIds`.
- [ ] **Step 4: Run** the test file and `site_filter_sheet_query_test.dart`, `site_filter_sheet_location_test.dart`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(dive-sites): All chip on the site type and tag filters`.

### Task 3: Dive Refine rows

**Files:**
- Modify: `lib/features/dive_log/presentation/widgets/weekday_filter_selector.dart`, `refine/groups/refine_conditions_group.dart` (water type), `refine/groups/refine_people_group.dart` (my role), `refine/groups/refine_organization_group.dart` (tags), `refine/groups/refine_gas_equipment_group.dart` (`_TankChips`, equipment)
- Test: the matching files under `test/features/dive_log/presentation/widgets/refine/groups/` (`refine_conditions_group_test.dart`, `refine_small_groups_test.dart` for people and organization, `refine_gas_equipment_group_test.dart`, `refine_date_group_test.dart`) and the weekday selector's own test if present (`grep -rl WeekdayFilterSelector test/`).

**Interfaces:**
- Consumes: `AllFilterChip`.
- Keys: `kRefineWaterTypeAllChipKey`, `kRefineRoleAllChipKey`, `kRefineTagAllChipKey`, `kRefineEquipmentAllChipKey` as top-level `const ValueKey<String>`s beside each group's existing keys; `WeekdayFilterSelector.allChipKey`; `_TankChips` takes `required Key allChipKey`, with `kRefineTankConfigAllChipKey` and `kRefineTankExtrasAllChipKey`.

- [ ] **Step 1: Write the failing tests** via `pumpGroup`, one pair per row: ticked when clear; tapping it from a populated draft empties that field and leaves other fields alone. Exact clears:
  - Weekdays: `weekdays: [1, 3]` to `[]`.
  - Water type: `waterTypes: [WaterType.salt], noWaterType: true` gives All unticked; tap gives `waterTypes` empty and `noWaterType` null. Also `noWaterType: true` alone gives All unticked.
  - My role: `diverRoleIds: ['buddy'], noRoleOnly: true` to empty and null; `noRoleOnly: true` alone gives unticked.
  - Tags: `tagIds: ['t1']` to `[]`.
  - Tank configuration and tank extras: each to `[]`, the other untouched.
  - Equipment: `equipmentIds: ['e1', 'e1']` to `[]`.
- [ ] **Step 2: Run** the touched test files. Expected: new tests FAIL.
- [ ] **Step 3: Implement** each row's chip as the first `Wrap` child, clearing through the row's existing write path (`write(d.copyWith(waterTypes: const [], clearNoWaterType: true))`, `widget.onChanged(d.copyWith(diverRoleIds: const [], clearNoRoleOnly: true))`, `onChanged(const [])` in `_TankChips` and `WeekdayFilterSelector`). Selected: the field is empty and its unset flag is not true.
- [ ] **Step 4: Run** the touched test files plus `refine_panel_test.dart` and `refine_panel_layout_test.dart`; fix any chip-count assertions per Review Focus. Expected: PASS.
- [ ] **Step 5: Commit** `feat(dive-log): All chip on the Refine multi-select rows`.

### Task 4: Equipment filter (choice attributes, location)

**Files:**
- Modify: `lib/features/equipment/presentation/widgets/equipment_choice_attribute_filter.dart`, `equipment_location_filter_section.dart`
- Test: `test/features/equipment/presentation/widgets/equipment_choice_attribute_filter_test.dart`, the location section's test (`grep -rl EquipmentLocationFilterSection test/`), `equipment_filter_sheet_test.dart`

**Interfaces:**
- Consumes: `AllFilterChip`. Keys `ValueKey('equipment_filter_attr_${def.key}_all')`, `ValueKey('equipment_filter_location_all')`.

- [ ] **Step 1: Write the failing tests:**
  - Choice attribute: with a condition on one field and another field's condition present, tapping that field's All emits the list without that field's condition and with the other kept, in catalog order. Ticked for a field with no condition.
  - Location: `locationNames: {'Garage'}, noLocation: true` gives unticked; tap calls `onChanged({}, false)`. `noLocation: true` alone gives unticked. No places and `noLocation` false: section (and its chip) absent.
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement.** Choice: add a `_clear(String key)` that reuses the `_toggle` rebuild with an empty choice set (drop that field's condition). Location: `AllFilterChip(selected: locationNames.isEmpty && !noLocation, onClear: () => onChanged(const {}, false))`.
- [ ] **Step 4: Run** the files plus `equipment_filter_sheet_test.dart`, `equipment_filter_sheet_query_test.dart`, `equipment_filter_sheet_tags_test.dart` and any dive filter test pumping `EquipmentChoiceAttributeFilter` (`grep -rl EquipmentChoiceAttributeFilter test/`). Expected: PASS.
- [ ] **Step 5: Commit** `feat(equipment): All chip on the attribute and location filters`.

### Task 5: Media library filter (tags, attached to)

**Files:**
- Modify: `lib/features/media/presentation/widgets/media_library_filter_sheet.dart` (tags), `media_library_attachment_filter_section.dart`
- Test: the attachment section's test (`grep -rl MediaLibraryAttachmentFilterSection test/`, create `test/features/media/presentation/widgets/media_library_attachment_filter_section_test.dart` if none) and the sheet's tag test (`grep -rl "media_filter_tag_" test/`)

**Interfaces:**
- Consumes: `AllFilterChip`. Keys `ValueKey('media_filter_tag_all')`, `ValueKey('media_filter_attached_all')`.

- [ ] **Step 1: Write the failing tests:** attachment: `selected: {MediaAttachmentKind.values.first}` gives unticked, tap calls `onChanged({})`; empty gives ticked. Tags: a held tag gives unticked, tap then apply gives a filter with no tag ids.
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement** as in Task 2 (`setState(() => _tagIds = {})`, `onChanged(const {})`).
- [ ] **Step 4: Run** the files. Expected: PASS.
- [ ] **Step 5: Commit** `feat(media): All chip on the tag and attached-to filters`.

### Task 6: Pre-dive session filter (checklist, status)

**Files:**
- Modify: `lib/features/pre_dive/presentation/widgets/pre_dive_session_filter_sheet.dart`
- Test: its test (`grep -rl PreDiveSessionFilterSheet test/`)

**Interfaces:**
- Consumes: `AllFilterChip`. Keys `ValueKey('pre_dive_filter_checklist_all')`, `ValueKey('pre_dive_filter_status_all')`.

- [ ] **Step 1: Write the failing tests:** each row: ticked when clear; with a held checklist name or status, tap then apply gives an empty set for that field and leaves the other.
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement** with `setState(() => _templateNames = {})` and `setState(() => _statuses = {})`.
- [ ] **Step 4: Run.** Expected: PASS.
- [ ] **Step 5: Commit** `feat(pre-dive): All chip on the checklist and status filters`.

### Finish

- [ ] `dart format .`, `flutter analyze` clean, `test/architecture/` guards are run by the pre-push hook (a new `lib/shared/widgets/` file).
- [ ] After screenshots with the same throwaway golden as the before shots; delete `test/zz_shots/` before committing.
