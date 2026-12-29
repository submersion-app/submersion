# Gear the diver does not own Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

> Carried out for the first version of the design. Replaced by
> [one status for both](2026-12-23-gear-not-owned-one-status.md).

**Goal:** A diver can log rented, borrowed or tried gear on a dive, reuse it on
later dives, and turn it into owned gear, without it ever counting as theirs.

**Architecture:** A new `EquipmentStatus.notOwned` on an ordinary equipment
item, stored inactive as Wanted is, with "From" as a curated text attribute.
Most surfaces that skip Wanted switch to one shared getter,
`EquipmentItem.isOutsideKit`; the few that must keep this gear are listed in
the spec. The dive's gear picker gains an opt-in section and an add sheet.

**Tech Stack:** Flutter, Drift, Riverpod, ARB localisation.

**Spec:** `docs/design/specs/2026-12-23-gear-not-owned-design.md`. Read it
first; "Where it counts" and "Differences from Wanted" decide any doubt.

## Global Constraints

- No schema version, no migration rung, no new table or column.
- Stored value `notOwned`, label `Not Owned` in the enum, UI text `Not owned`.
  Attribute key `borrowed_from`.
- `isActive = status not in {retired, sold, wanted, notOwned}`.
- An item on a dive never disappears from it because of its status, and an item
  never owned never raises a service reminder.
- Every task that adds a string adds it to all 12 `lib/l10n/arb/app_*.arb`
  files, beside a neighbouring key of its group, runs `flutter gen-l10n`, and
  commits the generated `app_localizations*.dart` (they are tracked). An Arabic
  plural needs its `two`, `few` and `many` branches.
- Colours, type and spacing come from `docs/developer/ui-conventions.md`.
- Files stay under 800 lines. Dates show in the diver's units.
- Run only the test files a task names, by path. Never a folder.
- Each task ends with `dart format .` and `flutter analyze` clean, then a
  commit of explicit paths. No attribution of any kind in commits or the PR.

## Review Focus

- Gear already ticked in the picker when the diver adds a new item: the ticked
  gear goes on the dive too, never lost (Task 7).
- **Add to dive** tapped twice, or while saving: one item is created (Task 6).
- A name or "From" of only spaces: the name shows its error, a blank "From"
  stores no attribute (Task 6).
- Dive counts that fail to load, or an item only on planned dives: the section
  still lists the item, as never used (Tasks 5 and 7).
- Long names and "From" text on a 320 dp phone at large text size: no overflow
  in the picker, the add sheet or the dive's gear row (Tasks 6, 7, 8).

---

### Task 1: The status, its rules and its name

**Files:**
- Modify: `lib/core/constants/app_enums.dart:270`,
  `lib/features/equipment/domain/entities/equipment_item.dart:165-206`,
  `lib/features/equipment/presentation/editing/gear_item_edit_fields.dart:391`,
  `lib/features/equipment/presentation/utils/equipment_enum_display.dart:104`,
  `lib/features/equipment/presentation/utils/equipment_departed_status.dart:20`,
  `lib/features/equipment/presentation/widgets/equipment_header_status.dart:13`,
  `lib/features/equipment/presentation/providers/equipment_component_providers.dart:56`,
  `lib/features/equipment/presentation/widgets/installed_in_row.dart:118`,
  `lib/features/gear_passports/presentation/utils/scan_owned_item.dart:121`,
  the ARB files
- Test: `test/features/equipment/domain/entities/equipment_item_left_kit_test.dart`,
  `test/features/equipment/domain/entities/equipment_item_ownership_end_test.dart`,
  `test/features/equipment/presentation/editing/gear_item_edit_fields_test.dart`,
  `test/features/equipment/presentation/utils/equipment_departed_status_test.dart`,
  `test/features/equipment/presentation/widgets/equipment_header_status_test.dart`

**Interfaces:**
- Produces: `EquipmentStatus.notOwned`; `bool get isNotOwned`;
  `bool get isOutsideKit` on `EquipmentItem`;
  `l10n.enum_equipmentStatus_notOwned` ("Not owned");
  `l10n.gearPassport_scan_notOwned(name)` ("{name} is marked Not owned").

- [ ] **Step 1: Prepare the worktree:** `git submodule update --init --recursive`,
  `flutter pub get`, `dart run build_runner build --delete-conflicting-outputs`.
- [ ] **Step 2: Capture the "before" pictures** as widget goldens written to a
  scratch folder outside the repository: the dive gear picker, the dive's
  Equipment card, a tank's regulator dropdown and the item page, at phone and
  desktop width, light and dark. Do not launch a dev build.
- [ ] **Step 3: Write the failing tests**

```dart
const rented = EquipmentItem(
  id: 'r', name: 'Rental BCD', type: EquipmentType.bcd,
  status: EquipmentStatus.notOwned, isActive: false,
);
final oddRow = rented.copyWith(isActive: true); // an import
for (final item in [rented, oddRow]) {
  expect(item.isNotOwned, isTrue);
  expect(item.isOutsideKit, isTrue);
  expect(item.isWanted, isFalse);
  expect(item.isFitted, isFalse);
  expect(item.hasLeftKit, isFalse);
  expect(item.effectiveStatus, EquipmentStatus.notOwned);
  expect(item.hasEndedOwnership, isFalse);
  expect(departedStatusOf(item), EquipmentStatus.notOwned);
  expect(headerStatusOf(item), EquipmentStatus.notOwned);
}
expect(gearIsActive(EquipmentStatus.notOwned), isFalse);
```

- [ ] **Step 4: Run the five files, expect FAIL** (no member `notOwned`).
- [ ] **Step 5: Implement.** Declare the value after `wanted`; add it to
  `_ownInactiveStatuses`, not to `endsOwnershipStatuses`. In
  `equipment_component_providers.dart` it joins the `wanted` case (neither in
  service nor left the kit). `_hostLabel` names it as it names Wanted.
- [ ] **Step 6: Run the five files, expect PASS.** `flutter analyze` finds no
  other switch left incomplete.
- [ ] **Step 7: Commit** `feat(equipment): add the Not owned status`

### Task 2: Leave it out of owned-gear reads and lists

**Files:**
- Modify in `lib/features/equipment/`:
  `data/repositories/equipment_repository_impl.dart:125,162,250,1218,2063`,
  `data/repositories/equipment_visibility_queries.dart:47`,
  `data/repositories/equipment_location_move_repository.dart:234`,
  `query/equipment_filter_query.dart:131-170`,
  `domain/services/location_status_offer.dart`,
  `domain/services/gear_bought_from.dart:17`,
  `presentation/helpers/gear_expansion.dart:14`,
  `presentation/utils/usable_set_items.dart:28`,
  `presentation/providers/device_item_providers.dart:49,71`,
  `presentation/providers/equipment_list_count_provider.dart`,
  `presentation/providers/gear_catalogue_review_providers.dart:33`,
  `presentation/pages/equipment_location_list_page.dart:145`,
  `presentation/widgets/equipment_list_content.dart:678,688,735,1633`,
  `presentation/widgets/equipment_summary_widget.dart:127`,
  `presentation/widgets/compact_equipment_list_tile.dart`
- Modify elsewhere:
  `lib/features/dive_log/data/repositories/dive_repository_gear_sets.dart:34`,
  `lib/features/dive_log/data/repositories/dive_repository_impl.dart:9283`,
  `lib/features/dive_log/presentation/widgets/pickers/equipment_set_picker_sheet.dart:170`,
  `lib/features/checklists/data/repositories/trip_checklist_gear_link.dart:25,55`,
  `lib/features/checklists/presentation/widgets/trip_checklists_panel.dart:137,280`,
  `lib/features/pre_dive/presentation/widgets/start_session_sheet.dart:56,177,258`,
  `lib/features/transfer/presentation/widgets/service_report_sheet.dart:87`,
  `lib/features/cylinder_passports/data/repositories/cylinder_passport_repository.dart:172`,
  `lib/features/cylinder_passports/presentation/utils/print_passport_labels.dart:79`,
  `lib/features/cylinder_passports/presentation/widgets/twin_set_card.dart:89`,
  `lib/features/cylinder_configs/presentation/pages/cylinder_config_edit_page.dart:266`,
  `lib/features/dive_computer/domain/services/computer_item_merge_rules.dart:107`,
  `lib/features/gear_passports/presentation/pages/gear_passport_page.dart:127,217,245`
- Test (extend the existing Wanted cases):
  `test/features/equipment/data/repositories/equipment_repository_test.dart`,
  `.../equipment_usable_set_members_test.dart`,
  `test/features/equipment/query/equipment_filter_query_semantics_test.dart`,
  `test/features/equipment/domain/services/location_status_offer_test.dart`,
  `test/features/equipment/domain/gear_bought_from_test.dart`,
  `test/features/equipment/presentation/providers/device_item_providers_test.dart`,
  `test/features/equipment/presentation/providers/dive_gear_types_provider_test.dart`,
  `test/features/equipment/presentation/widgets/equipment_list_content_test.dart`,
  `test/features/equipment/presentation/widgets/equipment_summary_wanted_test.dart`,
  `test/features/equipment/presentation/widgets/compact_equipment_list_tile_test.dart`,
  `test/features/equipment/presentation/widgets/equipment_filter_sheet_test.dart`,
  `test/features/pre_dive/presentation/widgets/start_session_sheet_test.dart`,
  `test/features/checklists/data/repositories/trip_checklist_repository_gear_test.dart`
- Create: `test/features/equipment/presentation/providers/equipment_list_count_not_owned_test.dart`

**Interfaces:**
- Consumes: `isNotOwned`, `isOutsideKit` from Task 1.
- Produces: `getEquipmentByStatus(EquipmentStatus.notOwned)` returns exactly
  these items; every other status read and the default view leave them out.

- [ ] **Step 1: Write the failing tests** (`rental` is stored `notOwned`):

```dart
expect(ids(await repo.getActiveEquipment()), isNot(contains(rental.id)));
expect(ids(await repo.getRetiredEquipment()), isNot(contains(rental.id)));
expect(ids(await repo.getEquipmentByStatus(EquipmentStatus.retired)),
    isNot(contains(rental.id)));
expect(ids(await repo.getEquipmentByStatus(EquipmentStatus.notOwned)),
    [rental.id]);
await repo.reactivateEquipment(rental.id); // leaves the status alone
expect((await repo.getEquipmentById(rental.id))!.status,
    EquipmentStatus.notOwned);
expect(await repo.usableSetMemberIds([rental.id], diverId), isEmpty);
for (final kind in [null, ...EquipmentLocationKind.values]) {
  expect(offeredStatusAfterMove(kind, EquipmentStatus.notOwned), isNull);
}
expect(container.read(diveGearTypesProvider), contains(rental.type));
```

  Count, with five rentals (two are fins) and no owned gear: status filter only
  gives `ListEntryCount.unfiltered(5)`; status plus the fins type gives
  `ListEntryCount.filtered(shown: 2, total: 5)`; no filter gives
  `ListEntryCount.unfiltered(0)`. Summary: rentals change no total, value or
  Wanted card. Devices: an unregistered rental computer is not in
  `computerItemsProvider`; one with a registration is (same for transmitters).
  Bulk actions: Retire, Reactivate and Print labels are disabled for a rental.
  Empty list: a diver with only rentals gets the add prompt, not
  `EquipmentDefaultViewEmptyState`. Search and the compact list: a rental's
  `CompactEquipmentListTile` reads "Not owned" in its subtitle, an active or
  retired item's reads as before. Filter sheet: a Not owned chip is offered.
- [ ] **Step 2: Run the listed files, expect FAIL.**
- [ ] **Step 3: Implement.** Dart sites change `isWanted` to `isOutsideKit`;
  SQL and status sets name `notOwned` beside `wanted`; `_inactiveByDesign` gains
  it. The summary's Wanted cards keep `isWanted`. Leave `diveGearTypesProvider`,
  `refine_gas_equipment_group.dart` and `equipmentDefaultStatuses`' factory set
  as they are. For a `notOwned` status filter the count's total is the list
  under that status alone, and it reads as filtered only when another axis is
  also set. The catalogue review skips `isNotOwned` items. The compact tile
  names the status itself, which is how global search shows it; search rows name
  no status today. The filter sheet and the default view's setting list every
  status value, so they need no code.
- [ ] **Step 4: Run them, expect PASS.** Then
  `grep -rnE "isWanted|EquipmentStatus\.wanted|'wanted'" lib --include='*.dart'`
  and check each remaining hit against the spec's "Differences from Wanted" or
  a later task here.
- [ ] **Step 5: Commit** `feat(equipment): keep gear not owned out of the kit`

### Task 3: Reports, Insights, sharing and devices

**Files:**
- Modify: `lib/features/equipment/domain/reports/report_gear_sets.dart:27,170`,
  `lib/features/insights/data/repositories/insights_repository.dart:2560`,
  `lib/features/insights/presentation/providers/equipment_condition_insights_providers.dart:157`
  (`issueTagRankingProvider`),
  `lib/features/equipment/data/repositories/equipment_share_repository.dart:235`,
  `lib/features/settings/presentation/pages/settings_page.dart:1623`
- Test: `test/features/equipment/domain/reports/report_gear_sets_test.dart`,
  `test/features/insights/data/repositories/insights_repository_most_used_gear_test.dart`,
  `test/features/insights/presentation/providers/equipment_condition_insights_providers_test.dart`,
  `test/features/equipment/data/repositories/equipment_share_repository_test.dart`,
  `test/core/database/device_gear_heal_test.dart`

**Interfaces:**
- Consumes: Task 1.
- Produces: nothing new for later tasks.

- [ ] **Step 1: Write the failing tests:**
  - `isEverOwned(rental, diverId)` is false; `gearWithParts({rental.id}, ...)`
    is empty.
  - `most used gear leaves out gear not owned`: a rental on three dives and an
    owned BCD on one gives `[bcd]`; after the rental's status becomes `active`
    it leads with `count == 3`.
  - `getMostUsedGear` still lists a retired and a Wanted item, as today.
  - `issue tags on gear not owned are not ranked`; an issue on owned gear is.
  - `shareAllForDiver skips gear not owned`; `shareMany` with that id shares it.
  - `a computer download keeps an item marked Not owned` and the same for a
    transmitter: the match returns the stored id, no second equipment row
    exists, status and `is_active` are unchanged. These two pass already: they
    pin that nobody adds `notOwned` to those queries.
- [ ] **Step 2: Run them, expect FAIL** except the two device tests.
- [ ] **Step 3: Implement.** Most used adds
  `AND e.status != 'notOwned'` (bound, from the enum name) and nothing for
  other statuses. The Share all count in settings leaves out `isNotOwned`, so
  its number matches what is shared.
- [ ] **Step 4: Run them, expect PASS.**
- [ ] **Step 5: Commit** `feat(insights): leave gear not owned out of reports and Share all`

### Task 4: "From", the item's page and Add to my gear

**Files:**
- Modify: `lib/features/equipment/domain/constants/equipment_attribute_catalog.dart:192,310`,
  `lib/features/equipment/domain/entities/equipment_item.dart`,
  `lib/features/equipment/presentation/utils/equipment_attribute_l10n.dart:103`,
  `lib/features/equipment/presentation/editing/gear_status_change.dart`,
  `.../editing/gear_item_header_editor.dart:118,217`,
  `.../editing/gear_item_details_editor.dart:188-400`,
  `.../editing/equipment_detail_section_cards.dart:45-75`,
  `lib/features/equipment/presentation/pages/equipment_detail_page.dart:349`,
  `.../pages/equipment_detail_page_sections.dart:130-330`,
  `lib/features/agent_access/data/writes/families/equipment_item_rules.dart:258,319,466`,
  `.../families/equipment_writes.dart:164`,
  `.../families/equipment_passport_rules.dart:88`,
  `.../families/service_schedule_writes.dart:175`,
  `.../families/pre_dive_session_writes.dart:181`, the ARB files
- Create: `lib/features/equipment/presentation/widgets/borrowed_from_field.dart`
- Test: `test/features/equipment/domain/equipment_attribute_catalog_test.dart`,
  `test/features/equipment/presentation/editing/gear_item_header_editor_test.dart`,
  `test/features/equipment/presentation/editing/gear_item_details_editor_test.dart`,
  `test/features/equipment/presentation/editing/equipment_detail_section_cards_test.dart`,
  `test/features/agent_access/data/writes/equipment_writes_test.dart`
- Create: `test/features/equipment/presentation/editing/gear_status_change_not_owned_test.dart`,
  `test/features/equipment/presentation/widgets/borrowed_from_field_test.dart`,
  `test/features/equipment/presentation/pages/equipment_detail_not_owned_test.dart`,
  `test/features/equipment/data/repositories/not_owned_then_bought_clocks_test.dart`

**Interfaces:**
- Consumes: Task 1.
- Produces: `EquipmentAttrKeys.borrowedFrom = 'borrowed_from'`;
  `String? get borrowedFrom` on `EquipmentItem` (null when blank);
  `BorrowedFromField({required String value, required ValueChanged<String> onChanged})`
  with field key `ValueKey('gear-borrowed-from')`;
  `l10n.attrLabel_borrowed_from` ("From"), `l10n.equipment_notOwned_from(name)`
  ("From {name}"), `l10n.equipment_detail_addToMyGear` ("Add to my gear").

- [ ] **Step 1: Write the failing tests:**
  - catalogue: `borrowed_from` is in `attributesFor(type)` for every type, kind
    text, group `AttributeGroup.ownership`.
  - `BorrowedFromField`: typing "Ree" suggests buddy "Reed" and center "Reef
    Divers"; picking one reports its name as text; typing "A stranger" reports
    it unchanged; Enter picks nothing.
  - status change through `setGearStatus(session, to, now: DateTime(2026, 12, 23, 9))`:

```dart
// from notOwned, purchase date empty
for (final to in [EquipmentStatus.active, EquipmentStatus.spare,
    EquipmentStatus.needsService, EquipmentStatus.inService,
    EquipmentStatus.loaned]) {
  expect(purchaseDateAfter(to), DateTime(2026, 12, 23));
}
for (final to in [EquipmentStatus.wanted, EquipmentStatus.retired,
    EquipmentStatus.sold, EquipmentStatus.lost]) {
  expect(purchaseDateAfter(to), isNull);
}
// a stored purchase date is kept; from active nothing is set
// back to notOwned in the same sitting takes the filled-in date back
```

  - header editor: `gear-edit-add-to-my-gear` shows for `notOwned` only; tapping
    it gives Active and today; an existing date is kept; "From" is kept.
  - details editor at `notOwned`: From is shown; serial, purchase date, price,
    currency, SKU, seller, product URL, value estimate, reminders and the parent
    picker are absent; switching to Active brings them back with their values.
  - item page at `notOwned`: badge "Not owned", a "From" row, no purchase rows,
    no serial, no value or ownership length, no "Installed in"; sections
    `passport` (tanks too), `serviceClocks` and `condition` do not apply;
    `divePhotos`, `observations` and `photos` do.
  - agent write: `notOwned` to `active` with no `purchase_date` sets today, with
    one keeps it; creating with `notOwned` stores `isActive == false`; a rental
    cannot be fitted to a parent, as a Wanted item cannot.
  - clocks: an item created two years ago as `notOwned` with an auto-attached
    yearly clock, saved Active with today's purchase date, has that clock not
    overdue and due about one year from today.
- [ ] **Step 2: Run the listed files, expect FAIL.**
- [ ] **Step 3: Implement.** The purchase date is filled in `setGearStatus`, so
  the header button calls it too; remember in the session that the date was
  filled, so changing back clears only that. `borrowed_from` renders by hand in
  the details editor under the status, as `ownershipEndDate` does; no generic
  section shows it. `BorrowedFromField` may share its suggestion list with
  `EquipmentSellerField` if that needs no change in the seller's behaviour.
- [ ] **Step 4: Run them, expect PASS**, plus
  `test/features/equipment/presentation/widgets/equipment_seller_field_test.dart`
  and `test/features/equipment/presentation/pages/equipment_detail_wanted_test.dart`.
- [ ] **Step 5: Commit** `feat(equipment): show where gear not owned is from, and add it to my gear`

### Task 5: Last use and dive count for the section

**Files:**
- Modify: `lib/features/equipment/data/repositories/equipment_usage_repository.dart`
- Create: `lib/features/equipment/presentation/providers/not_owned_gear_provider.dart`
- Test: `test/features/equipment/data/repositories/equipment_usage_repository_test.dart`
- Create: `test/features/equipment/presentation/providers/not_owned_gear_provider_test.dart`

**Interfaces:**
- Consumes: `isNotOwned`, `allEquipmentProvider`,
  `equipmentUsageRepositoryProvider` (declared in the insights report providers;
  import it from there).
- Produces: `typedef GearDiveUse = ({int dives, DateTime lastDive})`;
  `Future<Map<String, GearDiveUse>> getDiveUse({String? diverId})`;
  `typedef NotOwnedGear = ({EquipmentItem item, int dives, DateTime? lastDive})`;
  `final notOwnedGearProvider = FutureProvider<List<NotOwnedGear>>`.

- [ ] **Step 1: Write the failing tests:**
  - `getDiveUse` counts a dive once when an item is linked both as gear and
    through a tank; leaves planned dives out; counts a dive excluded from
    statistics; equals `getDiveCountForEquipment` for the same item and diver;
    an item with no dives is absent.
  - provider order: used 3 Dec, used 1 Nov, then never used "Alpha", "bravo";
    owned, Wanted and retired gear are not in it; an item only on a planned dive
    has `dives == 0` and sorts as never used.
  - when `getDiveUse` throws, the provider still returns every item with
    `dives == 0`, by name, and logs the failure.
- [ ] **Step 2: Run both files, expect FAIL.**
- [ ] **Step 3: Implement.** One query over `distinctDiveGearPairsSql`, with the
  repository's `stats-scope-exempt` comment. Names sort with `compareTextForSort`.
- [ ] **Step 4: Run both files, expect PASS.**
- [ ] **Step 5: Commit** `feat(equipment): list gear not owned by last use`

### Task 6: The add sheet

**Files:**
- Create: `lib/features/dive_log/presentation/widgets/pickers/add_not_owned_gear_sheet.dart`
- Modify: the ARB files
- Create: `test/features/dive_log/presentation/widgets/pickers/add_not_owned_gear_sheet_test.dart`

**Interfaces:**
- Consumes: `BorrowedFromField`, `EquipmentAttrKeys.borrowedFrom` (Task 4),
  `EquipmentTypeField`, `EquipmentRepository.createEquipment`.
- Produces:
  `Future<EquipmentItem?> showAddNotOwnedGearSheet(BuildContext context, {required String? diverId, EquipmentType? initialType})`,
  the saved item or null when dismissed. A null `diverId` means the active
  diver. Keys `not-owned-type`, `not-owned-name`, `not-owned-notes`,
  `not-owned-add`. Strings `equipment_notOwned_addTitle` ("Add gear you don't
  own"), `equipment_notOwned_addToDive` ("Add to dive"),
  `equipment_notOwned_addFailed` ("Could not add the gear. Try again."),
  `equipment_notOwned_typeValidation` ("Please choose a type").

- [ ] **Step 1: Write the failing tests:**
  - Add with no type and name "   " shows both errors and creates nothing.
  - `initialType: EquipmentType.fins` presets Fins.
  - Name " Avanti ", From " Reef Divers ", notes "Size L" stores name `Avanti`,
    status `notOwned`, `isActive` false, the given `diverId`, `borrowedFrom`
    `Reef Divers`, notes `Size L`; the sheet returns that item.
  - From of only spaces stores no `borrowed_from` attribute.
  - Two taps on Add while the save is pending create one item.
  - A repository that throws: the sheet stays open, every field keeps its text,
    the failure text shows, and a second tap can succeed.
  - 320 dp wide, text scale 2.0, French, keyboard open: no overflow, and Add
    can be scrolled to.
- [ ] **Step 2: Run the file, expect FAIL.**
- [ ] **Step 3: Implement.** Reuse `equipment_edit_typeLabel`,
  `equipment_edit_nameLabel`, `equipment_edit_nameValidation` and
  `equipment_edit_notesLabel`. Save through the repository, not the list
  notifier, so a dive of another profile gets that profile's item. Log failures.
- [ ] **Step 4: Run the file, expect PASS.**
- [ ] **Step 5: Commit** `feat(dive-log): add a sheet for gear the diver does not own`

### Task 7: The picker's Not owned section

**Files:**
- Create: `lib/features/dive_log/presentation/widgets/pickers/equipment_picker_not_owned.dart`
  (a `part` of the picker, as `equipment_picker_folds.dart` is)
- Modify: `lib/features/dive_log/presentation/widgets/pickers/equipment_picker_sheet.dart`,
  `lib/features/dive_log/presentation/widgets/dive_detail/editing/dive_equipment_card_editor.dart:89`,
  `lib/features/dive_log/presentation/pages/bulk_dive_edit_page_collections.dart:327`,
  the ARB files
- Create: `test/features/dive_log/presentation/widgets/pickers/equipment_picker_not_owned_test.dart`
- Test: `test/features/dive_log/presentation/widgets/dive_detail/editing/dive_equipment_card_test.dart`

**Interfaces:**
- Consumes: `notOwnedGearProvider` (Task 5), `showAddNotOwnedGearSheet`
  (Task 6), `equipment_notOwned_from`, `equipment_notOwned_addTitle`.
- Produces: `EquipmentPickerSheet(offerNotOwned: false, notOwnedDiverId: null)`,
  two new optional parameters; asserts `offerNotOwned` only with
  `onEquipmentConfirmed`. Keys `equipment-picker-add-not-owned`,
  `equipment-picker-not-owned-show-all`. The section title reuses
  `enum_equipmentStatus_notOwned`; Show all reuses
  `diveLog_edit_suggestions_showAll(count)`; the dive count reuses
  `equipmentCondition_exposure_dives(n)`.

- [ ] **Step 1: Write the failing tests:**
  - default parameters: neither the add row nor the section, with rentals
    present.
  - order: add row first, then owned groups, then "Not owned" with rows in
    `notOwnedGearProvider` order; a row reads type, "From Reef Divers",
    "4 dives"; a row never used shows no dive count.
  - seven rentals show five and "Show all (7)"; tapping shows seven and no Show
    all row; exactly five show no Show all row; none hides the section.
  - type filter Fins with seven matching rentals lists all seven; the status
    filter offers Not owned, and choosing it lists rentals only and shows no
    "no match" message.
  - an item in `selectedEquipmentIds` is not in the section.
  - no owned gear and one rental: the add row, `noEquipment` text and the rental
    all show. No gear at all: the add row and `noEquipment` text show.
  - ticking an owned item and a rental then Add returns both; ticking an owned
    item and then adding a new one through the sheet returns
    `[owned, created]` in one `onEquipmentConfirmed` call; dismissing the sheet
    keeps the ticks.
  - `notOwnedGearProvider` in error: owned gear and the add row still show.
  - a rental another profile shared shows in the section with its owner chip.
  - rental rows show no service indicator.
  - 100 owned and 60 rentals at 320 dp and 1200 dp, text scale 2.0, long names:
    no overflow; only visible rows are built.
  - dive card: adding through the sheet puts the item on the sitting; cancelling
    the edit leaves the equipment row stored and offered next time.
- [ ] **Step 2: Run both files, expect FAIL.**
- [ ] **Step 3: Implement.** New `_PickerRow` kinds in the part file, appended
  to the list `_pickerRows` returns, so the list stays lazy; the section does
  not fold. The dive card passes the sitting's `stored.diverId`; bulk edit
  leaves it null and adds the item to every selected dive through
  `withBulkGear`, as other gear.
- [ ] **Step 4: Run both files, expect PASS**, plus
  `equipment_picker_sheet_test.dart`, `equipment_picker_folds_test.dart`,
  `equipment_picker_left_kit_test.dart` and
  `equipment_picker_multi_select_test.dart` in the same `pickers/` test folder.
- [ ] **Step 5: Commit** `feat(dive-log): log gear the diver does not own from the gear picker`

### Task 8: The dive's gear row, tank regulator and other dive pickers

**Files:**
- Modify: `lib/features/dive_log/presentation/widgets/dive_gear_tree_view.dart:473,524`,
  `lib/features/dive_log/presentation/widgets/tank_regulator_pickers.dart:58-150`,
  `lib/features/safety/presentation/pages/incident_edit_page.dart:528`,
  `lib/features/nav_track/presentation/widgets/nav_track_equipment_picker_sheet.dart:104`
- Test: `test/features/dive_log/presentation/widgets/dive_gear_tree_view_test.dart`,
  `test/features/dive_log/presentation/widgets/tank_editor_regulator_test.dart`,
  `test/features/safety/presentation/pages/incident_edit_page_test.dart`
- Create: `test/features/nav_track/presentation/widgets/nav_track_equipment_picker_sheet_test.dart`

**Interfaces:**
- Consumes: `borrowedFrom`, `equipment_notOwned_from` (Task 4),
  `notOwnedGearProvider` (Task 5).
- Produces: nothing new for later tasks.

- [ ] **Step 1: Write the failing tests:**
  - tree row for a rental: "Not owned" badge, "From Reef Divers" in the
    subtitle, no service indicator, check-in chip present; no "From" part when
    it is blank; an owned item that still has a stored From shows neither.
  - the row at 320 dp, text scale 2.0, long name and From: no overflow.
  - an item on a dive changed from Active to `notOwned` is still listed there.
  - regulator dropdown: rentals come after owned ones with the note "Not
    owned"; with only a rental the dropdown offers it; a chosen regulator later
    set to `notOwned` reads its name, not "None"; the list has no add row.
  - incident picker and nav track picker list a rental (a rental DPV for the
    nav track) after active gear; a Wanted one is in neither.
- [ ] **Step 2: Run the four files, expect FAIL.**
- [ ] **Step 3: Implement.** The badge follows the app's existing status badges;
  count its width in `_controlsWidth`. The regulator list reads
  `EquipmentDropdownLabel.note`, as retired ones do.
- [ ] **Step 4: Run the four files, expect PASS.**
- [ ] **Step 5: Commit** `feat(dive-log): mark gear not owned on a dive and offer it on tanks`

### Task 9: Sets leave it out

**Files:**
- Modify: `lib/features/dive_log/presentation/widgets/save_gear_as_set_dialog.dart`,
  `lib/features/dive_log/presentation/widgets/dive_detail/editing/dive_equipment_card_editor.dart:275`,
  the ARB files
- Test: `test/features/dive_log/presentation/widgets/save_gear_as_set_dialog_test.dart`,
  `test/features/dive_log/presentation/widgets/dive_detail/editing/dive_equipment_card_test.dart`,
  `test/features/equipment/presentation/editing/equipment_set_members_editor_test.dart`,
  `test/features/dive_log/data/repositories/dive_repository_gear_sets_test.dart`

**Interfaces:**
- Consumes: `isNotOwned`.
- Produces: `showSaveGearAsSetDialog(context, {required List<String> topLevelIds, int leftOut = 0})`;
  `l10n.diveLog_edit_saveAsSetDialog_leftOut(count)`
  ("{count, plural, =1{1 item you don't own is left out.} other{{count} items
  you don't own are left out.}}").

- [ ] **Step 1: Write the failing tests:**
  - a dive with two owned items and one rental: the dialog says 2 items and
    "1 item you don't own is left out."; the saved set holds the two.
  - only rentals on the dive: Save as Set is disabled.
  - no rentals: no left-out line.
  - the set member picker offers no rental; a member later set to `notOwned` is
    skipped when the set is applied, on one dive and in bulk.
- [ ] **Step 2: Run the four files, expect FAIL** (the member and apply tests
  may already pass from Task 2; keep them).
- [ ] **Step 3: Implement.** The card filters the ids and passes the number
  left out.
- [ ] **Step 4: Run the four files, expect PASS.**
- [ ] **Step 5: Commit** `feat(dive-log): leave gear not owned out of Save as set`

### Task 10: Round trip, statistics, docs and the pull request

**Files:**
- Modify: `docs/user/equipment.md:165-200`
- Create: `test/core/services/export/uddf/uddf_not_owned_gear_round_trip_test.dart`,
  `test/features/insights/data/repositories/not_owned_gear_counts_test.dart`

**Interfaces:**
- Consumes: everything above.

- [ ] **Step 1: Write the tests:** a UDDF export then import keeps status
  `notOwned`, `isActive` false and From `Reef Divers`, with the item still on
  its dive; a rental wetsuit counts in the suit statistics, in the dive's
  exposure protection, and in a dive filter by that item and by its type. A
  failure here is a bug in an earlier task: fix it there.
- [ ] **Step 2: Run both files, expect PASS.**
- [ ] **Step 3: User docs.** Add **Not owned** to the status table, correct the
  sentence below it about what stays out of the pickers, and add a short section
  "Gear you rent, borrow or try" covering adding it from a dive, reusing it, and
  **Add to my gear**. Run `python3 scripts/checks/check_docs_links.py`.
- [ ] **Step 4: Check both ends with goldens** (no owned gear and one rental;
  100 owned and 60 rentals), phone and desktop, light and dark, matching the
  "before" set from Task 1.
- [ ] **Step 5: Run by path** `test/l10n/arb_parity_test.dart`,
  `test/l10n/arabic_plural_categories_test.dart`,
  `test/l10n/german_informal_address_test.dart` and
  `test/l10n/arb_diacritics_test.dart`, expect PASS.
- [ ] **Step 6: Commit** `docs(equipment): explain logging gear you do not own`
- [ ] **Step 7: Only when the maintainer asks for it,** push and open one pull
  request with `Closes #3326` and the before and after screenshots.
