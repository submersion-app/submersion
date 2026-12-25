# One "Not owned" status Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Gear the diver does not own has one status, shared with #6110, and a
switch on each item that says whether it is kept with their own gear.

**Architecture:** Merge #6110's branch, then move this branch's behaviour from
`EquipmentStatus.notOwned` onto `EquipmentStatus.rental` with `is_active` as the
switch, and delete `notOwned` last. Both statuses exist side by side until Task
4, so every commit compiles and its tests pass.

**Tech Stack:** Flutter, Drift, Riverpod, ARB localisation.

**Spec:** `docs/design/specs/2026-12-23-gear-not-owned-design.md`. Read it
first; its three rules under "Where it counts" decide any doubt. This plan
replaces `2026-12-23-gear-not-owned.md`, which was carried out for the first
version of the design.

## Global Constraints

- No schema change beyond what #6110 brings. The switch is `equipment.is_active`.
- Stored status `rental`; enum display name `Not Owned`; UI text `Not owned`.
- A rental's `is_active` changes only through the switch, the status rules in
  Task 2, or an import. No other write touches it.
- An item on a dive never disappears from it because of its status or switch.
- Every string is added to all 12 `lib/l10n/arb/app_*.arb` files, then
  `flutter gen-l10n`, and the generated `app_localizations*.dart` are committed.
- Colours, type and spacing come from `docs/developer/ui-conventions.md`.
- Files this work creates stay under 800 lines, and none it touches crosses 800.
- Run only the test files a task names or changes, by path, at most 15 in one
  command. Never a folder.
- Each task ends with `dart format` on its files, `flutter analyze` clean, and a
  commit of explicit paths. No attribution of any kind.

## Review Focus

- Turning the switch off for an item in a set and on a trip, then on again: the
  set and the trip still hold it (Task 3).
- Gear kept in the kit that still holds an old purchase price: no total or value
  counts it (Task 3).
- A suit rented for a year, then bought: it has its default clocks, and none is
  overdue on the first day (Task 2).
- Status changed to Active and back to Not owned in one edit, with the switch
  stored off: the switch is off again (Task 2).
- The picker filtered to Not owned, with items both kept and not: each is listed
  once (Task 6).

---

### Task 1: Merge #6110 with both statuses side by side

**Files:** the 15 conflicts, listed by
`git merge-tree --write-tree --name-only HEAD origin/ericgriffin/build-feature-5838-c206f6`.

**Interfaces:**
- Produces: `EquipmentStatus.rental`, `isRental`, `isMaintained`,
  `canMoveToLocation`, `EquipmentPickerSheet.hideRental`, all from #6110;
  `isNotOwned` and `isOutsideKit` unchanged.

- [ ] **Step 1:** `git fetch origin`, then `git merge --no-ff
  origin/ericgriffin/build-feature-5838-c206f6`.
- [ ] **Step 2: Resolve each conflict as the union of both sides.** Nothing is
  redesigned here:
  - A status list or test takes both `notOwned` and `rental`.
  - `service_schedule_writes.dart` keeps `_statusOf` and blocks all three
    statuses, `notOwned` with its present message.
  - `equipment_item.dart` keeps all four getters, and `isMaintained` is
    `isFitted && !isRental`.
  - `headerStatusOf` returns the status for `isOutsideKit` or `isRental`.
  - The two purchase blocks are hidden for `isNotOwned || isRental`.
- [ ] **Step 3:** `git submodule update --init --recursive`, `flutter pub get`,
  `flutter gen-l10n`, and `dart run build_runner build
  --delete-conflicting-outputs` (#6110 changes the transmitters table).
- [ ] **Step 4:** Run the four conflicted test files,
  `equipment_item_rental_test.dart`, `equipment_item_left_kit_test.dart`,
  `gear_status_rental_test.dart` and `equipment_detail_not_owned_test.dart`.
  Expected: PASS. `flutter analyze`: no issues.
- [ ] **Step 5:** Commit the merge: `Merge the rental status (#6110)`.

### Task 2: The status carries the switch

**Files:**
- Modify: `lib/features/equipment/domain/entities/equipment_item.dart`,
  `lib/features/equipment/presentation/editing/gear_item_edit_fields.dart`,
  `.../editing/gear_status_change.dart`,
  `lib/features/equipment/data/repositories/equipment_repository_impl.dart`
  (`createEquipment`, the clock guard from #6110),
  `lib/features/agent_access/data/writes/families/equipment_item_rules.dart`,
  `.../families/equipment_writes.dart`
- Test: `test/features/equipment/domain/entities/equipment_item_rental_test.dart`,
  `test/features/equipment/presentation/editing/gear_status_rental_test.dart`,
  `test/features/equipment/data/services/rental_service_clocks_test.dart`,
  `test/features/equipment/data/repositories/not_owned_then_bought_clocks_test.dart`,
  `test/features/agent_access/data/writes/families/equipment_item_rules_rental_test.dart`,
  `test/tool/demo_data/gear_seeder_test.dart`

**Interfaces:**
- Produces:
  - `EquipmentItem.isOutsideKit`: `isWanted || isNotOwned || isRental && !isActive`.
  - `EquipmentItem.isFitted`: true for a rental only while `isActive`.
  - `rental` in `EquipmentItem._ownInactiveStatuses`.
  - `final gearKeptField = EditField<EquipmentItem, bool>` with id `kept`, card
    `_details`. It reads `isActive`; its write changes a rental and leaves any
    other item as it is.
  - `bool gearIsActive(EquipmentStatus status, {bool kept = true})`, which
    returns `kept` for `rental`.
  - `bool inKitSoFar(SetSoFar soFar, String id, {required EquipmentItem stored})`.

- [ ] **Step 1: Write the failing tests.**

```dart
// equipment_item_rental_test.dart
final kept = item(EquipmentStatus.rental, isActive: true);
final apart = item(EquipmentStatus.rental, isActive: false);
expect([kept.isFitted, apart.isFitted], [true, false]);
expect([kept.isOutsideKit, apart.isOutsideKit], [false, true]);
expect([kept.hasLeftKit, apart.hasLeftKit], [false, false]);
expect([kept.isMaintained, apart.isMaintained], [false, false]);
expect(apart.effectiveStatus, EquipmentStatus.rental); // not retired
```

  - `gear_status_rental_test.dart`, through `setGearStatus`:
    - Active to `rental`: `isActive` true.
    - stored `rental` with the switch off, to Active, back to `rental`: `isActive`
      false, and the session has no changes.
    - stored `rental` off to Active with no purchase date: today; with one: kept.
    - stored Wanted to `rental`: no purchase date.
  - `rental_service_clocks_test.dart`: an item created as `rental` has the
    default schedules stored and `evaluateLoadedServiceClocks` returns none for
    it. This replaces #6110's test that none are attached.
  - `not_owned_then_bought_clocks_test.dart`: the same item, dived for a year and
    then set to Active, has its default clocks and none is overdue.
  - `equipment_item_rules_rental_test.dart`: an agent update of the name, or of
    the status to `rental`, leaves `isActive` false on an item stored so; an
    agent change from Active to `rental` gives true; `rental` to Active fills an
    empty purchase date; Wanted to `rental` does not.
- [ ] **Step 2: Run them, expect FAIL** on each of the above.
- [ ] **Step 3: Implement.** Remove #6110's `rental` guard around
  `autoAttachForEquipment`. `setGearStatus` sets `gearKeptField` to the stored
  value when the stored item is a rental, else to true. `_fillPurchaseDate` and
  the agent's `purchased` test treat `rental` as they treat `notOwned`.
  `inKitSoFar` returns the stored flag for an item already a rental. Change
  `gear_seeder_test.dart`, which expects the rented drysuit to have no
  schedules, to expect that none of its schedules raises a clock.
- [ ] **Step 4: Run them, expect PASS.**
- [ ] **Step 5: Commit** `feat(equipment): let a rental sit outside the kit`

### Task 3: Kit surfaces follow the switch, ownership surfaces do not

**Files:**
- Modify, rule 3 in SQL: `equipment_repository_impl.dart`
  (`getRetiredEquipment`, `getEquipmentByStatus`, `reactivateEquipment`),
  `equipment_filter_query.dart` (`_retiredView`),
  `equipment_visibility_queries.dart` (`usableSetMemberIds`),
  `dive_repository_gear_sets.dart`, `trip_checklist_gear_link.dart` (both the
  Drift and the SQL form), `insights_repository.dart` (`getMostUsedGear`)
- Create: `lib/features/equipment/data/kit_status_sql.dart`
- Modify, rule 2: `equipment_summary_widget.dart` (counts follow the switch,
  values never include a rental), `report_gear_sets.dart` (`gearWithParts`),
  `service_report_sheet.dart`, `equipment_location_list_page.dart`,
  `gear_bought_from.dart`, `gear_catalogue_review_providers.dart`,
  `equipment_share_repository.dart`, `settings_page.dart:1624`,
  `equipment_passport_rules.dart`, `gear_passport_page.dart`,
  `print_passport_labels.dart`, `equipment_list_content.dart` (`printLabels`),
  `equipment_condition_insights_providers.dart`,
  `equipment_detail_section_cards.dart`, `gear_item_details_editor.dart` (serial),
  `dense_equipment_list_tile.dart` and `equipment_tile_end_labels.dart`
- Test: the existing test of each, found by
  `grep -rlE "notOwned" test --include='*.dart'`

**Interfaces:**
- Consumes: Task 2's getters.
- Produces, in `kit_status_sql.dart`:
  - `String outsideKitSql(String alias)`, true for a row that is Wanted, or a
    rental with `is_active = 0`.
  - `Expression<bool> outsideKit($EquipmentTable t)`, the same in Drift.

- [ ] **Step 1: Write the failing tests.** In each file that already tests
  `notOwned`, add the same case for `rental` twice, switch on and off, with the
  result the spec's table gives. The cases that differ from `notOwned`:
  - Default view: lists the item switched on, not the one switched off, with the
    factory set and with a saved set that names `rental`.
  - Status filter `rental`: both. Retired filter: neither.
  - Set and trip: a member switched off is skipped when the set is applied and in
    the packing count, its row is still stored, and it is back once switched on.
  - Most used gear: counts the one switched on only.
  - Summary: the item count includes the one switched on; the value includes
    neither, with a stored price of 300 on both.
  - Share all, and its number in settings: neither.
  - Print labels, and the gear passport card: neither, but a rental tank keeps
    its passport card.
  - Retire is offered for the one switched on only; Reactivate for neither.
- [ ] **Step 2: Run them in groups of at most 15 files, expect FAIL.**
- [ ] **Step 3: Implement.** A query that already requires `is_active = 1` needs
  no status test for a rental. `reactivateEquipment` returns without writing for
  every rental.
- [ ] **Step 4: Run them, expect PASS.**
- [ ] **Step 5: Commit** `feat(equipment): keep a rental in or out of the kit by its switch`

### Task 4: Remove the second status

**Files:**
- Modify: `lib/core/constants/app_enums.dart`, every file named by
  `grep -rnE "notOwned\b|isNotOwned" lib test --include='*.dart'`, the ARB files

**Interfaces:**
- Produces: no `EquipmentStatus.notOwned` and no `isNotOwned`.
  `EquipmentStatus.rental('Not Owned')`. `l10n.enum_equipmentStatus_rental` reads
  "Not owned" in English, and in each language takes the text
  `enum_equipmentStatus_notOwned` had; that key is deleted.
  `notOwnedGearProvider` lists rentals with the switch off.

- [ ] **Step 1: Change the tests first.** `EquipmentStatus.notOwned` becomes
  `EquipmentStatus.rental` with `isActive: false`. The stored string `'notOwned'`
  becomes `'rental'` with `is_active` 0. Tests of #6110 that look for the text
  "Rental" look for "Not owned". A case left the same as one from Task 3 is
  deleted. The device matching tests get both switch values, and assert that the
  status and the switch are unchanged after a download.
- [ ] **Step 2: Delete the enum value** and fix what `flutter analyze` reports,
  by the spec's rules:
  - Rule 1: the incident and nav track pickers add rentals switched off to the
    active gear they read. `device_gear_heal.dart` still skips only `wanted`.
  - Badge, "From" and check-in (`dive_gear_tree_view.dart`,
    `tank_regulator_pickers.dart`, `gear_item_header_editor.dart`,
    `equipment_detail_page_sections.dart`): `isRental`.
  - `add_not_owned_gear_sheet.dart` saves `rental` with `isActive: false`.
  - Agent messages say "gear the diver does not own" where #6110 says "rented
    gear".
- [ ] **Step 3:** `flutter gen-l10n`, then `grep -rnE "notOwned\b|isNotOwned" lib
  test --include='*.dart'`. Expected: no `EquipmentStatus.notOwned`, `isNotOwned`
  or stored `'notOwned'`. Names of widgets, keys and local variables may stay.
- [ ] **Step 4: Run every changed test file, in groups of at most 15. Expected:
  PASS.** `flutter analyze`: no issues.
- [ ] **Step 5: Commit** `refactor(equipment): one status for gear the diver does not own`

### Task 5: The switch and "I own it now"

**Files:**
- Modify: `gear_item_details_editor.dart`, `gear_item_header_editor.dart`, the
  ARB files
- Create: `lib/features/equipment/presentation/widgets/keep_with_gear_switch.dart`
- Test: `gear_item_details_editor_test.dart`, `gear_item_header_editor_test.dart`

**Interfaces:**
- Consumes: `gearKeptField`, `setGearStatus`.
- Produces: `KeepWithGearSwitch({required bool value, required
  ValueChanged<bool> onChanged})`, key `ValueKey('gear-edit-keep-with-gear')`.
  Strings:

| Key | English |
| --- | --- |
| `equipment_edit_keepWithMyGear` | Keep with my gear |
| `equipment_edit_keepWithMyGear_caption` | In your gear list, sets and trips. When off, it is only offered when you log a dive. |
| `equipment_edit_statusRentalHelper` (changed) | It has no service clocks, location or purchase details. |
| `equipment_detail_ownItNow` (replaces `equipment_detail_addToMyGear`) | I own it now |

- [ ] **Step 1: Write the failing tests:**
  - The switch is shown only while the status is Not owned, under the status and
    above "From".
  - Choosing Not owned on an Active item shows it on. Opening an item stored
    switched off shows it off.
  - Turning it off and saving stores `is_active` 0 and status `rental`. Cancel
    leaves the stored row as it was.
  - "Installed in" shows while it is on and hides while it is off.
  - **I own it now** makes the working status Active and hides the switch.
  - At 320 dp wide and text scale 2, in German, nothing overflows.
- [ ] **Step 2: Run them, expect FAIL.**
- [ ] **Step 3: Implement,** a `SwitchListTile` styled as those in
  `equipment_set_card_editors.dart`.
- [ ] **Step 4: Run them, expect PASS.**
- [ ] **Step 5: Commit** `feat(equipment): a switch to keep rented gear with your own`

### Task 6: The picker and the gear list tell them apart

**Files:**
- Modify: `equipment_picker_sheet.dart`, `equipment_picker_not_owned.dart`,
  `dense_equipment_list_tile.dart`, `equipment_tile_end_labels.dart`,
  `equipment_list_count_provider.dart`, `tank_regulator_pickers.dart`
- Test: `equipment_picker_not_owned_test.dart`,
  `dense_equipment_list_tile_test.dart`, `compact_equipment_list_tile_test.dart`,
  `equipment_list_count_not_owned_test.dart`, `tank_editor_regulator_test.dart`

**Interfaces:**
- Consumes: `NotOwnedBadge`, `notOwnedGearProvider`.

- [ ] **Step 1: Write the failing tests:**
  - Picker: a rental switched on is in the diver's own list with
    `NotOwnedBadge`, and not in the section; one switched off is the reverse.
  - Picker filtered to Not owned: each of the two is listed once.
  - Picker for a planner or a trip (`offerNotOwned` false): lists the one
    switched on, not the other.
  - Gear list: both tile sizes show the badge for a rental, and no service or
    firmware label.
  - Count with the Not owned filter and one of each: "2 items". Default view:
    the one switched off is in neither number.
  - Tank regulator: the one switched on sits with the diver's gear, the other
    after it, both marked "Not owned".
- [ ] **Step 2: Run them, expect FAIL.**
- [ ] **Step 3: Implement.** `equipment_picker_sheet.dart` is at 769 lines before
  the merge; anything that would take it past 800 goes in
  `equipment_picker_not_owned.dart`.
- [ ] **Step 4: Run them, expect PASS.**
- [ ] **Step 5: Commit** `feat(equipment): mark gear not owned in lists and pickers`

### Task 7: Round trips and docs

**Files:**
- Modify: `docs/user/equipment.md`, `docs/user/import-export.md`,
  `docs/developer/reference/enums.md`
- Test: `uddf_not_owned_gear_round_trip_test.dart`,
  `csv_equipment_status_test.dart`,
  `submersion_equipment_csv_not_owned_test.dart`

- [ ] **Step 1: Write the tests:** export and import a rental switched on and one
  switched off, with "From", through UDDF and CSV: status, switch and "From" are
  unchanged. A CSV row with status "Not Owned" and a blank Active is switched on.
  Most should pass at once, since both columns already travel; a failure is a bug
  to fix here.
- [ ] **Step 2: Run them, expect PASS.**
- [ ] **Step 3: Rewrite the docs:** one status, the switch, and **I own it now**,
  replacing #6110's Rental text and "Gear you rent, borrow or try". Run
  `python3.14 scripts/checks/check_docs_links.py`. Expected: ok.
- [ ] **Step 4: Commit** `docs(equipment): describe one status for gear you do not own`

### Task 8: Review and landing

- [ ] **Step 1:** One fresh reviewer over the whole branch against the spec, given
  the Review Focus list. Fix every valid finding, each with a test that failed
  first.
- [ ] **Step 2:** Render before and after pictures of the picker, the item page,
  its editor, the gear list and a dive's gear list: phone and desktop, light and
  dark, with 1 rental and no owned gear, and with 100 owned items and 60 not
  owned, half of them kept.
- [ ] **Step 3: Wait for #6110 to merge.** Main takes pull requests as one squash
  commit, which git sees as unrelated to the copy merged in Task 1. With `S` as
  that commit: merge #6110's last head if it moved, then merge `S^`. If
  `git diff S $(git merge-tree --write-tree S^ <#6110's last head>)` is empty,
  record it with `git merge -s ours S`; if not, merge `S` and resolve by hand.
  Then merge the rest of main, and analyze before running tests. #6110's last
  commits keep a retired rental as `rental` reading Retired, in
  `retireEquipment`, `gearStatusField`, the agent's `nextItem` and
  `docs/user/equipment.md`. Take this branch's side in each: Retire moves the
  switch (spec, "Retire and Reactivate move the switch").
- [ ] **Step 4: Ask before pushing.** Then open the pull request with
  `Closes #3326`, the pictures, and the same release as #6110.
