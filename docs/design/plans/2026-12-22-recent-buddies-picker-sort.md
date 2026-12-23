# Last Dive Picker Sort Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, in the current session. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The Select Buddies sheet can list the most recent buddies first, and remembers the chosen order per diver.

**Architecture:** The order reuses `BuddySortField.lastDive` and its existing sort. The picker shows it as one flat section. The choice is a new field on `ListArrangements`, stored in a nullable `diver_settings` column that syncs under the existing arrangement clock.

**Tech Stack:** Flutter, Riverpod, Drift, ARB localizations.

**Spec:** [2026-12-22-recent-buddies-picker-sort-design.md](../specs/2026-12-22-recent-buddies-picker-sort-design.md)

## Global Constraints

- The sheet opens on Dive Count when nothing is saved or the value is unknown.
- Menu order: Dive Count, Name, Last Dive. Every option is stored as `<field>:descending`; for Name, `descending` is A to Z in this codebase.
- No existing row is rewritten, and the minimum compatible schema version does not move.
- Schema version 463, renumbered on merge if main has passed it.
- New strings exist in `app_en.arb` and all 11 translations.
- Styling comes from `docs/developer/ui-conventions.md`, never literals.
- Run only the test files written or changed, by path.

## Review Focus

- A long name on a 320 px phone beside a date, which is wider than a dive count: no overflow (Task 3).
- A new diver whose buddies have no dives, sorted by Last Dive: A to Z, no dates, no error (Tasks 2 and 3).
- Changing the sort while a search is active: the results reorder and the query stays (Task 3).
- A selected buddy in Last Dive order keeps the check mark and role chip (Task 3).
- Switching diver: the sheet follows the other diver's saved order (Task 1).

---

### Task 1: Save the picker's sort per diver

**Files:**
- Modify: `lib/core/database/tables/diver_settings_tables.dart`, `lib/core/database/database.dart`, `lib/core/database/migrations/ladder/rungs_v454_onward.dart`, `lib/core/database/migrations/helpers/list_arrangement_migrations.dart`
- Modify: `lib/core/services/sync/sync_fact_groups.dart`
- Modify: `lib/features/settings/domain/list_arrangements.dart`, `lib/features/settings/data/repositories/list_arrangement_columns.dart`, `lib/features/settings/presentation/providers/list_arrangement_writes.dart`
- Modify: `lib/features/settings/presentation/conflicts/catalogue/diver_settings_fields.dart`, `lib/l10n/arb/app_*.arb`
- Modify: `lib/features/buddies/presentation/providers/buddy_providers.dart`
- Test: `test/core/database/migration_v463_buddy_picker_sort_test.dart` (new), and the existing arrangement tests under `test/features/settings/`

**Interfaces:**
- Produces: `DiverSettings.buddyPickerSort` (`buddy_picker_sort TEXT`, nullable), `ListArrangements.buddyPickerSort` (`String?`), `SettingsNotifier.setBuddyPickerSort(SortState<BuddySortField>)`, and `buddyPickerSortProvider` as a read-only `Provider<SortState<BuddySortField>>`.

- [ ] **Step 1: Write the failing tests**
  - Migration, shaped like `migration_v458_dive_detail_order_customised_test.dart`: 463 is in the ladder, the floor did not move, an upgrade from 462 adds the column reading null, `beforeOpen` heals a database at 463 without it, and a stored `lastDive:descending` survives both.
  - Repository round trip: `buddyPickerSort: 'lastDive:descending'` in `saved`.
  - Setter: after `setBuddyPickerSort(lastDive)`, `a.buddyPickerSort == 'lastDive:descending'` and `a.buddySort` is unchanged.
  - Provider: reads the saved value, ignores `buddySort`, gives `diveCount:descending` for null and for `'bogus:descending'`, and follows a diver switch.
  - Conflict label: `label('buddyPickerSort', 'lastDive:descending')` reads as the Last Dive label and direction.
- [ ] **Step 2: Run them and see them fail**
- [ ] **Step 3: Implement**, following every place `buddyListSort` appears. Add the column to `_valueColumns`, so the v463 rung calls `_assertListArrangementColumns()` and the existing backstop covers it. Conflict label in English: "Buddy picker sort".
- [ ] **Step 4: Regenerate** Drift code, localizations and `tool/generate_sql_column_notes.dart`
- [ ] **Step 5: Run the tests and see them pass**
- [ ] **Step 6: Commit** `feat(buddies): save the buddy picker's sort per diver`

### Task 2: One flat list for the Last Dive order

**Files:**
- Modify: `lib/features/buddies/domain/services/buddy_picker_sections.dart`
- Test: `test/features/buddies/domain/services/buddy_picker_sections_test.dart`, `test/features/buddies/presentation/providers/buddy_providers_test.dart`

**Interfaces:**
- Produces: `buildBuddyPickerSections(..., bool flat = false)`. When true it returns a single `PickerAllSection` holding `ordered` untouched.
- Produces, in `buddy_providers.dart`: `List<BuddyWithDiveCount> orderBuddiesForPicker(List<BuddyWithDiveCount> buddies, SortState<BuddySortField> sort)`, favorites first except for `lastDive`.

- [ ] **Step 1: Write the failing tests**
  - Sections: `flat: true` with a favorite and a linked group gives `['all: fav,maria,ana,bo,javier']`.
  - Order: a favorite last dived in August comes after a non-favorite from December for `lastDive`, and before them for `diveCount` and `name`. Buddies without dives are last, A to Z. Equal dates are A to Z.
- [ ] **Step 2: Run them and see them fail**
- [ ] **Step 3: Implement both**
- [ ] **Step 4: Run them and see them pass**
- [ ] **Step 5: Commit** `feat(buddies): order the picker by last dive without pinning favorites`

### Task 3: Sort menu and last dive date in the sheet

**Files:**
- Create: `lib/features/buddies/presentation/widgets/buddy_picker_sort_menu.dart`
- Modify: `lib/features/buddies/presentation/widgets/buddy_picker.dart`
- Modify: `docs/user/buddies-and-dive-centers.md`
- Test: `test/features/buddies/presentation/widgets/buddy_picker_sort_menu_test.dart` (new), `test/features/buddies/presentation/widgets/buddy_picker_test.dart`, `test/features/buddies/presentation/widgets/buddy_picker_shop_sections_test.dart`

**Interfaces:**
- Consumes: everything Tasks 1 and 2 produce.
- Produces: `BuddyPickerSortMenu({required BuddySortField current, required ValueChanged<BuddySortField> onSelected})`.

- [ ] **Step 1: Write the failing tests**
  - Menu: shows `Sort: Dive Count`; opening it lists the three options in order with only the current one marked selected; tapping one reports it.
  - Sheet: picking Last Dive reorders to newest first, drops the Favorites header and the shop section, and saves `lastDive:descending`. Rows show `units.formatDate(lastDiveAt)` and no dive count. A buddy with no dives shows neither.
  - Sheet: Dive Count and Name still show the dive count and the Favorites header.
  - The Review Focus lines assigned to this task.
  - The menu in German and Spanish at 320 px has no overflow.
- [ ] **Step 2: Run them and see them fail**
- [ ] **Step 3: Implement.** The menu's button keeps the look of the current `TextButton.icon`, plus a drop-down arrow. The date's screen reader text is "Last Dive" (`buddies_stat_lastDive`) followed by the date.
- [ ] **Step 4: Run them and see them pass**
- [ ] **Step 5: Describe the three orders in the user guide's buddy picker section**
- [ ] **Step 6: Commit** `feat(buddies): choose the buddy picker's sort from a menu`

## Finish

`dart format .`, `flutter analyze`, the changed test files, then the after screenshots.
