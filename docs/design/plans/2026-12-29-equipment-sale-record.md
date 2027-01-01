# Equipment Sale Record Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans,
> inline in one session. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A sold gear item records its sale price, currency and buyer beside
the "Sold on" date it already has.

**Architecture:** Four nullable `equipment` columns plus a `buyer` attribute
mirror the purchase. The seller's link code takes a role (seller or buyer)
instead of being copied. One pure domain rule removes the sale from anything
not Sold at every save; the editor only hides the fields.

**Tech Stack:** Flutter, Drift, Riverpod, gen-l10n.

**Spec:** `docs/design/specs/2026-12-29-equipment-sale-record-design.md`

## Global Constraints

- Schema version 780; `minimumCompatibleSchemaVersion` 780. Re-check main and
  open PRs on every merge from main.
- Rungs, helpers and backstops go in `lib/core/database/migrations/`, never in
  `database.dart` (only the two version constants and the list change there).
- Only the item's effective status `sold` has a sale.
- Existing seller tests pass unchanged; widget keys `gear-edit-seller`,
  `gear-edit-seller-chip`, `equipment-detail-seller-link` and
  `equipment-purchase-price` stay.
- Every string in all 11 ARB files. No em-dashes. No emojis.
- Colours, type and spacing from `docs/developer/ui-conventions.md`.
- Run only the test files written or changed, by path.

## Review Focus

1. One buddy is both seller and buyer, then merged, undone or deleted: both
   names and links must follow independently (Task 4).
2. Unreadable sale price typed, then status moved off Sold: the save must go
   through (Task 6).
3. Sale price in the diver's comma decimal format: read back unchanged
   (Task 6).
4. Sold gear reactivated in bulk from the list: the sale and its buyer row go,
   with a tombstone (Task 3).
5. A CSV row with a sale price but a status other than Sold: imports with no
   sale and no error (Task 9).

---

### Task 1: Before screenshots

**Files:** Create (never committed): `test/_pr_shots/sale_record_shots_test.dart`

- [ ] Throwaway widget goldens with Roboto and MaterialIcons, real app theme,
  of: the Details editor with status Sold, and the item page of a sold item,
  at 390 and 1200 logical px.
- [ ] Save them in `.superpowers/shots/` (check it is ignored) as
  `01-editor-sold-before-phone.png` and so on, and look at each one.

### Task 2: Columns, entity, repository mapping and sync

**Files:**
- Create: `lib/core/database/migrations/helpers/equipment_sale_migrations.dart`
- Modify: `lib/core/database/tables/equipment_tables.dart`, `database.dart`
  (versions), `migrations/app_database_migrations.dart` (part),
  `migrations/ladder/rungs_v454_onward.dart`,
  `migrations/before_open_table_backstops.dart`,
  `lib/features/equipment/domain/entities/equipment_item.dart`,
  `domain/constants/equipment_attribute_catalog.dart`,
  `data/repositories/equipment_repository_impl.dart` (create, update, both
  row mappers), `lib/core/services/sync/{sync_service,conflict_reference}.dart`
- Test: `test/core/database/migration_v780_equipment_sale_test.dart`,
  `test/core/services/sync/equipment_sale_sync_test.dart`,
  `test/features/equipment/domain/equipment_item_sale_test.dart`

**Interfaces, produces:**
- Columns `buyerBuddyId`, `buyerDiveCenterId`, `salePrice` (real),
  `saleCurrency`; helper `_assertEquipmentSaleColumns()`.
- `EquipmentAttrKeys.buyer = 'buyer'`, text, in the `ownership` list.
- `EquipmentItem`: the four fields as stored, `String? get buyer`,
  `bool get isSold` (`effectiveStatus == sold`), `copyWith(..., bool
  clearBuyerLinks, bool clearSale)`; `clearSale` drops the four fields.

- [ ] Tests first: v780 in the ladder and the floor at least 780; upgrade from
  700 leaves nulls; columns already there keep their values; no `buddies` or
  `dive_centers` table still upgrades. Entity: copyWith, equality, `isSold`.
  Repository round trip of a sold item. Sync: round trip, a dangling buyer
  link cleared with the item kept, a payload without the keys keeps local
  values.
- [ ] Implement, run build_runner, run the tests, commit
  `feat(equipment): store what gear was sold for and to whom`.

### Task 3: The sale rule and the Sold on date

**Files:**
- Create: `lib/features/equipment/domain/services/equipment_sale.dart`
- Modify: `domain/services/ownership_end.dart`,
  `presentation/editing/gear_status_change.dart`,
  `data/repositories/equipment_repository_impl.dart`,
  `data/repositories/equipment_seller_links.dart`
- Test: `test/features/equipment/domain/services/equipment_sale_test.dart`,
  `.../data/repositories/equipment_sale_repository_test.dart`; update
  `ownership_end_test.dart`, `gear_ownership_end_test.dart`,
  `equipment_item_rules_ownership_end_test.dart`

**Interfaces, produces:**
- `EquipmentItem withSaleRules(EquipmentItem item)`: not sold, no sale fields
  and no `buyer` attribute; no price, no currency; a price with a blank
  currency takes `purchaseCurrency`. Returns the same instance when nothing
  changes.
- `Future<void> clearEquipmentSale(AppDatabase, SyncRepository, String id)`:
  nulls the columns, deletes the `buyer` row with a tombstone. The caller
  stages the item.
- `ownershipEndAfterStatus`: into `sold` from another status never keeps
  `current`.

Date rule in `setGearStatus`: on leaving a status that ends ownership, note
its date under that status; on entering one, take in order: nothing if the
diver cleared the date, the date noted for that status, then
`ownershipEndAfterStatus`, whose `restore` is the stored date, given only when
the stored status ended ownership and, for `sold`, was itself `sold`.

- [ ] Tests first. Rule: every status but Sold drops the sale; Sold keeps it,
  a zero price included. Repository: create, update, `retireEquipment`,
  `reactivateEquipment`, `setStatusForMany` clear it and log one
  `equipmentAttributes` deletion. Date: Retired 2010 to Sold is today and back
  is 2010; Retired to Lost is 2010; Active to Sold, typed 2020, Active, Sold
  is 2020; Sold 2015 to Retired and back is 2015; agent Retired to Sold is
  today.
- [ ] Implement, run, commit
  `feat(equipment): keep a sale only while gear is Sold, dated when sold`.

### Task 4: Buyer links

**Files:**
- Modify: `domain/entities/equipment_seller.dart`,
  `data/repositories/equipment_seller_{links,rules}.dart`,
  `buddies/data/repositories/{buddy_merge,buddy_conversion,buddy}_repository.dart`,
  `buddy_merge_snapshot.dart`,
  `divers/data/repositories/diver_repository.dart`,
  `dive_log/data/repositories/dive_parent_links.dart`
- Test: `test/features/equipment/data/repositories/equipment_buyer_links_test.dart`,
  `equipment_buyer_rules_test.dart`,
  `test/features/equipment/domain/equipment_buyer_test.dart`

**Interfaces, produces:**
- `enum GearContactRole { seller, buyer }` with `String get attrKey`.
- `resolveEquipmentSeller(item, {buddies, centers, GearContactRole role =
  seller})`; for `buyer`, null unless `item.isSold`.
- The four link functions take `{GearContactRole role = GearContactRole.seller}`.
  Every caller loops over `GearContactRole.values`.
- `BuddyMergeSnapshot.sellerOriginals` becomes `gearContactOriginals`:
  `Map<GearContactRole, Map<String, SellerLinkSnapshot>>`.
- `applySellerRules` keeps its signature and applies its rules per role.

- [ ] Tests first: each seller case for the buyer; one buddy in both roles
  through merge, undo and delete; clearing the buyer leaves the seller.
- [ ] Implement, run with the existing seller tests, commit
  `feat(equipment): link a buyer the way a seller is linked`.

### Task 5: Editor

**Files:**
- Create: `presentation/widgets/gear_money_row.dart` (the price and currency
  row, taken out of the Details editor and used for both),
  `presentation/editing/gear_sale_fields.dart`
- Modify: `gear_item_edit_fields.dart` (`gearBuyerField`, `gearSalePriceField`),
  `gear_item_details_editor.dart`, `equipment_seller_field.dart` (role),
  all ARB files
- Test: `test/features/equipment/presentation/editing/gear_sale_fields_test.dart`

**Interfaces, produces:**
- `gearBuyerField: EditField<EquipmentItem, GearSeller>`;
  `gearSalePriceField: EditField<EquipmentItem, ({double? price, String?
  currency})>`, equal when both prices are null.
- `EquipmentSellerField({..., GearContactRole role})`; buyer keys
  `gear-edit-buyer`, `gear-edit-buyer-chip`.
- `GearSaleFields({session})`, keys `gear-edit-sale-price` and
  `gear-edit-sale-currency`; builds nothing unless the sitting's status is
  Sold. `gearDetailsValid` ignores an unreadable sale price unless Sold.
- Strings: `equipment_detail_groupSale` "Sale",
  `equipment_edit_salePriceLabel` "Sale price", `attrLabel_buyer` "Buyer",
  `equipment_buyer_clear` "Clear buyer", `equipment_soldTo_title`
  "Sold to {name}", `equipment_soldHere_title` "Sold here",
  `equipment_soldTo_sold` "Sold {date}", conflict labels for sale currency
  and "Sold to".

- [ ] Tests first: fields for Sold only; typed price, buyer and date survive
  Sold, Retired, Sold; unreadable price blocks a save while Sold and not after
  leaving it; comma decimals; zero; a currency alone is not a change; the
  currency starts on the purchase's; picking a buddy links it.
- [ ] Implement, run with the existing editor and seller field tests, commit
  `feat(equipment): enter a sale under the status`.

### Task 6: Item page, buddy page and dive centre page

**Files:**
- Modify: `presentation/pages/equipment_detail_page_{details,sections}.dart`,
  `domain/services/gear_bought_from.dart` (`gearSoldTo`),
  `widgets/gear_bought_from_section.dart` (role),
  `buddies/presentation/pages/buddy_detail_page.dart`,
  `dive_centers/presentation/pages/dive_center_detail_page_body.dart`
- Test: `equipment_detail_sale_test.dart`, `gear_sold_to_test.dart`,
  `gear_sold_to_section_test.dart`

**Interfaces, produces:**
- `gearSoldTo(items, {buddyId, centerId})`: Sold items only, newest
  `ownershipEndDate` first, undated last by name.
- `GearBoughtFromSection(role: GearContactRole.buyer)`, row keys
  `gear_sold_<id>`; link key `equipment-detail-buyer-link`.

- [ ] Tests first: Sale group with all, some and no values; Sold on not in
  About, Retired on still there; a stray buyer on Active gear not shown;
  linked buyer opens its page; sections at 0, 1 and 7 items.
- [ ] Implement, run with the existing page tests, commit
  `feat(equipment): show a sale on the gear, buddy and centre pages`.

### Task 7: Clone and fold

**Files:** `domain/services/equipment_clone_seed.dart`,
`presentation/editing/gear_item_new_sitting.dart`,
`data/services/equipment_item_fold.dart`; extend their three test files.

- [ ] Tests first: a clone of sold gear carries price, currency, buyer and
  link; fold with price only, buyer only, both, survivor already recorded,
  and one row not Sold (folded `buyer` row gone).
- [ ] Implement, run, commit `feat(equipment): carry a sale through clone and fold`.

### Task 8: Conflict screen and agent access

**Files:** `conflict_reference_labels.dart`, `catalogue/equipment_fields.dart`,
`gear_documents.dart`, `equipment_writes.dart`, `equipment_item_rules.dart`,
`sql_column_notes.generated.dart` (run `tool/generate_sql_column_notes.dart`);
test `test/features/agent_access/data/writes/families/equipment_item_rules_sale_test.dart`
and the conflict label test.

**Interfaces, produces:** `PlanBlock? saleProblem({required String? stored,
required Map<String, Object?> values})`: blocks `sale_price`, `sale_currency`
or a `buyer` attribute unless the resulting status is `sold`.

- [ ] Tests first: write on sold gear; refusal on Active gear; selling and
  pricing in one plan; bringing gear back lists the cleared fields.
- [ ] Implement, run, commit `feat(agent-access): read and write a gear sale`.

### Task 9: CSV and UDDF

**Files:** `csv_equipment_writer.dart`, `submersion_equipment_csv_parser.dart`,
`uddf_export_builders.dart`, `uddf_import_parsers.dart`,
`uddf_entity_importer.dart`; extend their tests.

- CSV columns after `Status`: `Sale Price`, `Sale Currency`.
- UDDF: `saleprice`, `salecurrency`, `ownershipenddate` (ISO 8601) unless
  `omitPurchaseDetails`; `soldto` and `seller` only when `backup`.
- [ ] Tests first: both round trips; a shared file has none of the five
  elements; a CSV sale on Active gear imports with no sale; a file without
  the new columns or elements imports as before.
- [ ] Implement, run, commit `feat(equipment): export and import a gear sale`.

### Task 10: User guide, after screenshots and checks

- [ ] `docs/user/equipment.md`: the sale fields, the Sale group and the
  "Sold to" lists.
- [ ] After screenshots of Task 1's screens plus the buddy page list; look at
  long names, large prices and both widths. Delete the throwaway test.
- [ ] `dart format .`, `flutter analyze`, every changed test file by path.
- [ ] Commit `docs(equipment): describe recording a gear sale`.
