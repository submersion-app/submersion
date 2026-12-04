# Dive centre prices, trip and dive costs, centre tags: Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans
> (chosen: inline, in this session) to implement this plan task-by-task. Steps
> use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Give dive centres a price list and tags, let trips and dives record
what was planned and paid, suggest the cheapest dive package mix for a trip,
and report dive spending in Insights (#5286).

**Architecture:** One schema rung (v412) adds `dive_center_prices`,
`trip_costs` and `dive_center_tags` plus columns on `dives`, `dive_centers` and
`tags`. Each new table is a synced child modelled on an existing one:
prices on `dive_center_gear_notes`, trip costs on `trip_site_wishes` /
`trip_cylinder_events`, centre tags on `document_tags`. Pure domain services
(cheapest mix, trip cost summary, spending report, expected dives, dive cost
suggestion) carry the logic; widgets read them through providers.

**Tech Stack:** Flutter, Drift (SQLite), Riverpod, the app's HLC sync, unified
record editing (`EditCard`, `SittingList`), ARB l10n (12 locales).

**Spec:** `docs/design/specs/2026-12-04-dive-centre-prices-and-costs-design.md`

## Global Constraints

- Schema goes 411 to 412; `minimumCompatibleSchemaVersion` stays 411 (all
  additions are new tables or nullable / defaulted columns).
- Tables live in `lib/core/database/tables/`, rung helpers in
  `lib/core/database/migrations/helpers/`, the rung in
  `ladder/rungs_v340_onward.dart`; never in `database.dart` beyond the
  `@DriftDatabase` list, the version constant and `migrationVersions`.
- A null currency means the diver's default currency (`defaultCurrencyProvider`).
- Amounts never add across currencies; every total is per currency
  (`sumByCurrency`, `lib/core/utils/currency.dart:171`).
- Planned lines never count as spent anywhere.
- Fills with `isPackage` are excluded from every total.
- Nothing stores a cost the diver did not enter or tap.
- Child changes never re-stamp the parent (#1769); use `markRecordPending` on
  the child's own entity.
- Every user-visible string in all 12 ARB files (ar, de, en, es, fr, he, hu,
  it, ja, nl, pt, zh); run `flutter gen-l10n` after ARB edits.
- UI tokens from `docs/developer/ui-conventions.md`, no literals.
- No em-dashes in code, comments, docs, commits.
- Files under 800 lines; `dive_center_detail_page.dart` is at 761, so new
  centre UI goes in new files.
- Local test runs: only the test files written or changed, by path.

## Review Focus

1. A centre that prices dives in two currencies: the estimate must never mix
   them in one suggestion (Task 4 test `mixed currencies stay apart`).
2. A trip shared between two diver profiles: profile B must not see or total
   profile A's lines (Task 8 test `other diver lines are hidden`).
3. A package bigger than the trip (10-pack, 7 dives): the suggestion may buy
   it when cheaper than 7 singles, and must say how many dives it covers
   (Task 4 test `overbuying allowed when cheaper`).
4. Editing a centre's price after lines were planned from it: the line keeps
   its amount (Task 9 test `planned line keeps its amount after price edit`).
5. A diver with 15,000 dives and no costs: Insights shows the empty state and
   the per-dive divisor is not "all dives" (Task 12 test `per dive divides by
   costed dives only`).

---

### Task 1: Schema v412

**Files:**
- Create: `lib/core/database/tables/dive_center_price_tables.dart`
- Create: `lib/core/database/tables/trip_cost_tables.dart`
- Modify: `lib/core/database/tables/site_tables.dart` (add `DiveCenterTags`
  after `DiveCenters`; add `pricesAsOf` to `DiveCenters`)
- Modify: `lib/core/database/tables/dive_tables.dart` (`cost`, `costCurrency`)
- Modify: `lib/core/database/tables/tag_tables.dart` (`appliesToCenters`)
- Modify: `lib/core/database/database.dart` (import/export of the two new
  table files near :45/:90, `@DriftDatabase` list, `currentSchemaVersion =
  412`, append `412` to `migrationVersions` with a comment)
- Create: `lib/core/database/migrations/helpers/dive_center_prices_migrations.dart`
  (`_assertDiveCenterPricesTable`, `_assertTripCostsTable`,
  `_assertDiveCostColumns`, `_assertDiveCenterPricesAsOfColumn`,
  `_assertDiveCenterTagSchema`), with a `part` line in
  `app_database_migrations.dart`
- Modify: `lib/core/database/migrations/helpers/tag_migrations.dart`
  (`_assertTagScopeColumns` gains `applies_to_centers INTEGER NOT NULL
  DEFAULT 0 CHECK (applies_to_centers IN (0, 1))`)
- Modify: `ladder/rungs_v340_onward.dart` (`if (from < 412)` calls plus
  `reportProgress`), `before_open_table_backstops.dart`,
  `before_open_child_columns.dart`, `migration_strategy.dart` (unique index on
  fresh install), `lib/core/database/tag_uniqueness.dart`
  (`idx_dive_center_tags_center_tag_unique ON dive_center_tags(dive_center_id,
  tag_id)`), `helpers/sync_migrations.dart` child hlc list
- Modify: `lib/core/database/change_log/change_log_policy.dart`
  (`dive_center_prices`, `trip_costs`, `dive_center_tags` tracked; parents:
  prices and tags to `dive_centers.dive_center_id`, trip costs to
  `trips.trip_id`)
- Test: `test/core/database/migration_v412_dive_center_prices_test.dart`

**Columns** (every column gets a `///` comment; it feeds the agent SQL notes):
- `DiveCenterPrices` (`@DataClassName('DiveCenterPriceRow')`): `id` text pk;
  `diveCenterId` references `DiveCenters` cascade; `kind` text; `label` text?;
  `diveCount` int?; `unit` text; `amount` real; `currency` text?; `notes` text
  default ''; `sortOrder` int default 0; `createdAt`, `updatedAt` int; `hlc`
  text?.
- `TripCosts` (`@DataClassName('TripCostRow')`): `id` pk; `tripId` references
  `Trips` (no onDelete, as the trip's other children); `diverId` references
  `Divers` cascade; `diveCenterId` references `DiveCenters` setNull;
  `sourcePriceId` text? (no FK); `kind` text; `description` text default '';
  `quantity` real default 1; `unitAmount` real; `currency` text?; `status`
  text; `paidOn` int?; `notes` text default ''; `sortOrder` int default 0;
  `createdAt`, `updatedAt`; `hlc`.
- `DiveCenterTags`: as `DocumentTags` with `diveCenterId` cascade.
- `Dives.cost` real?, `Dives.costCurrency` text?; `DiveCenters.pricesAsOf`
  int?; `Tags.appliesToCenters` bool default false.

- [ ] **Step 1: Write the migration test** asserting, on a v411 database
  migrated to 412: `PRAGMA table_info` lists each new table's columns above;
  `foreign_key_list(dive_center_prices)` has `dive_centers` with
  `on_delete = CASCADE`; `trip_costs` has `trips` with `NO ACTION` and
  `dive_centers` with `SET NULL`; `dives` has `cost` and `cost_currency`;
  `tags.applies_to_centers` defaults 0 for an existing tag row; the unique
  index exists on fresh install and after migration;
  `migrationStepCount(411) == 1`. Model: `migration_v409_trip_site_wishes_test.dart`,
  `migration_v309_media_document_tags_test.dart`.
- [ ] **Step 2: Run it, expect FAIL** (`flutter test test/core/database/migration_v412_dive_center_prices_test.dart`).
- [ ] **Step 3: Add tables, helpers, rung, backstops, policy entries**, then
  `dart run build_runner build --delete-conflicting-outputs` (unfiltered, in
  the background) and `dart run tool/generate_sql_column_notes.dart`.
- [ ] **Step 4: Run the migration test and
  `test/core/database/change_log/change_log_every_table_test.dart`, expect PASS.**
- [ ] **Step 5: Commit** `feat(dive-centers): schema v412 for prices, trip costs, dive cost and centre tags`.

### Task 2: Sync registration

**Files:**
- Modify: `lib/core/data/repositories/sync_repository.dart` `hlcTargets`:
  `'diveCenterPrices'`, `'tripCosts'`, `'diveCenterTags'`.
- Modify: `lib/core/services/sync/sync_data_serializer.dart`: every arm the
  scouts listed for `diveCenterGearNotes` (prices, parent-gated on
  `dive_centers.hlc`), `tripSiteWishes` (trip costs, own-hlc export,
  last-writer-wins), and `documentTags` (centre tags, scoped tag link
  reconcile via `_reconcileScopedTagLink(s)`): SyncData field, ctor default,
  toJson, fromJson, `_baseTables`, parent-gated sets (prices, centre tags),
  export call and `_exportX`, `fetchRecord`, `fetchRecords`,
  `_upsertRecordApply`, `_upsertRecordsApply`, `recordIdsFor`,
  `_syncTableFor`, `_deleteRecordApply`.
- Modify: `lib/core/services/sync/sync_service.dart`: merge order (prices and
  centre tags after `diveCenters` and `tags`; trip costs after `trips`,
  `diveCenters`, `divers`), `entityHasUpdatedAt` (`diveCenterPrices: false`,
  `diveCenterTags: false`, `tripCosts: true`), `parentRefs` (prices:
  `diveCenterId` to `diveCenters`; trip costs: `tripId` to `trips`, `diverId`
  to `divers`, `diveCenterId` nullable to `diveCenters`; centre tags:
  `diveCenterId`, `tagId`).
- Modify: conflict catalogue `catalogue/site_trip_fields.dart` (new columns:
  `kind`, `label`, `diveCount`, `unit`, `amount`, `sortOrder`, `quantity`,
  `unitAmount`, `status`, `paidOn`, `sourcePriceId`, `pricesAsOf`,
  `appliesToCenters`, reusing existing `cost` / `currency` / `notes` /
  `description` keys where present), `catalogue/dive_log_fields.dart`
  (`cost`, `costCurrency`), enum labelers for `kind`, `unit`, `status` in
  `conflict_enum_labels_sites.dart`, ARB `settings_conflict_field_*`.
- Modify: `lib/features/divers/data/repositories/diver_delete_steps.dart`:
  prices and centre tags before `dive_centers`
  (`dive_center_id IN (SELECT id FROM dive_centers WHERE diver_id = ?1)`);
  trip costs `diver_id = ?1 OR $_ofDiverTrips` before trips.
- Test: `test/core/services/sync/dive_center_prices_sync_test.dart`,
  `trip_costs_sync_test.dart`, `dive_center_tags_sync_test.dart`; add the
  tables to `sync_parent_refs_completeness_test.dart` and
  `diver_delete_tombstones_test.dart`.

- [ ] **Step 1: Write the three sync tests** (round trip export then apply on
  a second database; a deleted row tombstones and deletes remotely; a pending
  child exports while its parent is unchanged), modelled on
  `dive_center_gear_notes_sync_test.dart`, `trip_site_wish_sync_test.dart`,
  `media_document_tags_sync_test.dart`; add registry rows to the
  completeness and diver delete tests.
- [ ] **Step 2: Run them, expect FAIL.**
- [ ] **Step 3: Register every arm and catalogue entry listed above.**
- [ ] **Step 4: Run the new tests plus `sync_hlc_target_registration_test.dart`,
  `sync_base_streaming_parity_test.dart`,
  `conflict_field_catalogue_coverage_test.dart`,
  `conflict_labels_complete_test.dart`, expect PASS.**
- [ ] **Step 5: Commit** `feat(sync): sync dive centre prices, trip costs and centre tags`.

### Task 3: Price entity and repository

**Files:**
- Create: `lib/features/dive_centers/domain/entities/dive_center_price.dart`
- Create: `lib/features/dive_centers/data/repositories/dive_center_price_repository.dart`
- Create: `lib/features/dive_centers/presentation/providers/dive_center_price_providers.dart`
- Modify: `DiveCenter` entity (`pricesAsOf`, copyWith with `_undefined`
  sentinel, props), its mapper and repository insert/update
- Modify: `dive_center_repository.dart` `_deleteDiveCenterInner`: select the
  centre's prices and tombstone each (`logDeletion(entityType:
  'diveCenterPrices')`), as gear notes do
- Test: `test/features/dive_centers/domain/entities/dive_center_price_test.dart`,
  `test/features/dive_centers/data/repositories/dive_center_price_repository_test.dart`

**Interfaces (produces):**
- `enum PriceKind { singleDive, divePackage, gearRental, nitrox, boatFee, parkFee, course, custom }`
  with `PriceUnit get defaultUnit` (singleDive perDive; divePackage each;
  gearRental perDay; nitrox perFill; others each).
- `enum PriceUnit { perDive, perDay, perFill, each }`.
- `class DiveCenterPrice extends Equatable` fields: `id`, `diveCenterId`,
  `kind`, `label`, `diveCount`, `unit`, `amount`, `currency`, `notes`,
  `sortOrder`, `createdAt`, `updatedAt`; `copyWith`; `int? get divesCovered`
  (singleDive 1, divePackage `diveCount` when > 0, else null);
  `double? get perDiveAmount` (`amount / divesCovered`);
  `static PriceKind kindFromName(String?)` (unknown: custom);
  `static PriceUnit unitFromName(String?)` (unknown: each).
- `class DiveCenterPriceRepository`: `Stream<void> watchChanges()`,
  `Future<List<DiveCenterPrice>> getForCenter(String centerId)` (by
  `sortOrder`, then `createdAt`), `Future<DiveCenterPrice?> getById(String id)`,
  `Future<DiveCenterPrice> create(DiveCenterPrice p)`,
  `Future<void> update(DiveCenterPrice p)`, `Future<void> delete(String id)`,
  `static DiveCenterPrice fromRow(DiveCenterPriceRow row)`.
- `diveCenterPriceRepositoryProvider`, `diveCenterPricesProvider`
  (`FutureProvider.family<List<DiveCenterPrice>, String>`, invalidated by
  `watchChanges`).

- [ ] **Step 1: Write tests**: `perDiveAmount` of a 10-dive EUR 400 package
  is 40.0; of a package with `diveCount` 0 is null; unknown kind name reads
  custom; repository create/update/delete marks `diveCenterPrices` pending and
  tombstones on delete; `getForCenter` orders by `sortOrder`; deleting the
  centre tombstones its prices; `pricesAsOf` round-trips on `DiveCenter`.
- [ ] **Step 2: Run, expect FAIL.**
- [ ] **Step 3: Implement** (model: `DiveCenterGearNoteRepository`).
- [ ] **Step 4: Run, expect PASS.**
- [ ] **Step 5: Commit** `feat(dive-centers): price list entity and repository`.

### Task 4: Cheapest dive mix

**Files:**
- Create: `lib/features/dive_centers/domain/services/dive_package_optimizer.dart`
- Test: `test/features/dive_centers/domain/services/dive_package_optimizer_test.dart`

**Interfaces (produces):**
- `class DiveMixItem { final DiveCenterPrice price; final int count; }`
- `class DiveMix { final List<DiveMixItem> items; final double total; final int divesCovered; final String? currency; }`
- `DiveMix? cheapestDiveMix(List<DiveCenterPrice> prices, int dives, {required String? currency})`:
  considers only `singleDive` / `divePackage` rows whose `currency` equals
  `currency` (null matches null) and whose `divesCovered` is non-null and
  `amount >= 0`; returns null when `dives <= 0` or no row qualifies.
- `DiveMix? singlesOnlyMix(List<DiveCenterPrice> prices, int dives, {required String? currency})`:
  the cheapest singleDive row times `dives`, or null.
- `List<String?> diveMixCurrencies(List<DiveCenterPrice> prices)`: the
  distinct currencies of qualifying rows, in first-seen order.

Algorithm (not determined by the signature): unbounded knapsack. Let `m` be
the largest `divesCovered`. `best[i]` = minimum cost to buy exactly `i` dives
for `i` in `0..dives + m - 1`, with back-pointers. The answer is the minimum
`best[i]` over `i >= dives`; ties go to the smaller `i`, then fewer items.

- [ ] **Step 1: Write tests**: single EUR 45, 10-pack EUR 400, 12 dives:
  total 490 (10-pack x1, single x2); `overbuying allowed when cheaper`:
  single 45, 10-pack 300, 7 dives: 10-pack x1, total 300, `divesCovered` 10;
  no packages: 5 singles; `mixed currencies stay apart`: singles EUR 45 and
  10-pack THB 12000, currency EUR, 12 dives: 12 singles only; dives 0: null;
  no qualifying rows: null; `singlesOnlyMix` 12 dives: 540.
- [ ] **Step 2: Run, expect FAIL.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run, expect PASS.**
- [ ] **Step 5: Commit** `feat(dive-centers): cheapest dive package mix`.

### Task 5: Prices card on the centre page

**Files:**
- Modify: `dive_center_card_ids.dart` (add `prices` after `rentalGear`, with
  its `localizedDisplayName`), `dive_center_edit_cards.dart` (an `EditCard`
  for prices; add to `diveCenterOptionalCards`),
  `dive_center_detail_page_editing.dart` (`onSittingStart` loads the list),
  `dive_center_detail_page_body.dart` (`_framed(DiveCenterCardId.prices, ...)`
  after rental gear)
- Create: `lib/features/dive_centers/presentation/editing/dive_center_prices_sitting.dart`
  (`final diveCenterPriceList = SittingList<DiveCenter, DiveCenterPrice>(key:
  'diveCenter.prices', cardId: DiveCenterCardId.prices.name, ...)`, diff
  write as `diveCenterRentalList`, also writes `pricesAsOf` through the
  session's centre)
- Create: `lib/features/dive_centers/presentation/widgets/prices_section.dart`
  (`PricesSection({required String centerId, EditSession? editing, EditSession? shown})`)
- Create: `lib/features/dive_centers/presentation/widgets/price_edit_sheet.dart`
  (kind chooser for Add price: the 7 predefined kinds and Custom; fields
  label, dive count for packages, amount, `CurrencyPickerField`, unit, notes)
- Create: `lib/features/dive_centers/presentation/price_labels.dart`
  (`String priceKindName(AppLocalizations, PriceKind)`,
  `String priceUnitSuffix(AppLocalizations, PriceUnit)`, exhaustive switches)
- ARB keys under `diveCenters_prices_*`
- Test: `test/features/dive_centers/presentation/widgets/prices_section_test.dart`,
  `test/features/dive_centers/presentation/editing/dive_center_prices_sitting_test.dart`

Rules: view mode hides the card when the centre has no prices; a package row
shows its per-dive price; new row currency = currency of the last row added
on this centre in this sitting or stored, else null (diver default); "as of"
shows the month and year; the editor offers "Set as of today".

- [ ] **Step 1: Write widget tests**: no prices hides the card in view mode;
  three prices render label, `formatMoney` amount and unit suffix; a 10-dive
  EUR 400 package shows "EUR 40" per dive; editing adds a single dive and
  Save creates it; a new row after an EUR row defaults to EUR; reorder
  persists `sortOrder`; 30 rows lay out at 375 px width without overflow.
- [ ] **Step 2: Run, expect FAIL.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run, plus `dive_center_detail_page_unlock_test.dart` and
  `test/shared/widgets/record_editing/record_card_ids_test.dart`, expect PASS.**
- [ ] **Step 5: Commit** `feat(dive-centers): price list card`.

### Task 6: Centre tag scope

**Files:** follow the tag scout list exactly:
- `tag.dart` (`centers` member, `everywhere`, `table` arm),
  `tag_scope_tables.dart` (`diveCenterTagScopeTable`: `applies_to_centers`,
  `dive_center_tags`, `dive_center_id`, `diveCenterTags`,
  `sweepsOrphanLinks: true`), `tag_row_mapper.dart`,
  `tag_scope_labels.dart`, `tag_usage_messages.dart`,
  `import_tag_scopes.dart`, UDDF scope flag export/import,
  `dive_center_repository.dart` delete (`TagLinkRepository(TagScope.centers).deleteLinksFor([id])`)
- Centre UI: `DiveCenterCardId.tags`, an `EditCard` using
  `TagFormBlock(scope: TagScope.centers)`, `diveCenterTagsList` SittingList
  using `TagLinkRepository(TagScope.centers).replaceTags`, a view card reading
  `tagsForItemProvider((scope: TagScope.centers, itemId: id))` whose chips set
  `diveCenterQueryProvider` to the tags condition and go to `/dive-centers`
- Query: `dive_center_query_entity.dart` `tags` relation (junction on
  `dive_center_tags`, `labelKey: 'query_centers_tags'`), then
  `python3.14 scripts/codegen/gen_query_label_lookup.py`
- ARB: the 7 per-scope keys (`tags_manage_scope_centers`,
  `tags_manage_useForCenters`, `tags_manage_centerCount`,
  `tags_manage_narrowDialog_centers`, `tags_manage_deleteMessage_centers`,
  `tags_manage_bulkDeleteMessage_centers`, `tags_manage_mergeAffected_centers`),
  `tags_manage_scopeRequired` naming centres in every locale,
  `query_centers_tags`, `settings_conflict_field_appliesToCenters`
- Tests: update `tag_test.dart`, `tag_scope_tables_test.dart`,
  `tag_scope_registry_test.dart`, `tag_scope_labels_test.dart`,
  `tag_usage_messages_test.dart`, `import_tag_scopes_test.dart`,
  `tag_scope_required_strings_test.dart`, `record_catalog_guard_test.dart`
  (`_linkTables`), `tag_row_mapper_test.dart`; create
  `test/features/dive_centers/presentation/widgets/dive_center_tags_card_test.dart`

- [ ] **Step 1: Update and write tests**: `TagScope.values` ends with
  `centers`; a tag created after migration applies to centres, an existing
  tag does not; linking a tag to a centre and deleting the centre tombstones
  the link; the centre tags card shows chips and tapping one sets the centre
  query; the centre query `tags in [x]` returns only tagged centres.
- [ ] **Step 2: Run, expect FAIL.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run the listed tests, expect PASS.**
- [ ] **Step 5: Commit** `feat(tags): tag dive centres`.

### Task 7: Compare centres on the list

**Files:**
- Modify: the centre list tile(s) (`compact_dive_center_list_tile.dart` and
  the list content's tiles) to show the single-dive price
- Modify: the centre list sort options (wherever the list's sort enum lives
  beside `dive_center_list_content.dart`) to add `singleDivePrice`
- Create: `lib/features/dive_centers/domain/services/dive_center_price_sort.dart`
  (`int compareBySingleDivePrice(DiveCenterPrice? a, DiveCenterPrice? b, {required String defaultCurrency})`)
- Create a provider `singleDivePricesProvider`
  (`FutureProvider<Map<String, DiveCenterPrice>>` keyed by centre id, the
  cheapest singleDive row per centre, one query)
- Test: `test/features/dive_centers/domain/services/dive_center_price_sort_test.dart`,
  extend `dive_center_list_page_test.dart`

Order: the default currency first, other currencies alphabetically, amount
ascending within a currency, centres without a single-dive price last.

- [ ] **Step 1: Write tests** for the comparator (EUR default: EUR 40, EUR 45,
  THB 1500, none) and the tile showing "EUR 45".
- [ ] **Step 2: Run, expect FAIL.** **Step 3: Implement.** **Step 4: PASS.**
- [ ] **Step 5: Commit** `feat(dive-centers): compare centres by single-dive price`.

### Task 8: Trip cost lines (data)

**Files:**
- Create: `lib/features/trips/domain/entities/trip_cost.dart`
- Create: `lib/features/trips/data/repositories/trip_cost_repository.dart`
- Create: `lib/features/trips/presentation/providers/trip_cost_providers.dart`
- Modify: `trip_repository.dart` `_deleteTripInner` (call
  `TripCostRepository().deleteByTripId(id)` in the transaction)
- Test: `test/features/trips/data/repositories/trip_cost_repository_test.dart`

**Interfaces (produces):**
- `enum TripCostStatus { planned, paid }`
- `class TripCost extends Equatable`: `id`, `tripId`, `diverId`,
  `diveCenterId`, `sourcePriceId`, `kind` (`PriceKind`), `description`,
  `quantity` (double), `unitAmount`, `currency`, `status`, `paidOn`
  (`DateTime?`), `notes`, `sortOrder`, `createdAt`, `updatedAt`;
  `double get total => quantity * unitAmount`; `copyWith` with sentinels for
  nullable fields.
- `class TripCostRepository`: `watchChanges()`,
  `Future<List<TripCost>> getForTrip(String tripId, {required String diverId, bool includeSideTrips = true})`
  (filters `diver_id = diverId`; side trips via `tripDivesScopeSql`'s
  `sideTripIdsSql`), `getById`, `create`, `update`, `delete`,
  `Future<void> deleteByTripId(String tripId)` (tombstones each),
  `static TripCost fromRow(TripCostRow)`.
- `tripCostRepositoryProvider`; `tripCostsProvider`
  (`FutureProvider.family<List<TripCost>, String>` reading the validated
  current diver id).

- [ ] **Step 1: Write tests**: create marks `tripCosts` pending;
  `other diver lines are hidden`; a parent trip includes a side trip's lines
  and a side trip excludes its parent's; deleting the trip tombstones its
  lines; a paid line round-trips `paidOn`.
- [ ] **Step 2: FAIL. Step 3: implement. Step 4: PASS.**
- [ ] **Step 5: Commit** `feat(trips): trip cost lines`.

### Task 9: Trip cost summary, expected dives, Costs tab

**Files:**
- Create: `lib/features/trips/domain/services/trip_cost_summary.dart`
- Create: `lib/features/trips/domain/services/trip_expected_dives.dart`
- Create: `lib/features/trips/presentation/widgets/costs/trip_costs_tab.dart`,
  `trip_cost_line_sheet.dart`, `trip_cost_totals.dart`
- Modify: `trip_detail_tab.dart` (`costs` after `dives`; doc says seven),
  `trip_detail_tabs.dart` (label, view, controller length),
  `trip_detail_page.dart` (length uses `TripDetailTab.values.length`
  already), any exhaustive switch over `TripDetailTab` / `TripCardId`
  (`TripCardId.costs`, its `localizedDisplayName` and `tab`)
- ARB `trips_detail_tab_costs`, `trips_costs_*`
- Test: `test/features/trips/domain/services/trip_cost_summary_test.dart`,
  `trip_expected_dives_test.dart`,
  `test/features/trips/presentation/widgets/costs/trip_costs_tab_test.dart`,
  update `trip_detail_tabs_test.dart`

**Interfaces (produces):**
- `sealed class TripCostEntry`; `TripCostLineEntry(TripCost cost, {String? sideTripName})`;
  `TripCostFillEntry({required int fills, required double amount, required String currency})`
  (one per currency, from non-package fills with a cost);
  `TripCostDiveEntry({required String diveId, required int? diveNumber, required double amount, required String currency})`.
- `class TripCurrencyTotal { final String currency; final double paid; final double planned; final double? perDive; }`
- `class TripCostSummary { final List<TripCostEntry> entries; final List<TripCurrencyTotal> totals; }`
- `TripCostSummary buildTripCostSummary({required List<TripCost> lines, required List<TripCylinderEvent> fills, required List<Dive> divesWithCost, required int loggedDives, required String defaultCurrency, Map<String, String> sideTripNames = const {}})`:
  paid = paid lines + fills + dive costs; planned = planned lines;
  `perDive = paid / loggedDives` when `loggedDives > 0`; totals ordered by
  paid then planned descending, then code (as `sumByCurrency`).
- `int? expectedTripDives(Trip trip, {required int loggedDives})`:
  `expectedDives` ?? (`divesPerDayTarget` x `durationDays`) ?? (`loggedDives`
  when > 0) ?? null.

UI rules: line tap opens the sheet; Add line defaults status Paid with
`paidOn` = trip start date; "Mark paid" sets status paid and `paidOn` =
today; fill and dive rows are read-only and open Cylinders / the dive;
empty state explains the tab with both buttons; side-trip lines show the
side trip name.

- [ ] **Step 1: Write tests**: summary with EUR paid 400 + 125, fills EUR 24
  (one package fill EUR 30 excluded), dive cost EUR 45, planned EUR 80, 11
  logged dives: paid 594, planned 80, perDive 54.0; EGP 300 is its own
  total; zero logged dives gives `perDive` null; expected dives: override
  12 wins, else 2 per day over 6 days is 12, else logged 9, else null; tab
  renders entries and totals; Mark paid sets `paidOn` today; a trip with 50
  lines scrolls; the trip has seven tabs.
- [ ] **Step 2: FAIL. Step 3: implement. Step 4: PASS.**
- [ ] **Step 5: Commit** `feat(trips): costs tab with paid and planned totals`.

### Task 10: Estimate from prices

**Files:**
- Create: `lib/features/trips/presentation/widgets/costs/trip_cost_estimate_sheet.dart`
- Create: `lib/features/trips/domain/services/trip_cost_estimate.dart`
  (`List<TripCost> plannedLinesFor({required String tripId, required String diverId, required String centerId, required DiveMix mix, required Map<DiveCenterPrice, double> extras})`,
  each line `status: planned`, `sourcePriceId` set, `unitAmount` = price
  amount, `description` = the price's label or kind name supplied by caller)
- Test: `test/features/trips/domain/services/trip_cost_estimate_test.dart`,
  `test/features/trips/presentation/widgets/costs/trip_cost_estimate_sheet_test.dart`

Rules: centre chooser lists the trip's centres first (from its dives and
lines), then the rest; dive count starts at `expectedTripDives`, editable;
the sheet shows the suggestion, its total and the singles-only comparison;
with more than one dive currency it offers a currency choice; extras are
checkbox rows with quantity; Add creates the lines.

- [ ] **Step 1: Write tests**: 12 dives at single 45 / 10-pack 400 yields two
  planned lines (10-pack x1 400, single x2 45) with `sourcePriceId`;
  `planned line keeps its amount after price edit` (edit the price row to
  50, the line still reads 45); a centre with no dive prices shows the
  extras only; the sheet shows "EUR 490" and "12 singles: EUR 540".
- [ ] **Step 2: FAIL. Step 3: implement. Step 4: PASS.**
- [ ] **Step 5: Commit** `feat(trips): estimate trip costs from a centre's prices`.

### Task 11: Dive cost

**Files:**
- Modify: `Dive` entity (`cost`, `costCurrency`, copyWith clear flags,
  props), `dive_repository_impl.dart` (create/update companions, both
  mappers), `dive_uncombine_service.dart`, `dive_merge_builder.dart`
  (`_firstNonNull`), census lists (`dive_consolidation_field_fill.dart` as a
  fill group `['cost','cost_currency']`, `dive_mirror_fields.dart`
  unmirrored, `planned_dive_fill_fields.dart` human,
  `dive_deco_status_providers.dart` `_irrelevantDiveColumns`),
  `dive_copy_with_clear_test.dart` map
- Create: `lib/features/dive_log/domain/services/dive_cost_suggestion.dart`
  (`DiveCenterPrice? suggestedDivePrice({required double? currentCost, required List<DiveCenterPrice> centerPrices, required bool tripHasPaidPackageFromCenter})`:
  null when a cost is set or the trip has a paid divePackage line from the
  centre; else the cheapest singleDive row)
- Modify: `dive_details_fields.dart` (a cost `EditField`),
  `dive_details_card_editor.dart` (a `DiveCostRow` after `DiveCenterRow`),
  new `dive_cost_row.dart` (amount field + `CurrencyPickerField` + the "EUR
  45 from price list" action), `dive_detail_details_section.dart` (show the
  cost when set), bulk edit (`BulkField.cost` with currency; every exhaustive
  `BulkField` switch the scout listed)
- ARB `diveLog_cost_*`
- Test: `test/features/dive_log/domain/services/dive_cost_suggestion_test.dart`,
  `test/features/dive_log/presentation/widgets/dive_detail/editing/dive_cost_row_test.dart`,
  repository round trip in the existing dive repository test file, the
  census tests

- [ ] **Step 1: Write tests**: suggestion returns the EUR 45 single when no
  cost and no paid package; null when the trip has a paid 10-pack from that
  centre; null when the dive already has a cost; tapping the offer fills
  45 / EUR and nothing is stored before Save; cost round-trips through the
  repository; bulk edit sets cost on two dives.
- [ ] **Step 2: FAIL. Step 3: implement. Step 4: PASS** (plus each census
  test the change touches).
- [ ] **Step 5: Commit** `feat(dive-log): record what a dive cost`.

### Task 12: Insights, Dive spending

**Files:**
- Create: `lib/features/insights/domain/reports/dive_spending.dart`
- Create: `lib/features/insights/data/repositories/dive_spending_repository.dart`
- Create: `lib/features/insights/presentation/providers/dive_spending_providers.dart`
  (`spendingCurrencyProvider` `StateProvider<String?>`, `diveSpendingProvider`)
- Create: `lib/features/insights/presentation/widgets/dive_spending_section.dart`
  (built like `CostOfOwnershipSection`)
- Modify: `insights_social_page.dart` (after Top dive centres)
- Test: `test/features/insights/domain/reports/dive_spending_test.dart`,
  `test/features/insights/presentation/widgets/dive_spending_section_test.dart`

**Interfaces (produces):**
- `class SpendingSource { final double amount; final String? currency; final DateTime date; final String? centerId; final String? tripId; final String? diveId; }`
- `class CurrencySpending { final String currency; final double total; final double? perDive; final List<(int, double)> byYear; final List<(String?, double)> byCenter; }`
- `class DiveSpending { final List<CurrencySpending> byCurrency; }`
- `DiveSpending buildDiveSpending({required List<SpendingSource> sources, required Map<String, int> loggedDivesByTrip, required String defaultCurrency})`:
  per currency, `perDive = total / costedDives`, where costedDives counts
  each dive with its own cost in that currency once, plus the logged dives
  of each trip with paid lines or fills in that currency (a dive both on
  such a trip and with its own cost counts once).
- `DiveSpendingRepository.load(String diverId)` returns the sources (own
  paid lines by `paid_on`, non-package fills with a cost on the diver's
  trips by fill date, dive costs by dive date) and `loggedDivesByTrip`.

- [ ] **Step 1: Write tests**: `per dive divides by costed dives only`
  (15,000 dives, one trip of 10 dives with EUR 400 paid: perDive 40);
  planned lines excluded; package fills excluded; years bucket by `paid_on`;
  two currencies stay separate; section shows the empty state with no
  sources and a currency dropdown with two currencies.
- [ ] **Step 2: FAIL. Step 3: implement. Step 4: PASS.**
- [ ] **Step 5: Commit** `feat(insights): dive spending`.

### Task 13: Agent access

**Files:**
- Create: `lib/features/agent_access/data/writes/families/center_price_writes.dart`
  (`name: 'center_prices'`, `table: 'dive_center_prices'`,
  `parent: ChildOf(entity: 'centers', field: 'center_id', column: 'dive_center_id')`,
  `amount` `FieldCodec.number(min: 0)`, `currency` `currencyCodec`, kind and
  unit `enumName`)
- Create: `.../families/trip_cost_writes.dart` (`name: 'trip_costs'`, child of
  trips, `diverId` from the caller's diver, cost without currency guard as
  `trip_cylinder_writes.dart`)
- Modify: `dive_writes.dart` (`cost`, `cost_currency` fields, create and
  `_scalars`), `center_writes.dart` (`tags` relation with an
  `applies_to_centers` block, as `site_writes.dart`), `write_catalog.dart`,
  `record_repositories.dart`, records (`site_records.dart` price child entity
  and centre `tags` block; `trip_records.dart` cost child entity),
  documents (`site_documents.dart`, `trip_documents.dart`,
  `dive_document.dart` `cost` / `cost_currency`)
- Modify: `test/architecture/agent_write_coverage_covered.dart` (every new
  repository write verb), regenerate SQL notes
- Test: extend `center_writes_test.dart`, `dive_writes_test.dart`, create
  `trip_cost_writes_test.dart`, `center_price_writes_test.dart`, and the
  `*_records_test.dart` files the catalogue guard requires

- [ ] **Step 1: Write tests**: an agent creates a EUR 45 single dive price
  on a centre; creates a paid trip cost line owned by the caller's diver;
  sets a dive's cost; tags a centre and is refused a tag without the centre
  scope.
- [ ] **Step 2: FAIL. Step 3: implement. Step 4: PASS** (plus
  `record_catalog_guard_test.dart`, `schema_resource_test.dart`; the hook
  runs `test/architecture/`).
- [ ] **Step 5: Commit** `feat(agent-access): write centre prices, trip costs, dive cost and centre tags`.

### Task 14: Finish

- [ ] `dart format .`, `flutter analyze` (whole repo), the test files changed
  by path; `flutter gen-l10n` clean.
- [ ] After screenshots (headless goldens): centre page prices + tags (phone
  and desktop, light and dark), centre list with price, trip Costs tab and
  estimate sheet, dive Details cost row, Manage Tags scope, Insights Dive
  spending.
