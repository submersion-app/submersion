# New Buddy From a Picker Search Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** "Add New Buddy" in the buddy pickers opens the new-buddy page with the search text as the name, and the dive edit picker puts the created buddy on the dive through the role sheet.

**Architecture:** The pickers pass a `NewBuddySeed` as the `/buddies/new` route extra, the path Import from contacts already uses. The dive edit sheet (`_BuddySelectionSheet`) reuses its own `_showRoleSelectorForBuddy` on the buddy the page pops.

**Tech Stack:** Flutter, go_router, Riverpod, flutter_test.

**Spec:** `docs/design/specs/2026-12-06-buddy-picker-search-prefill-design.md`

## Global Constraints

- The seed name is the search field's text, trimmed; empty after trimming means no seed (blank form, as today).
- The prefilled name is a change (cancelling asks "Discard changes?"); no new non-dirtying path.
- Button label stays `buddies_picker_addNew` ("Add New Buddy"); no new l10n strings.
- No change to the media people-tag picker or the buddy list page.

## Review Focus

- A search of only spaces: expect a blank form (no seed). Task 2 test.
- Type then tap before the 300 ms debounce fires: expect the whole typed text. Task 2 test.
- The new-buddy page is cancelled (pops null): expect no role sheet and the search left as typed. Task 2 test.
- The role sheet is dismissed: expect the buddy created but not on the dive. Task 2 test.
- The sheet is closed while the new-buddy page is open: the auto-add must check `mounted` before using context. Covered by the `mounted` guard in Task 2 Step 3 (not reachable in a widget test without tearing the route).

---

### Task 1: `NewBuddySeed.toRouteExtra`

**Files:**
- Modify: `lib/features/buddies/presentation/editing/buddy_new_sitting.dart` (`NewBuddySeed`)
- Modify: `lib/features/buddies/presentation/pages/buddy_edit_routes.dart` (`openNewBuddy`)
- Test: `test/features/buddies/presentation/pages/buddy_detail_page_new_test.dart`

**Interfaces:**
- Produces: `Map<String, Object?> NewBuddySeed.toRouteExtra()`, the map `fromRouteExtra` reads (keys `name`, `email`, `phone`, `photo`).

- [ ] **Step 1: Write the failing test** `test('a seed survives the route extra')`: `NewBuddySeed.fromRouteExtra(const NewBuddySeed(name: 'Kai', phone: '123').toRouteExtra())` has `name == 'Kai'`, `phone == '123'`, `email == null`.
- [ ] **Step 2: Run it, expect a compile failure** (`toRouteExtra` undefined): `flutter test test/features/buddies/presentation/pages/buddy_detail_page_new_test.dart`
- [ ] **Step 3: Implement `toRouteExtra()`** and make `openNewBuddy` pass `seed?.toRouteExtra()` instead of its inline map.
- [ ] **Step 4: Run the file, expect PASS.**

### Task 2: Dive edit picker prefill and auto-add

**Files:**
- Modify: `lib/features/buddies/presentation/widgets/buddy_picker.dart` (`_BuddySelectionSheetState`, the Add New Buddy `onPressed`)
- Create test: `test/features/buddies/presentation/widgets/buddy_picker_new_buddy_test.dart`

**Interfaces:**
- Consumes: `NewBuddySeed(name:).toRouteExtra()` (Task 1).
- Produces: `Future<void> _addNewBuddy()` on the sheet state.

Test harness: a GoRouter with `/` hosting a `BuddyPicker` (as `buddy_picker_roles_test.dart` overrides `allBuddiesWithDiveCountProvider`, `allBuddiesProvider`, `allDiveRolesProvider`, `allBuddyCertificationsProvider`) and a fake `/buddies/new` route that records `state.extra` and shows two buttons: `save` pops a fixed `Buddy(id: 'new', name: 'Jane Doe')`, `cancel` pops null.

- [ ] **Step 1: Write the failing tests**
  - `'Add New Buddy passes the trimmed search as the name'`: type `'  Jane Doe '`, pump 400 ms, tap Add New Buddy; `NewBuddySeed.fromRouteExtra(extra)!.name == 'Jane Doe'`.
  - `'the name is the typed text, before the search catches up'`: type `'Jane'`, tap at once (pump 0); seed name `'Jane'`.
  - `'an empty or blank search opens a blank form'`: with no text, and with `'   '`; `extra == null`.
  - `'a created buddy opens the role sheet and Done adds them as Buddy'`: search `'Jane Doe'`, Add New Buddy, tap `save`; `find.text('Select Role for Jane Doe')` found; tap `Done`; tap the sheet's `Done` (`buddies_picker_done`); `onChanged` last value is one `BuddyWithRole` with `buddy.id == 'new'` and roles `[DiveRole.builtInBuddy()]` by id; the search field text is `''`.
  - `'dismissing the role sheet leaves the buddy off the dive'`: as above but dismiss the role sheet (tap the barrier / `Navigator.pop`); then the picker sheet's Done; `onChanged` gives an empty list.
  - `'a cancelled new buddy opens no role sheet and keeps the search'`: tap `cancel`; no `'Select Role for'` text; search field still `'Jane Doe'`.
- [ ] **Step 2: Run the file, expect the prefill and role-sheet tests to FAIL** (extra null, no role sheet).
- [ ] **Step 3: Implement `_addNewBuddy()`**: read `_searchController.text.trim()`; push `/buddies/new` with `extra: name.isEmpty ? null : NewBuddySeed(name: name).toRouteExtra()`; on a null result return; otherwise invalidate `allBuddiesProvider` and `allBuddiesWithDiveCountProvider` (as today), return if `!mounted`, clear the search the way the clear button does (controller, debounce timer, `_searchQuery`, `_debouncedQuery`, `_lastSearchResults`), then `_showRoleSelectorForBuddy(context, created, const [])`. Wire the button to it.
- [ ] **Step 4: Run the new file and the existing picker files that push `/buddies/new`, expect PASS:** `flutter test test/features/buddies/presentation/widgets/buddy_picker_new_buddy_test.dart test/features/buddies/presentation/widgets/buddy_picker_navigation_render_test.dart test/features/buddies/presentation/widgets/buddy_picker_test.dart test/features/buddies/presentation/widgets/buddy_picker_roles_test.dart`

### Task 3: Equipment location "Pick buddy" prefill

**Files:**
- Modify: `lib/features/buddies/presentation/widgets/buddy_pick_sheet.dart` (`_BuddyPickState._addBuddy`)
- Test: `test/features/buddies/presentation/widgets/buddy_pick_sheet_test.dart`

**Interfaces:**
- Consumes: `NewBuddySeed.toRouteExtra()` (Task 1). The sheet's search lives in `_search`; use `_search.trim()`.

- [ ] **Step 1: Write the failing test** `'adding from a search starts the new buddy with that name'`: using the file's `pump` with a `newBuddy:` builder that records `state.extra`; type `' Kai '`, tap `buddy_pick_add`; `NewBuddySeed.fromRouteExtra(extra)!.name == 'Kai'`. And with no search, `extra == null`.
- [ ] **Step 2: Run it, expect FAIL.**
- [ ] **Step 3: Pass the seed extra** in `_addBuddy`, as in Task 2.
- [ ] **Step 4: Run the file, expect PASS.**

### Task 4: Finish

- [ ] `dart format .`, `flutter analyze` (whole project), the test files above, then commit `feat(buddies): fill a new buddy's name from the picker search` with the code and tests by explicit path (never `test/_pr_shots/`).
- [ ] After screenshots: run `test/_pr_shots/buddy_prefill_shots_test.dart` with `--dart-define=STAGE=after`, copy the PNGs to the scratchpad, delete `test/_pr_shots/`.
