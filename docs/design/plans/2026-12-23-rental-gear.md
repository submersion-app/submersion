# Rental gear and transmitters on rental cylinders: implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, in one session. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A gear item can be marked Rental and stay on dives while losing every maintenance and ownership surface, and a transmitter can be marked as used on rental cylinders so it counts as set up.

**Architecture:** Rental is one more `EquipmentStatus`, stored as text, so the gear half has no schema change. Each "loses" surface is switched off at the one function its readers already share (clock evaluation, the current-location query, the section gate, the report predicates). The transmitter half is one defaulted boolean column read by `Transmitter.isSetUp`, the single rule every setup prompt uses.

**Tech Stack:** Flutter, Drift (SQLite), Riverpod, gen-l10n ARB files.

**Spec:** `docs/design/specs/2026-12-23-rental-gear-design.md`

## Global Constraints

- Stored status value is `rental`; display name "Rental"; it sits after Spare in the enum.
- A rental is in the kit: `is_active` true, `gearIsActive(rental)` true, `isFitted` true. It must stay in the dive gear pickers and gear sets.
- Nothing is deleted when an item becomes a rental: schedules, service records, location moves and purchase values stay stored.
- No saved diver setting is rewritten. No data migration for the status.
- New column: `transmitters.on_rental_cylinders INTEGER NOT NULL DEFAULT 0 CHECK (on_rental_cylinders IN (0, 1))`. The compatibility floor does not move.
- Schema version: the next number above main and above every open pull request's claim, checked when Task 7 starts (main 465, open claims through 474 on 2026-12-23, so 475 unless that changed). Called `N` below.
- Rungs go in `lib/core/database/migrations/`, tables in `lib/core/database/tables/`; nothing new in `database.dart` beyond the version constant and the version list. The backstop goes in `before_open_child_columns.dart`.
- Every new string goes into all shipped ARB locales, anchored beside a key of the same feature group. Run the `test/l10n` guard files that cover new strings, by path.
- No file passes 800 lines. `transmitter_edit_page.dart` is already at 801, so the switch is its own widget file and the page must not grow.
- Colours, type, spacing and radii come from the APIs in `docs/developer/ui-conventions.md`. Sizes go through the unit formatter.
- Paths in tests are built with `p.join`; a test that replaces process-wide state restores it.
- Tests are run by file path only, never by folder.
- No em-dashes anywhere, and no AI attribution in commits.

## Review Focus

1. **A transmitter with the switch on that also carries a cylinder link** (an older app version on another device wrote `equipment_id` and does not know the column). Expected: the switch wins. The transmitter is set up, the matcher links no gear cylinder, and the lines read "On rental cylinders". Test in Task 7.
2. **A rental arriving by sync or import while reminders are pending** (status changed on another device, or a UDDF file with `rental`). Expected: the next scheduling pass cancels them, and an imported rental gets no auto-attached schedules. Tests in Task 2.
3. **Every item hidden by a customised default view is a rental.** Expected: the gear list shows the "your default view hides gear" empty state, not the "no gear yet" one. Test in Task 1.
4. **A rental that is a part of an owned assembly, or an owned part inside a rental** (a rented regulator set with the diver's own second stage). Expected: the rental shows no clocks and adds nothing to its host's rollup; the owned part keeps its clocks. Test in Task 2.
5. **An owned item with location history and purchase values that becomes a rental, then becomes Active again.** Expected: while a rental it reads as nowhere and shows no purchase rows; afterwards its last location, schedules and purchase values are all back. Tests in Tasks 2, 3 and 4.

---

### Task 1: The Rental status

**Files:**
- Modify: `lib/core/constants/app_enums.dart` (EquipmentStatus)
- Modify: `lib/features/equipment/domain/entities/equipment_item.dart`
- Modify: `lib/features/equipment/presentation/utils/equipment_enum_display.dart`
- Modify: `lib/features/equipment/presentation/widgets/equipment_header_status.dart`
- Modify: `lib/features/equipment/domain/models/equipment_default_view.dart`
- Modify: `lib/features/equipment/domain/services/location_status_offer.dart`
- Modify: `lib/features/equipment/presentation/editing/gear_item_details_editor.dart` (status field, near line 240)
- Modify: `lib/l10n/arb/app_*.arb` (all locales), then regenerate l10n
- Modify: every other exhaustive `switch` on `EquipmentStatus` that `flutter analyze` reports
- Test: `test/features/equipment/domain/entities/equipment_item_rental_test.dart` (create)
- Test: `test/features/equipment/presentation/widgets/equipment_header_status_test.dart`
- Test: `test/features/equipment/domain/services/location_status_offer_test.dart`
- Test: `test/features/settings/presentation/pages/equipment_default_view_page_test.dart`
- Test: the gear list empty-state test that covers `EquipmentDefaultViewEmptyState` (find with `grep -rl EquipmentDefaultViewEmptyState test`)

**Interfaces:**
- Produces: `EquipmentStatus.rental`; `bool get isRental` and `bool get isMaintained` on `EquipmentItem` (`isMaintained` is `isFitted && !isRental`); l10n keys `enum_equipmentStatus_rental` ("Rental") and `equipment_edit_statusRentalHelper` ("Gear you dive but don't own. It has no service clocks, location or purchase details.").

- [ ] **Step 1: Write the failing entity tests**

```dart
test('a rental is in the kit but not maintained', () {
  final item = _item(status: EquipmentStatus.rental);
  expect(item.isRental, isTrue);
  expect(item.isFitted, isTrue);
  expect(item.isMaintained, isFalse);
  expect(item.hasLeftKit, isFalse);
  expect(item.hasEndedOwnership, isFalse);
  expect(gearIsActive(EquipmentStatus.rental), isTrue);
});
test('active gear is maintained; wanted and retired gear is not', () {
  expect(_item(status: EquipmentStatus.active).isMaintained, isTrue);
  expect(_item(status: EquipmentStatus.spare).isMaintained, isTrue);
  expect(_item(status: EquipmentStatus.wanted, isActive: false).isMaintained, isFalse);
  expect(_item(status: EquipmentStatus.retired, isActive: false).isMaintained, isFalse);
});
```

- [ ] **Step 2: Run it; expect a compile failure on `EquipmentStatus.rental`.**

Run: `flutter test test/features/equipment/domain/entities/equipment_item_rental_test.dart`

- [ ] **Step 3: Add the enum value, the two getters and the strings.**

`rental('Rental')` goes directly after `spare`, with a doc comment that states the rule from the spec. Add both ARB keys to every locale and regenerate. Wire `EquipmentStatusDisplay.localizedName`. Run `flutter analyze` and resolve each non-exhaustive switch: a rental behaves as `active` does at that site unless a later task says otherwise.

- [ ] **Step 4: Header chip, default view, status offer, picker helper (tests first).**

Tests to add, then make pass:
- `headerStatusOf(rental item)` returns `EquipmentStatus.rental`, and the chip shows "Rental".
- `factoryDefaultEquipmentStatuses` contains `rental`; `encodeEquipmentDefaultStatuses` of the new factory set is still null.
- `offeredStatusAfterMove(kind, EquipmentStatus.rental)` is null for every kind and for null.
- The status dropdown lists Rental after Spare, and shows the helper text only while Rental is the selected value.
- Review Focus 3: with a saved default view that omits `rental` and gear that is all rentals, the list shows `EquipmentDefaultViewEmptyState`.

- [ ] **Step 5: Run the files above plus the conflict-label and query-label tests the analyzer touched; all pass.**

- [ ] **Step 6: Commit** `feat(equipment): add a Rental status for gear the diver does not own`

---

### Task 2: A rental has no service clocks or reminders

**Files:**
- Modify: `lib/features/equipment/data/services/loaded_service_clocks.dart` (`evaluateLoadedServiceClocks`)
- Modify: `lib/features/equipment/presentation/editing/equipment_detail_section_cards.dart` (`equipmentDetailSectionApplies`)
- Modify: `lib/features/equipment/data/repositories/equipment_repository_impl.dart` (auto-attach on create, near line 418)
- Modify: `lib/features/notifications/data/services/notification_scheduler.dart` (`scheduleAll`)
- Modify: `lib/features/equipment/presentation/editing/gear_item_sitting_host.dart` (after `service.save`, near line 81)
- Modify: `lib/features/agent_access/data/writes/families/service_schedule_writes.dart` (`_wanted` refusals)
- Modify: each entry point of `markAsServiced` and the service record dialog outside the clocks card (find with `grep -rn "markAsServiced\|showServiceRecordDialog" lib`)
- Test: `test/features/equipment/data/services/loaded_service_clocks_rental_test.dart` (create)
- Test: `test/features/equipment/presentation/editing/equipment_detail_section_cards_test.dart`
- Test: the repository create test next to the existing auto-attach test (find with `grep -rl autoAttachForEquipment test`)
- Test: the scheduler test file (find with `grep -rl "NotificationScheduler(" test`)
- Test: `test/features/equipment/presentation/editing/gear_item_sitting_host_test.dart`
- Test: `test/features/agent_access/data/writes/service_schedule_writes_test.dart`

**Interfaces:**
- Consumes: `EquipmentItem.isRental`, `isMaintained` (Task 1).
- Produces: `evaluateLoadedServiceClocks` returns `const []` for a rental. Every reader ends there (item page, active clocks, badges, sort, dashboard, trip alerts, rollups, the status cache, reminders), so no provider changes.

- [ ] **Step 1: Failing test for the evaluation.** A rental with one overdue date schedule evaluates to an empty list; the same item as Active evaluates to one overdue clock (Review Focus 5, service half).

- [ ] **Step 2: Run, see it fail, add the early return, run, see it pass.**

- [ ] **Step 3: Section gate (test first).** `equipmentDetailSectionApplies` is false for a rental for `serviceClocks` and `serviceHistory`, both stored and creating; true for an Active item.

- [ ] **Step 4: Create path (test first).** Creating a tank with status rental attaches no schedules; creating the same tank as Active attaches the auto-attach kinds. This also covers an imported rental, since the importer creates through the repository (Review Focus 2).

- [ ] **Step 5: Reminders (tests first).**
  - `scheduleAll` with a rental that has ledger rows cancels each recorded notification and deletes the rows (Review Focus 2).
  - Saving a sitting that changes an item to Rental calls `NotificationScheduler.updateForEquipment` for it when notifications are enabled, and a failure there does not fail the save.

- [ ] **Step 6: Assemblies (test first, Review Focus 4).** With a rental regulator that has an owned second stage as a component: the component rollup for the rental lists the part's clock only, and the part's own clocks are unchanged. If the rollup reads through `evaluateLoadedServiceClocks` this passes without code.

- [ ] **Step 7: Agent access (test first).** Adding or changing a service schedule on a rental is refused with `BlockReason.invalidValue` and the message "equipment_id: rented gear has no service clocks."

- [ ] **Step 8: Gate the remaining "mark as serviced" and "add service record" entry points on `isMaintained`, with a widget test for each one found.**

- [ ] **Step 9: Run every test file touched; commit** `feat(equipment): keep rental gear out of service clocks and reminders`

---

### Task 3: A rental has no location

**Files:**
- Modify: `lib/features/equipment/data/equipment_location_sql.dart` (`currentLocationIdSql`)
- Modify: `lib/features/equipment/data/repositories/equipment_location_move_repository.dart` (`getCurrentLocationIds`)
- Modify: `lib/features/equipment/presentation/editing/equipment_detail_section_cards.dart` (location)
- Modify: `lib/features/equipment/presentation/widgets/lend_gear_flow.dart` (`_pickGearToLend`)
- Modify: each caller of `showMoveEquipmentSheet` that passes a gear selection (find with `grep -rn showMoveEquipmentSheet lib`)
- Modify: `lib/features/dive_import/data/services/import_equipment_location_linker.dart`
- Test: `test/features/equipment/data/repositories/equipment_location_move_repository_test.dart`
- Test: `test/features/equipment/presentation/editing/equipment_detail_section_cards_test.dart`
- Test: `test/features/equipment/presentation/widgets/lend_gear_flow_test.dart`
- Test: the import linker test (find with `grep -rl ImportEquipmentLocationLinker test`)
- Test: the equipment filter query test that filters by location (find with `grep -rl currentLocationIdSql test lib`)

**Interfaces:**
- Produces: `currentLocationIdSql(expr)` yields NULL for an item whose status is `rental`; `getCurrentLocationIds()` has no entry for a rental. The list tile line, group by location, the location filter, the location pages and the "gear left here" lists all read one of those two.

- [ ] **Step 1: Failing repository test (Review Focus 5, location half).** An item moved to "Garage": `getCurrentLocationIds()` has it. Set its status to rental: no entry. Set it back to active: "Garage" again. The moves table is unchanged throughout.

- [ ] **Step 2: Implement both queries.** In the SQL helper add `AND NOT EXISTS (SELECT 1 FROM equipment re WHERE re.id = <expr> AND re.status = 'rental')` inside the subquery; mirror it in the repository read.

- [ ] **Step 3: Failing filter test, then pass.** A location filter for "Garage" does not match the rental; "No location" does.

- [ ] **Step 4: Section gate (test first).** `location` does not apply to a rental, stored or creating.

- [ ] **Step 5: Stop new moves (tests first).** The lend picker does not offer a rental. A bulk move over a selection that includes a rental moves the other items only, and the sheet's count is the number moved. The import linker records no move for an item whose stored status is rental.

- [ ] **Step 6: Run every test file touched; commit** `feat(equipment): leave rental gear out of location tracking`

---

### Task 4: A rental has no purchase details and is in no ownership report

**Files:**
- Modify: `lib/features/equipment/presentation/pages/equipment_detail_page_sections.dart` (purchase rows, lines 271-308)
- Modify: `lib/features/equipment/presentation/editing/gear_item_details_editor.dart` (purchase date and price fields)
- Modify: the purchase attribute fields of the editor and `gear_value_estimate_line.dart`'s call site (find with `grep -rn "EquipmentAttributeCatalog.purchase\|GearValueEstimateLine" lib`)
- Modify: `lib/features/equipment/domain/reports/report_gear_sets.dart`
- Test: `test/features/equipment/domain/reports/report_gear_sets_test.dart`
- Test: the details section widget test and the details editor test (find with `grep -rl "equipment_detail_purchasePriceLabel\|gear_item_details_editor" test`)

**Interfaces:**
- Consumes: `isRental`, `isMaintained`.
- Produces: `isServiceable(item)` is `item.isMaintained && item.status != EquipmentStatus.lost`; `isEverOwned` also requires `!item.isRental`. `isOwnedNow` and `isIdleCandidate` follow from `isServiceable`.

- [ ] **Step 1: Failing report tests.** For a rental with a purchase price: `isOwnedNow`, `isServiceable`, `isEverOwned` and `isIdleCandidate` are all false. For the same item as Active they are as today.

- [ ] **Step 2: Implement the predicates; run; pass.**

- [ ] **Step 3: Item page (test first, Review Focus 5).** An item with purchase date, price, retailer and SKU shows none of those rows, no "Owned for" row and no value estimate while its status is rental, and all of them as Active.

- [ ] **Step 4: Editor (test first).** With Rental selected the purchase date, price, currency and purchase attribute fields are not built; the stored values survive a save made while they are hidden.

- [ ] **Step 5: Run every test file touched; commit** `feat(equipment): hide purchase details for rental gear and leave it out of reports`

---

### Task 5: A rental raises no condition findings

**Files:**
- Modify: `lib/features/equipment/data/services/equipment_findings_pass.dart` (`activeItems`, `itemsById`)
- Modify: `lib/features/insights/presentation/providers/equipment_condition_insights_providers.dart` (lines 66 and 133)
- Modify: `lib/features/equipment/presentation/editing/equipment_detail_section_cards.dart` (condition)
- Test: `test/features/equipment/data/services/equipment_findings_pass_test.dart`
- Test: `test/features/equipment/presentation/editing/equipment_detail_section_cards_test.dart`
- Test: the condition insights provider test (find with `grep -rl equipment_condition_insights_providers test`)

**Interfaces:**
- Consumes: `isMaintained`.

- [ ] **Step 1: Failing tests.** `activeItems` and `itemsById` leave a rental out; the condition insights list no rental; `condition` does not apply to a rental while `observations` still does.

- [ ] **Step 2: Filter on `isMaintained` at the three reads and the gate; run; pass.**

- [ ] **Step 3: Commit** `feat(equipment): raise no condition findings for rental gear`

---

### Task 6: Passport pages follow the rule

**Files:**
- Modify: `lib/features/gear_passports/presentation/pages/gear_passport_page.dart` (lines 214-258)
- Modify: `lib/features/cylinder_passports/presentation/widgets/passport_service_card.dart` and its call site on the cylinder passport page
- Modify: the caller of `o2CleanWarning` (find with `grep -rn "o2CleanWarning(" lib`)
- Test: `test/features/gear_passports/presentation/pages/gear_passport_page_test.dart`
- Test: the cylinder passport page test and the warning's caller test (find with `grep -rl "PassportServiceCard\|o2CleanWarning" test`)

**Interfaces:**
- Consumes: `isRental`.

- [ ] **Step 1: Failing tests.** For a rental, the gear passport page builds no `ServiceClocksCard`, `GearRecentServiceCard` or `EquipmentLocationCard`, and still builds the header, exposure, trip and tag cards. A rental tank's passport builds no `PassportServiceCard`. A 100 percent O2 fill of a rental tank with no O2 clean clock shows no warning; the same fill of an owned tank shows `untracked`.

- [ ] **Step 2: Implement.** Gate the cards on `!equipment.isRental`; the warning's caller passes `O2CleanWarning.none` for a rental without calling the rule, so `o2CleanWarning` itself is unchanged.

- [ ] **Step 3: Run; pass; commit** `feat(equipment): keep service and location cards off a rental's passport`

---

### Task 7: The `on_rental_cylinders` column and the set-up rule

**Files:**
- Modify: `lib/core/database/tables/cylinder_tables.dart` (Transmitters)
- Create: `lib/core/database/migrations/helpers/transmitter_rental_migrations.dart` (a `part` of `app_database_migrations.dart`)
- Modify: `lib/core/database/migrations/app_database_migrations.dart` (the `part` line)
- Modify: `lib/core/database/migrations/ladder/rungs_v454_onward.dart`
- Modify: `lib/core/database/migrations/before_open_child_columns.dart`
- Modify: `lib/core/database/database.dart` (`currentSchemaVersion`, `migrationVersions`, and the version note list near line 1619 if the pattern there requires an entry)
- Modify: `lib/core/database/open_check/expected_structure.dart` if its test requires it
- Modify: `lib/features/transmitters/domain/entities/transmitter.dart`
- Modify: `lib/features/transmitters/data/repositories/transmitter_repository.dart` (`_companion`, `_map`)
- Modify: `lib/features/dive_computer/data/services/transmitter_registry_matcher.dart`
- Modify: `lib/features/settings/presentation/conflicts/catalogue/dive_log_fields.dart`
- Modify: `lib/features/agent_access/data/documents/gear_documents.dart`, `lib/features/agent_access/data/writes/families/transmitter_writes.dart`
- Regenerate: `dart run build_runner build --delete-conflicting-outputs` (unfiltered, in the background), then `dart run tool/generate_sql_column_notes.dart`
- Test: `test/core/database/migration_v<N>_transmitter_rental_cylinders_test.dart` (create, modelled on `migration_v426_dive_computer_stand_in_test.dart`)
- Test: `test/features/transmitters/domain/entities/transmitter_set_up_test.dart`
- Test: `test/features/transmitters/domain/entities/transmitter_with_setup_test.dart`
- Test: `test/features/transmitters/data/repositories/transmitter_repository_test.dart`
- Test: `test/features/dive_computer/data/services/transmitter_registry_matcher_test.dart`
- Test: `test/core/services/sync/sync_schema_defaults_replay_test.dart`
- Test: `test/features/agent_access/data/writes/transmitter_writes_test.dart`

**Interfaces:**
- Produces on `Transmitter`: `final bool onRentalCylinders` (default false), in the constructor, `copyWith({bool? onRentalCylinders})` and `props`; `withSetup({..., bool onRentalCylinders = false})`, which also clears the cylinder id when it is true; `withSetupOf` passes it; `static Set<String> rentalCylinderSerials(Iterable<Transmitter> entries)`, the canonical serials of configured entries with the switch on.
- Produces: `isSetUp` is `onConfiguration || (isConfigured && (onRentalCylinders || equipmentId != null || (volumeL ?? 0) > 0))`.
- Produces: migration helper `_assertTransmitterRentalCylindersColumn()`; conflict field key `onRentalCylinders` (boolean) labelled with `transmitters_field_onRentalCylinders` (the string is added here: "Used on rental cylinders"); agent document key `on_rental_cylinders`; agent write field `on_rental_cylinders`, an optional boolean using the codec the other boolean write fields use, default false on create and kept from the current entry when omitted.

- [ ] **Step 1: Re-check the schema number.** List `currentSchemaVersion` in every open pull request's diff of `database.dart` and on `origin/main`; `N` is one above the highest.

- [ ] **Step 2: Failing entity tests.**

```dart
test('a configured transmitter on rental cylinders is set up', () {
  expect(_tx(onRentalCylinders: true).isSetUp, isTrue);
  expect(_tx(onRentalCylinders: true, isConfigured: false).isSetUp, isFalse);
  expect(Transmitter.setUpSerials([_tx(serial: 'A1', onRentalCylinders: true)]), {'A1'});
  expect(Transmitter.rentalCylinderSerials([
    _tx(serial: 'A1', onRentalCylinders: true),
    _tx(serial: 'B2'),
  ]), {'A1'});
});
test('withSetup carries the switch and clears the cylinder', () {
  final next = _tx(equipmentId: 'cyl').withSetup(
    role: TankRole.backGas, cylinderId: 'cyl', onRentalCylinders: true);
  expect(next.onRentalCylinders, isTrue);
  expect(next.equipmentId, isNull);
});
```

- [ ] **Step 3: Table column, entity, repository mapping; run codegen; entity tests pass.**

- [ ] **Step 4: Migration (test first).** From a database at version `N - 1` shape without the column: the rung adds it with default 0, existing rows read false, and running the helper twice is a no-op. Add the rung with a comment in the house style (issue #5838, additive, re-asserted in beforeOpen, floor does not move, why it is numbered `N`), the backstop, the version constant and the version list entry.

- [ ] **Step 5: Repository and sync round trip (tests first).** A saved transmitter with the switch on reads back on; the sync payload carries `onRentalCylinders` and a payload without the key applies as false on insert and leaves a stored true untouched on update, as the defaults replay test does for `isConfigured`.

- [ ] **Step 6: Matcher (test first, Review Focus 1).** An entry with the switch on and a stale `equipmentId` applies role, applies its size only to a tank with no volume, and writes no `equipmentId` to the tank.

- [ ] **Step 7: Conflict field, agent document and write (tests first).** The conflict catalogue's completeness test passes with the new key; the gear document includes the value; an agent write with `on_rental_cylinders: true` stores it and clears the cylinder, and one that omits it keeps the stored value.

- [ ] **Step 8: Run `dart run tool/generate_sql_column_notes.dart`, `flutter analyze`, and every test file touched; commit** `feat(transmitters): record a transmitter as used on rental cylinders`

---

### Task 8: The switch in transmitter setup, and the lines that read it

**Files:**
- Create: `lib/features/transmitters/presentation/widgets/transmitter_rental_switch.dart`
- Modify: `lib/features/transmitters/presentation/pages/transmitter_key_draft.dart`
- Modify: `lib/features/transmitters/presentation/pages/transmitter_edit_page.dart` (net line count must not rise: move the "Cylinder from gear" note and tile into the new widget file alongside the switch)
- Modify: `lib/features/transmitters/presentation/widgets/transmitter_key_widgets.dart` (`transmitterSpecLine`)
- Modify: `lib/l10n/arb/app_*.arb`
- Test: `test/features/transmitters/presentation/pages/transmitter_key_draft_test.dart`
- Test: `test/features/transmitters/presentation/pages/transmitter_edit_page_test.dart`
- Test: `test/features/transmitters/presentation/widgets/transmitter_section_test.dart`
- Test: `test/features/transmitters/presentation/pages/transmitters_page_test.dart`

**Interfaces:**
- Consumes: `Transmitter.onRentalCylinders`, `withSetup` (Task 7).
- Produces: `TransmitterKeyDraft` gains `bool onRentalCylinders` (false in `blankTransmitterKeyDraft`); `TransmitterCylinderFields` in the new file, a widget that draws the switch, its caption and, while the switch is off, the existing note and "Cylinder from gear" tile, with callbacks `onRentalChanged(bool)`, `onPickGear()`, `onClearGear()`; l10n keys `transmitters_field_onRentalCylinders_subtitle` ("For a transmitter you move between rented cylinders. It counts as set up.") and `transmitters_onRentalCylinders` ("On rental cylinders").

- [ ] **Step 1: Failing draft tests.** A draft with the switch on builds a transmitter with `onRentalCylinders` true and a null `equipmentId` even when `cylinderId` is set; toggling the switch counts as a change; a draft seeded from a stored entry carries its value.

- [ ] **Step 2: Implement the draft; pass.**

- [ ] **Step 3: Failing page tests.** With the switch off the page is as today. Turning it on hides the `transmitter_gear` tile and its note and the missing-size hint; saving stores the switch and no cylinder; turning it off again shows the tile with "None". For a transmitter on a configuration the switch is not built. At 320 logical pixels wide and with the longest locale's label the switch row does not overflow.

- [ ] **Step 4: Build the widget and wire the page; pass. Confirm `wc -l` of the page is 800 or less.**

- [ ] **Step 5: Lines (tests first).** `transmitterSpecLine` puts "On rental cylinders" after the role and before any size. The item page section shows that line and no "No cylinder set up" banner; the Transmitters list shows it in place of the no-cylinder text.

- [ ] **Step 6: Run every test file touched and the `test/l10n` guards for new strings; commit** `feat(transmitters): add the rental cylinders switch to transmitter setup`

---

### Task 9: Rented tanks are not proposed as new cylinders

**Files:**
- Modify: `lib/features/equipment/domain/services/tank_cylinder_matching.dart` (`proposeCylinders`)
- Modify: `lib/features/equipment/presentation/providers/cylinder_proposal_providers.dart`
- Test: `test/features/equipment/domain/services/tank_cylinder_matching_test.dart`
- Test: the import cylinders tile or provider test (find with `grep -rl importCylinderProposalsProvider test`)

**Interfaces:**
- Consumes: `Transmitter.rentalCylinderSerials` (Task 7).
- Produces: `proposeCylinders(tanks, {required owned, required ownedPairs, Set<String> rentalSerials = const {}})`: a tank whose normalized transmitter serial is in `rentalSerials` is left out before grouping.

- [ ] **Step 1: Failing tests.** Two unlinked AL80 tanks on one dive, one carrying serial `A1`: with `rentalSerials: {'A1'}` the proposal covers one tank; with the default it covers two. The provider passes the diver's rental serials and rebuilds when the transmitters change.

- [ ] **Step 2: Implement; pass; commit** `feat(equipment): leave rented tanks out of the cylinder proposals after an import`

---

### Task 10: User docs and whole-change verification

**Files:**
- Modify: `docs/user/equipment.md` (status table near line 174: a Rental row, and a short "Rental gear" paragraph listing what a rental keeps and loses)
- Modify: the user doc that covers transmitter setup (find with `grep -rln "transmitter" docs/user`)

- [ ] **Step 1: Write the docs in the spec's words; run `python3.14 scripts/checks/check_docs_links.py`.**
- [ ] **Step 2: `dart format .`, then `flutter analyze` over the whole repository; both clean.**
- [ ] **Step 3: Run every test file created or changed in Tasks 1 to 9, by path, in one bounded run.**
- [ ] **Step 4: Check both ends of the range by hand in the after-screenshots build:** one rental and thirty rentals in the gear list and the dive gear picker, a 60-character rental name, phone and desktop width, light and dark.
- [ ] **Step 5: Commit** `docs(equipment): document rental gear and the rental cylinders switch`
