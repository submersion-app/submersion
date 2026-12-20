# Dive Computer Item Merge Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline in this session. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Merge any Dive Computer items (hand-added or downloaded) from the Equipment list, the Dive Computers page and a computer's gear page, keeping the item the diver picks.

**Architecture:** Pure survivor rules decide which registrations merge and which items fold. A data service composes the existing `DiveComputerMergeRepository.mergeComputers` and `EquipmentItemFold`, adding a synced rebind of the surviving registration to the kept item and a name and notes mirror. One item-based sheet replaces the registration-based one, and every entry point opens it.

**Tech Stack:** Flutter, Riverpod (`core/providers/provider.dart`), Drift, the app's sync layer (`SyncRepository.markRecordPending`), ARB localisation (12 locales).

**Spec:** `docs/design/specs/2026-12-18-dive-computer-item-merge-design.md`

## Global Constraints

- Dive computers only: every item merged is type `computer`.
- An item qualifies when it is type `computer`, belongs to the active diver, and is not Wanted unless a registration stands behind it.
- Every write is staged for sync; follow `setAutoDownloadDisabled` (write the column and `updatedAt`, then `markRecordPending(entityType: 'diveComputers', ...)`, then `SyncEventBus.notifyLocalChange()`).
- No whole-sequence transaction: each step commits on its own.
- New files 200 to 400 lines, none over 800; `equipment_list_content.dart` gets only the action's wiring.
- UI colours, spacing and type from `docs/developer/ui-conventions.md`.
- New strings in all 12 ARB files under `lib/l10n/arb/`, then `flutter gen-l10n`. No em-dashes in any copy.
- Tests run by file path only, never a folder.

## Review Focus

1. Three items where the kept one is hand-added and the other two are registered: both registrations merge, the survivor is rebound to the kept item, both twins end up folded, and no fold is attempted on an item `mergeComputers` already deleted. Test in Task 2.
2. A selection mixing another diver's shared computer or a Wanted hand-added item: the Equipment Merge action is disabled, and the service throws `ArgumentError` with nothing written. Tests in Tasks 1, 2 and 5.
3. The picker on a hand-added item when the diver has no other computer item: the existing empty message shows, no sheet opens. Test in Task 4.
4. Thirty items checked at phone width: the sheet scrolls with no overflow. Test in Task 3.
5. A kept item with a long two-line name and a registration with no serial: the row wraps, shows "No serial number", no overflow. Test in Task 3.

---

### Task 1: Survivor rules

**Files:**
- Create: `lib/features/dive_computer/domain/services/computer_item_merge_rules.dart`
- Test: `test/features/dive_computer/domain/services/computer_item_merge_rules_test.dart`

**Interfaces:**
- Consumes: `defaultSurvivor(List<DiveComputer>)` from `dive_computer_merge_rules.dart`.
- Produces:
  - `typedef MergeCandidate = ({String itemId, List<DiveComputer> computers});`
  - `class ComputerItemMergePlan { final String keepItemId; final String? survivorComputerId; final List<String> duplicateComputerIds; final List<String> foldItemIds; }` (const constructor, all named required except `survivorComputerId`).
  - `ComputerItemMergePlan planComputerItemMerge({required List<MergeCandidate> candidates, required String keepItemId})`: throws `ArgumentError` when `keepItemId` is not a candidate, or there is nothing to merge (fewer than two distinct items and fewer than two registrations).
  - `String defaultKeptItemId(List<MergeCandidate> candidates)`: the item holding `defaultSurvivor` of all registrations, else the first candidate.
  - `bool computerItemQualifies({required EquipmentItem item, required bool hasRegistration, required String? activeDiverId})`.

- [ ] **Step 1: Write the failing tests**

`planComputerItemMerge`:
- `keeps a registered item: its registration survives, the other folds` (items A[c1], B[c2], keep A gives survivor c1, duplicates [c2], fold [B]).
- `keeps a hand-added item: the newest registration survives` (A[], B[c2 older], C[c3 newer], keep A gives survivor c3, duplicates [c2], fold [B, C]).
- `two hand-added items fold with no registration` (A[], B[], keep B gives survivor null, duplicates [], fold [A]).
- `one item with two registrations merges them and folds nothing` (A[c1, c2], keep A gives duplicates of length 1, fold []).
- `kept item with two registrations picks defaultSurvivor among its own` (A[c1, c2 favourite], B[c3 newest], keep A gives survivor c2).
- `throws when keep is not a candidate` and `throws for one item with one registration`.

`defaultKeptItemId`: favourite registration's item wins; all hand-added gives the first.

`computerItemQualifies`: regulator false; another diver's item false; Wanted hand-added false; Wanted with registration true; `activeDiverId` null true.

- [ ] **Step 2: Run** `flutter test test/features/dive_computer/domain/services/computer_item_merge_rules_test.dart`; expected FAIL (file missing).
- [ ] **Step 3: Implement** the four declarations. Duplicates are every registration across candidates except the survivor, in candidate order; fold items are every candidate except the kept one.
- [ ] **Step 4: Run** the same test; expected PASS.
- [ ] **Step 5: Commit** `feat(dive-computer): survivor rules for merging computer items`.

### Task 2: Merge service

**Files:**
- Modify: `lib/features/dive_log/data/repositories/dive_computer_merge_repository.dart` (add `affectedDiveIds`; `countAffectedDives` returns its length)
- Create: `lib/features/dive_computer/data/services/dive_computer_item_merge.dart`
- Test: `test/features/dive_computer/data/services/dive_computer_item_merge_test.dart`

**Interfaces:**
- Consumes: Task 1; `DiveComputerMergeRepository.mergeComputers`; `EquipmentItemFold.fold`; `DiveComputerRepository.getComputersForEquipment(String)`.
- Produces:
  - `Future<Set<String>> DiveComputerMergeRepository.affectedDiveIds({required String survivorId, required List<String> duplicateIds})` (today's `countAffectedDives` body, returning the set).
  - `class DiveComputerItemMergeResult { final String keptItemId; final List<String> foldedItemIds; final String? survivorComputerId; final List<String> mergedComputerIds; }`
  - `class DiveComputerItemMerge` with constructor `({DiveComputerMergeRepository? computerMerge, EquipmentItemFold? itemFold, DiveComputerRepository? computers, SyncRepository? syncRepository})` and:
    - `Future<DiveComputerItemMergeResult> merge({required List<String> itemIds, required String keepItemId})`
    - `Future<int> countAffectedDives({required List<String> itemIds, required String keepItemId})`

- [ ] **Step 1: Write the failing tests** on `setUpTestDatabase()` / `tearDownTestDatabase` (as `equipment_item_fold_test.dart` and `dive_computer_merge_repository_test.dart` do):
  - `keeping the hand-added item rebinds the registration and folds the twin`: the registration's `equipment_id` is the kept item, the twin row is gone, a service record on the twin is now on the kept item, a `diveComputers` sync record is pending.
  - `keeping the downloaded item folds the hand-added one into it`.
  - `the registration takes the kept item's name and notes` (kept named "Perdix", twin "Shearwater Research Perdix 2 Ti": the computer's name is "Perdix", notes equal the kept item's notes after the fold).
  - `three items, hand-added kept, merges both registrations` (Review Focus 1): one `dive_computers` row left, bound to the kept item, both twins deleted, no error from a fold of an already deleted twin.
  - `two hand-added items fold with no registration touched`.
  - `one item with two registrations merges them and keeps the item`.
  - `items of two divers throw ArgumentError and write nothing` (Review Focus 2); `a non-computer item throws`; `a missing item throws StateError`.
  - `a dive the diver took the twin off stays off the kept item, also after relinkOrphanedSources` (#4846: tombstone `dive|twin` in `deletion_log`, merge keeping the hand-added item, run `DiveComputerRepository().relinkOrphanedSources()`, the dive has no `dive_equipment` row for the kept item).
  - `countAffectedDives counts registration dives and the folded items' gear dives once each`.
- [ ] **Step 2: Run** `flutter test test/features/dive_computer/data/services/dive_computer_item_merge_test.dart`; expected FAIL.
- [ ] **Step 3: Implement.** `merge` order:
  1. Load each item's `equipment` row and registrations. Validate type `computer`, one `diverId` across items, else `ArgumentError`. Missing row: `StateError`.
  2. `planComputerItemMerge`.
  3. If `duplicateComputerIds` is not empty: `mergeComputers(survivorId, duplicateIds)`.
  4. If a survivor exists and its `equipment_id` differs from `keepItemId`: write `equipment_id` and `updatedAt`, then `markRecordPending('diveComputers')`.
  5. For each `foldItemIds` entry whose `equipment` row still exists (`mergeComputers` may have folded it): `fold(fromId, intoId: keepItemId)`. If it returns false, throw `StateError`.
  6. If a survivor exists: re-read the kept item and write its `name` and `notes` to the survivor when they differ, staged as in step 4.
  7. `SyncEventBus.notifyLocalChange()`; return the result.

  `countAffectedDives`: `affectedDiveIds` when there are duplicates, unioned with `SELECT DISTINCT dive_id FROM dive_equipment WHERE equipment_id IN (foldItemIds)`.
- [ ] **Step 4: Run** the new test plus `flutter test test/features/dive_log/data/repositories/dive_computer_merge_repository_test.dart`; expected PASS.
- [ ] **Step 5: Commit** `feat(dive-computer): merge service for dive computer items`.

### Task 3: Item merge sheet and its strings

**Files:**
- Create: `lib/features/dive_computer/presentation/providers/dive_computer_item_merge_providers.dart`
- Create: `lib/features/dive_computer/presentation/widgets/dive_computer_item_merge_sheet.dart`
- Modify: the 12 `lib/l10n/arb/app_*.arb` files, then `flutter gen-l10n`
- Test: `test/features/dive_computer/presentation/widgets/dive_computer_item_merge_sheet_test.dart`

**Interfaces:**
- Consumes: Task 2; `ComputerItem` from `device_item_providers.dart`; `serialNumbersConflict`; `allDiveComputerConnectionsProvider`; `connectionLabel`.
- Produces:
  - `final diveComputerItemMergeProvider = Provider<DiveComputerItemMerge>`.
  - `Future<DiveComputerItemMergeResult> runComputerItemMerge(WidgetRef ref, {required List<String> itemIds, required String keepItemId})`: calls the service, then refreshes `diveComputerNotifierProvider`, and invalidates `allDiveComputersProvider`, `favoriteDiveComputerProvider`, `possibleDuplicateComputersProvider`, `computersForDiveProvider`, `allEquipmentProvider`, `divesProvider` and `diveListNotifierProvider`.
  - `class DiveComputerItemMergeSheet extends ConsumerStatefulWidget` with `static Future<DiveComputerItemMergeResult?> show(BuildContext, List<ComputerItem> items)`.
  - Keys: `merge_keep_<itemId>`, `merge_confirm`, `merge_affected_dives`, `merge_serial_warning`.
- New ARB keys (English copy fixed here; translate for the other 11):
  - `diveComputer_merge_itemsIntro`: "{count} items will become one. Dives, service history, documents and photos move to the item you keep, and the other items are deleted."
  - `diveComputer_merge_recordsIntro`: "This computer has {count} records for the same device. They will become one, and its dives, profiles and download history are kept."
  - `diveComputer_merge_keepItemLabel`: "Keep this item"
  - `diveComputer_merge_addedByHand`: "Added by hand"
  - `diveComputer_merge_recordCount`: "{count} records"
  - `diveComputer_merge_itemAffectedDives`: "{count, plural, =0{No dives are linked to the other items.} =1{1 dive will move to the item you keep.} other{{count} dives will move to the item you keep.}}"
  - `diveComputer_merge_itemsSnackbar`: "{count, plural, =1{1 item merged into {name}} other{{count} items merged into {name}}}"

- [ ] **Step 1: Write the failing widget tests** (override `diveComputerItemMergeProvider` with a fake that records calls and returns 84 from `countAffectedDives`):
  - `lists each item with its serial, dives or Added by hand`.
  - `defaults to the item holding the default survivor`.
  - `a hand-added item can be kept`: tap `merge_keep_hand`, then `merge_confirm`; the fake got `keepItemId: 'hand'` and the sheet pops with the result.
  - `recounts affected dives when the kept item changes`.
  - `warns when the registrations report different serials`.
  - `a single item with two records shows the records intro and one row`.
  - `a failed merge keeps the sheet open and shows the error`.
  - `thirty items scroll without overflow at phone width` (Review Focus 4).
  - `a long name and no serial wrap without overflow` (Review Focus 5).
- [ ] **Step 2: Run** `flutter test test/features/dive_computer/presentation/widgets/dive_computer_item_merge_sheet_test.dart`; expected FAIL.
- [ ] **Step 3: Implement** the strings, `flutter gen-l10n`, the provider file and the sheet. The sheet has the old sheet's layout: one Keep radio per item, the subtitle built as in `_subtitleFor` from the item's newest registration, plus `recordCount` when there are two or more, and `addedByHand` when there are none.
- [ ] **Step 4: Run** the test; expected PASS.
- [ ] **Step 5: Commit** `feat(dive-computer): item-based merge sheet`.

### Task 4: Dive computer entry points

**Files:**
- Modify: `lib/features/dive_computer/presentation/widgets/dive_computer_merge_actions.dart`
- Modify: `lib/features/dive_computer/presentation/pages/device_list_page.dart` (`_startMerge`)
- Modify: `lib/features/dive_computer/presentation/widgets/dive_computer_section.dart` (`_ConnectCard` gets a Merge button and the page's operations)
- Delete: `lib/features/dive_computer/presentation/widgets/dive_computer_merge_sheet.dart` and `test/.../dive_computer_merge_sheet_test.dart`, plus ARB keys nothing references any more (`intro`, `gearNote`, `keepLabel`, `affectedDives`, `snackbar` if unused; check with grep)
- Test: `test/features/dive_computer/presentation/pages/device_list_page_merge_test.dart`, `test/features/dive_computer/presentation/widgets/dive_computer_controls_merge_test.dart`, `test/features/dive_computer/presentation/widgets/dive_computer_section_merge_test.dart` (new)

**Interfaces:**
- Consumes: Task 3.
- Produces: `Future<bool> mergeComputerItems(BuildContext context, WidgetRef ref, List<ComputerItem> items, {String? currentItemId})`. It opens the sheet, shows `itemsSnackbar`, and calls `pushReplacement('/equipment/<kept>')` when `currentItemId` was folded. `Future<bool> showComputerItemMergePicker(BuildContext, WidgetRef, String itemId, {List<DiveComputer> sameSerial = const []})` lists the diver's other qualifying computer items (same-serial ones first), then calls `mergeComputerItems` with both.

- [ ] **Step 1: Write the failing tests**:
  - Device list: `merging a hand-added item with a downloaded one opens the sheet` (the item `hand` has no computers; this was the silent cancel).
  - Controls: `the picker lists hand-added items`, and `the banner opens the sheet with the items behind the duplicates`.
  - Banner, single-item case: `a duplicate behind the same item opens the records sheet`.
  - Section: `a hand-added item offers Merge`; `with no other computer item the picker shows the empty message` (Review Focus 3).
- [ ] **Step 2: Run** each file by path; expected FAIL.
- [ ] **Step 3: Implement.** The device list builds `ComputerItem`s from `computerItemsProvider` for the checked ids and opens the sheet whenever two or more are checked. The banner maps the duplicate registrations to their items. The controls' Merge and the Connect card call `showComputerItemMergePicker`, gated through `runDiveComputerOperation` with the page's operations. `DiveComputerSection` passes them to the card, as it does to `DiveComputerControls`. Delete the old sheet and its now-unused keys.
- [ ] **Step 4: Run** the three test files plus `test/features/dive_computer/presentation/pages/device_list_page_test.dart`; expected PASS.
- [ ] **Step 5: Commit** `feat(dive-computer): every merge entry point opens the item sheet`.

### Task 5: Equipment list Merge

**Files:**
- Create: `lib/features/equipment/presentation/widgets/equipment_bulk_merge.dart`
- Modify: `lib/features/equipment/presentation/widgets/equipment_list_content.dart` (`_bulkActions` adds the action)
- Test: `test/features/equipment/presentation/widgets/equipment_bulk_merge_test.dart`

**Interfaces:**
- Consumes: Task 4's `mergeComputerItems`; Task 1's `computerItemQualifies`.
- Produces: `BulkAction equipmentMergeAction({required BuildContext context, required WidgetRef ref, required List<EquipmentItem> equipment, required Set<String> Function() selectedIds, required String? activeDiverId, required VoidCallback onMerged})` with `id: 'merge'`, `icon: Icons.merge_type`, label `diveComputer_list_selection_mergeTooltip`, `minCount: 2`.

- [ ] **Step 1: Write the failing tests**:
  - `Merge is enabled for two owned computer items`.
  - `Merge is disabled when a regulator is checked`.
  - `Merge is disabled for another diver's shared computer` (Review Focus 2).
  - `Merge is disabled for a Wanted hand-added computer`.
  - `Merge opens the sheet and ends the selection`.
- [ ] **Step 2: Run** the file; expected FAIL.
- [ ] **Step 3: Implement.** `isEnabled` checks every checked item with `computerItemQualifies`. Registrations come from `computerItemsProvider`; `onInvoke` gets the checked `ComputerItem`s and calls `mergeComputerItems`. The list file adds one entry to `_bulkActions`.
- [ ] **Step 4: Run** the file plus `test/features/equipment/presentation/widgets/equipment_list_content_test.dart`; expected PASS.
- [ ] **Step 5: Commit** `feat(equipment): Merge dive computers from the Equipment list`.

### Task 6: Finish

- [ ] `dart format .`, `flutter analyze` (no issues), `flutter gen-l10n` leaves no diff.
- [ ] After screenshots via the throwaway golden harness (kept in the scratchpad, never committed): the Equipment bulk menu (phone and desktop), the item sheet with a hand-added row, the Connect card with Merge.
- [ ] Commit anything the format changed.
