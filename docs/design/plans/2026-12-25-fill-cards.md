# Fill Cards Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline in one session. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A prepaid fill card is a gear item; each tank on a dive can name one and how many fills it took; fills left, the dive's share of the price and an expiry reminder are worked out from that.

**Architecture:** `EquipmentType.fillCard` joins the Consumables family, with four per-type attributes. Two nullable columns on `dive_tanks` hold the link and its count. Everything a diver reads (fills left, price per fill, a dive's share, used up) is a pure function over the card and its links; nothing derived is stored.

**Tech Stack:** Flutter, Drift (SQLite), Riverpod, flutter_local_notifications, ARB localization (12 locales).

**Spec:** `docs/design/specs/2026-12-25-fill-cards-design.md`. Read it first; this plan argues from it.

## Global Constraints

- Schema rung **660** (main holds 620; open PRs claim 630, 640, 641, 642, 650). `minimumCompatibleSchemaVersion` rises to **660**. Re-check both against `origin/main` and open PRs before the first push; renumber rung, floor, test file name and comments together.
- Tables and rungs never go in `database.dart`: the column in `tables/dive_tables.dart`, the helper in a new `migrations/helpers/fill_card_migrations.dart`, the backstop in `before_open_child_columns.dart`.
- Every new string in all 12 ARB files (`ar de en es fr he hu it ja nl pt zh`), inserted beside a key of the same feature group; Arabic plurals need `two`, `few` and `many`; wrap only the varying words in a plural. Run `flutter gen-l10n` after ARB edits.
- Presentation code reads typed numbers with `readNumber`, opens dates with `showAppDatePicker`, and takes colours, type, spacing and radii from `docs/developer/ui-conventions.md`.
- Money through `formatMoney`; dates through the diver's date format.
- No file over 800 lines. `tank_editor.dart` is at 1,793: new editor code goes in its own file.
- Tests: run only the files written or changed, by path, with `TMPDIR=<scratchpad>/tmp`; background runs under `timeout 900`. Codegen is `dart run build_runner build --delete-conflicting-outputs`, never with `--build-filter`.
- A test that replaces process-wide state restores it in `addTearDown`. Test imports of `database.dart` need `show` clauses.
- No em-dashes, no emojis, no mention of any AI tool, in code, comments, commits or docs.
- `dart format .` and `flutter analyze` before every commit. Commit per task as `feat(equipment): ...` or `feat(dive-log): ...`.

## Review Focus

Failure modes the spec implies that the task tests below would otherwise miss. Each has a pinned test in the task named.

1. **A card with a price and no capacity, or capacity 0.** Expected: no price per fill, no division by zero, the dive shows fills and no money. Task 3.
2. **A dive drawing from two cards priced in different currencies.** Expected: one amount per currency, never summed. Task 3.
3. **A card unshared or transferred after its fills were logged.** Expected: stored links survive the next save of those dives; only a new link is refused. Task 5.
4. **A peer deletes the card.** Expected: both columns cleared, the tank stamped and staged, on the local delete, the diver delete and the remote tombstone. Task 6.
5. **Expiry across a daylight-saving change and under `TZ=Australia/Sydney`.** Expected: "Expires in N days" counts calendar days, and the reminder lands on the lead day at the reminder time. Tasks 2 and 14.
6. **A split or uncombined dive.** Expected: the fill is counted once, on the first part. Task 7.

---

## File Structure

New files:

| File | Responsibility |
| --- | --- |
| `lib/features/equipment/domain/entities/fill_gas_kind.dart` | `FillGasKind` enum and its key mapping |
| `lib/features/equipment/domain/services/fill_card_usage.dart` | `FillCardUsage`: capacity, used, left, used up, price per fill, expiry day math |
| `lib/features/dive_log/domain/services/fill_card_rules.dart` | Mix-to-kind match, pickable, ordering, suggestion, default fills, a dive's share |
| `lib/features/dive_log/data/repositories/fill_card_links.dart` | Link validation before a tank write |
| `lib/features/equipment/data/repositories/fill_card_repository.dart` | Read-only queries: fills used per card, dives on a card |
| `lib/features/equipment/presentation/providers/fill_card_providers.dart` | Cards, usages, dives-on-card providers |
| `lib/features/equipment/presentation/utils/fill_card_text.dart` | "5 of 8 left", "Used up, 1 over", "Expires in N days" |
| `lib/features/equipment/presentation/widgets/fill_card_fills_card.dart` | The Fills section of a card's page |
| `lib/features/dive_log/presentation/widgets/tank_fill_card_picker.dart` | Picker, Fills number and suggestion line for a tank |
| `lib/features/equipment/domain/services/fill_card_reminder_plan.dart` | When a card reminds |
| `lib/core/database/migrations/helpers/fill_card_migrations.dart` | The v660 column helper |

---

### Task 1: The gear type

**Files:**
- Modify: `lib/core/constants/app_enums.dart` (add `fillCard('Fill Card')` before `other`, with a comment citing #6093)
- Modify: `lib/features/equipment/domain/constants/equipment_type_groups.dart` (`consumables`), `equipment_type_order.dart` (all three lists, after `battery`), `equipment_type_synonyms.dart`, `lib/features/equipment/presentation/utils/equipment_type_icon.dart`, `equipment_enum_display.dart`, `lib/features/equipment/figure/domain/figure_placement.dart` (`trayTypes`, `zones: []`), `lib/core/buoyancy/gear_feature.dart` (`=> 0.0`), `equipment_attribute_catalog.dart` (`_noAppearance`)
- Modify: all 12 `lib/l10n/arb/app_*.arb` (`enum_equipmentType_fillCard`)
- Test: `test/features/equipment/domain/equipment_type_fill_card_test.dart` (model: `equipment_type_bag_test.dart`)

**Interfaces:**
- Produces: `EquipmentType.fillCard`; `EquipmentItem.isFillCard` (`type == EquipmentType.fillCard`) in `equipment_item.dart`.

- [ ] **Step 1: Write the failing test.** Copy the bag test's assertions for the new type:

```dart
test('a fill card is a consumable with no place on the figure or scale', () {
  expect(EquipmentType.fillCard.group, EquipmentTypeGroup.consumables);
  expect(EquipmentType.fillCard.name, 'fillCard');
  expect(trayTypes, contains(EquipmentType.fillCard));
  expect(EquipmentAttributeCatalog.hasColor(EquipmentType.fillCard), isFalse);
});
test('every locale names it, and not in English', () { /* as the bag test loops locales */ });
test('its synonyms find it', () {
  for (final word in ['fill card', 'air card', 'gas card', 'punch card']) {
    expect(equipmentTypeSynonyms[EquipmentType.fillCard], contains(word));
  }
});
```

Read the bag test first and use its real helper names for the locale loop, the dry mass check (`0.0`) and the synonym lookup.

- [ ] **Step 2: Run it; expect a compile failure on `EquipmentType.fillCard`.**

`TMPDIR=<scratchpad>/tmp flutter test test/features/equipment/domain/equipment_type_fill_card_test.dart`

- [ ] **Step 3: Add the enum value and satisfy every exhaustive switch and list.** `flutter analyze` names each switch still missing the case. Icon: `Icons.confirmation_number_outlined` unless the icon conventions name a better one. Translate the label in every locale (for example de "Füllkarte", fr "Carte de gonflage", es "Tarjeta de cargas", nl "Vulkaart", it "Tessera ricariche"); check each against the l10n guard tests in Step 5.

- [ ] **Step 4: `flutter gen-l10n`, then run the test; expect PASS.**

- [ ] **Step 5: Run the tests that enumerate types, by path:** `test/features/equipment/domain/equipment_type_order_test.dart` (or the file that pins the three lists; find it with `grep -rl kCanonicalTypeOrder test`), `equipment_type_bag_test.dart`, and the ARB guards under `test/l10n/` that scan new strings. Fix what they name.

- [ ] **Step 6: Commit** `feat(equipment): fill card gear type`.

---

### Task 2: Card attributes and item getters

**Files:**
- Create: `lib/features/equipment/domain/entities/fill_gas_kind.dart`
- Modify: `equipment_attribute_catalog.dart` (`EquipmentAttrKeys`, `EquipmentAttributeDef.allowsFutureDate`, `_byType[fillCard]`, `attributesFor`), `equipment_item.dart` (getters), `lib/features/equipment/presentation/widgets/equipment_attribute_form_section.dart` (date picker), `lib/features/equipment/presentation/utils/equipment_attribute_l10n.dart`, 12 ARB files
- Test: `test/features/equipment/domain/fill_card_attributes_test.dart`; extend `test/features/equipment/domain/equipment_attribute_catalog_test.dart` (expected key list for the type); `test/features/equipment/presentation/widgets/fill_card_expiry_field_test.dart`

**Interfaces:**
- Produces:

```dart
enum FillGasKind { air, nitrox, trimix, any;
  static FillGasKind fromKey(String? key); // unknown or null reads as any
}
// EquipmentAttrKeys
static const fillCapacity = 'fill_capacity';
static const fillGasKind = 'fill_gas_kind';
static const otherFillsUsed = 'other_fills_used';
static const expiresOn = 'expires_on';
// EquipmentAttributeDef
final bool allowsFutureDate; // default false
// EquipmentItem
int? get fillCapacity;          // rounded; null when unset or below 1
FillGasKind get fillGasKind;
int get otherFillsUsed;         // rounded; never below 0
DateTime? get fillCardExpiresOn; // the stored local calendar day
```

- [ ] **Step 1: Write the failing tests.**

```dart
test('a card lists its four attributes and no buoyancy, weight or colour', () {
  final keys = [for (final d in EquipmentAttributeCatalog.attributesFor(EquipmentType.fillCard)) d.key];
  expect(keys.take(4), ['fill_capacity', 'fill_gas_kind', 'other_fills_used', 'expires_on']);
  expect(keys, isNot(contains(EquipmentAttrKeys.buoyancyKg)));
  expect(keys, isNot(contains(EquipmentAttrKeys.dryWeightKg)));
  expect(keys, contains(EquipmentAttrKeys.identifier));
  expect(keys, contains(EquipmentAttrKeys.passportId)); // system, kept on save
});
test('getters read whole numbers and reject nonsense', () {
  // capacity 8.0 -> 8; 0 and -3 -> null; other used -2 -> 0; kind 'bogus' -> any; unset kind -> any
});
test('only expires_on may be in the future', () {
  final future = [for (final d in EquipmentAttributeCatalog.attributesFor(EquipmentType.fillCard)) if (d.allowsFutureDate) d.key];
  expect(future, ['expires_on']);
  expect(EquipmentAttributeCatalog.attributesFor(EquipmentType.tank).any((d) => d.allowsFutureDate), isFalse);
});
```

Widget test: pump the attribute form section for a fill card, tap the Expires field, and assert the date picker's `lastDate` is after today (find the `DatePickerDialog` and read `lastDate`); for a tank's `last_hydro_test` it is today, as before.

- [ ] **Step 2: Run; expect failures.**

- [ ] **Step 3: Implement.** `attributesFor` drops `buoyancyKg` and `dryWeightKg` from `universal` for `fillCard` only (filter by key; keep `identifier` and `passportId`). The date field uses `lastDate: def.allowsFutureDate ? DateTime(now.year + 30) : now` and clamps `initialDate` only when the date may not be in the future. Labels: `attrLabel_fill_capacity` "Fills", `attrLabel_fill_gas_kind` "Gas", `attrChoice_fill_gas_kind_{air,nitrox,trimix,any}` "Air", "Nitrox", "Trimix", "Any gas", `attrLabel_other_fills_used` "Other fills used", `attrLabel_expires_on` "Expires".

- [ ] **Step 4: gen-l10n, run the three test files plus `test/features/equipment/presentation/utils/equipment_attribute_l10n_test.dart`; expect PASS.**

- [ ] **Step 5: Commit** `feat(equipment): fill card attributes`.

---

### Task 3: Usage and rules (pure)

**Files:**
- Create: `lib/features/equipment/domain/services/fill_card_usage.dart`, `lib/features/dive_log/domain/services/fill_card_rules.dart`
- Modify: `lib/features/dive_log/domain/entities/dive_tank.dart` (the two fields, in the domain only; Task 5 stores them)
- Test: `test/features/equipment/domain/fill_card_usage_test.dart`, `test/features/dive_log/domain/fill_card_rules_test.dart`, `test/features/dive_log/domain/entities/dive_tank_fill_card_test.dart`

**Interfaces:**
- Consumes: Task 2 getters.
- Produces:

```dart
// DiveTank
final String? fillCardId;   // the card this tank was filled from (issue #6093); user-authored
final int? fillCardFills;   // how many fills it took; null without a card
DiveTank copyWith({..., String? fillCardId, int? fillCardFills, bool clearFillCard = false});

class FillCardUsage extends Equatable {
  final int? capacity; final int usedOnDives; final int otherUsed;
  final double? pricePerFill; final String? currency;
  int? get left;      // capacity - usedOnDives - otherUsed; null without capacity
  bool get usedUp;    // left != null && left <= 0
  int get over;       // max(0, -left), 0 without capacity
  int get used;       // usedOnDives + otherUsed
  factory FillCardUsage.of(EquipmentItem card, {required int usedOnDives});
}
/// Whole calendar days from [today] to [expiresOn]; negative once past.
int daysUntil(DateTime expiresOn, DateTime today);

// fill_card_rules.dart
FillGasKind? gasKindOfMix(GasMix mix);                 // null for pure oxygen
bool cardMatchesMix(FillGasKind kind, GasMix mix);     // any, or equal
bool cardIsPickable(EquipmentItem card, FillCardUsage usage, DateTime diveDate);
List<EquipmentItem> orderCardsForMix(List<EquipmentItem> cards, GasMix mix); // exact kind, then any, then the rest; by name within each
int defaultFillsFor(TankRole role);                    // 2 for twinSet, else 1
EquipmentItem? suggestedFillCard({required DiveTank tank, required DateTime diveDate,
  required List<EquipmentItem> cards, required Map<String, FillCardUsage> usages});
typedef DiveFillShare = ({int fills, Map<String, double> byCurrency});
DiveFillShare diveFillShare(Iterable<DiveTank> tanks, Map<String, EquipmentItem> cardsById,
  Map<String, FillCardUsage> usages, {required String defaultCurrency});
```

- [ ] **Step 1: Write the failing tests,** one per rule in the spec, with these values:

```dart
// usage
// 8-fill card, EUR 75, 2 used on dives, 1 other -> left 5, usedUp false, pricePerFill 9.375, currency 'EUR'
// capacity 8, used 9 -> left -1, usedUp true, over 1
// no capacity -> left null, usedUp false, over 0, pricePerFill null   (Review Focus 1)
// price 75, capacity unset -> pricePerFill null; a stored capacity of 0 reads as unset
// daysUntil(DateTime(2027,3,28), DateTime(2027,3,27)) == 1 across the EU DST change;
//   daysUntil(d, d) == 0; a past date is negative               (Review Focus 5)

// rules
// air 21% -> air; 32% -> nitrox; 18/45 -> trimix; 100% O2 -> null
// cardMatchesMix(any, oxygen) true; (nitrox, oxygen) false
// pickable: active, left 1, no expiry -> true; usedUp -> false; status retired/sold/lost/wanted -> false;
//   dive the day after expiry -> false; dive on the expiry day -> true
// suggestion: none when tank has a card, is a hose, has a trip cylinder, or the dive is before purchaseDate;
//   exact-kind card beats an any-gas card; of two exact cards the earlier expiry wins,
//   then the earlier purchase date; a card with an expiry beats one with none
// defaultFillsFor(TankRole.twinSet) == 2; every other role 1
// share: twinset 2 fills on a EUR 320 / 10 card + stage 1 fill on a GBP 60 / 8 card
//   -> fills 3, byCurrency {'EUR': 64.0, 'GBP': 7.5}             (Review Focus 2)
// share: a card with no price per fill adds fills and no money; null currency uses defaultCurrency
// share: a tank whose cardId is not in cardsById adds nothing
// entity: copyWith carries both fields; clearFillCard nulls both; two tanks differing only in
//   fillCardFills are not equal
```

- [ ] **Step 2: Run both files; expect failures.**
- [ ] **Step 3: Implement the two files and the entity fields (constructor, `copyWith`, `props`).** A hose row is `!tank.role.isCylinder`. `daysUntil` compares `DateTime.utc(y, m, d)` of each side so DST never shifts it.
- [ ] **Step 4: Run both; expect PASS. Also run with `TZ=Australia/Sydney` prefixed.**
- [ ] **Step 5: Commit** `feat(equipment): fill card usage and rules`.

---

### Task 4: Schema v660

**Files:**
- Modify: `lib/core/database/tables/dive_tables.dart` (after `tripCylinderId`), `lib/core/database/database.dart` (`currentSchemaVersion = 660`, `minimumCompatibleSchemaVersion = 660` with a "Raised 590 -> 660" paragraph in the existing voice, `migrationVersions`, the `part` list), `lib/core/database/migrations/ladder/rungs_v454_onward.dart`, `lib/core/database/migrations/before_open_child_columns.dart`, `lib/core/database/open_check/expected_structure.dart`, `lib/core/database/performance_indexes.dart`
- Create: `lib/core/database/migrations/helpers/fill_card_migrations.dart`
- Test: `test/core/database/migration_v660_fill_card_link_test.dart` (model: `migration_v590_affiliation_numbers_test.dart`)

**Interfaces:**
- Produces: `DiveTanks.fillCardId` (`text().nullable().references(Equipment, #id, onDelete: KeyAction.setNull)`), `DiveTanks.fillCardFills` (`integer().nullable()`), index `idx_dive_tanks_fill_card` on `dive_tanks(fill_card_id)`, `_assertFillCardLinkColumns()`.

- [ ] **Step 1: Write the migration test** with the v590 test's four cases: ladder and floor (`currentSchemaVersion` at or above 660, floor 660, 660 in `migrationVersions`); a v620 database with a tank upgrades and the tank reads null in both columns; `beforeOpen` heals a database at 660 missing the columns; a fresh database and an upgraded one have the same `dive_tanks` columns and the index.
- [ ] **Step 2: Run; expect failure.**
- [ ] **Step 3: Implement.** Helper:

```dart
/// dive_tanks.fill_card_id and fill_card_fills (v660, issue #6093). Columns
/// and an index, no backfill. Called from the v660 rung and the beforeOpen
/// backstop.
Future<void> _assertFillCardLinkColumns() async {
  await _addColumnIfMissing('dive_tanks', 'fill_card_id',
      'TEXT REFERENCES equipment(id) ON DELETE SET NULL');
  await _addColumnIfMissing('dive_tanks', 'fill_card_fills', 'INTEGER');
  await customStatement('CREATE INDEX IF NOT EXISTS idx_dive_tanks_fill_card '
      'ON dive_tanks(fill_card_id)');
}
```

Follow how `_assertTripCylindersSchema` creates its index if it uses another form. Rung: `if (from < 660) await _assertFillCardLinkColumns();` then `reportProgress()`, with a comment in the v590 voice saying the floor moves and why.

- [ ] **Step 4: Run codegen in the background (unfiltered); wait for its exit.**
- [ ] **Step 5: Run the migration test and `test/core/database/open_check/expected_structure_test.dart`; expect PASS.** Run `dart run tool/generate_sql_column_notes.dart` (the column doc comments feed it).
- [ ] **Step 6: Commit** `feat(dive-log): dive tank fill card link columns (v660)`.

---

### Task 5: The link on a tank

**Files:**
- Modify: `lib/features/dive_log/data/services/hose_row_values.dart`, `lib/features/dive_log/data/repositories/dive_repository_impl.dart` (three tank writes near 2939, 3313, 3361; two read mappers near 5795, 6271; bulk undo near 9759)
- Create: `lib/features/dive_log/data/repositories/fill_card_links.dart`
- Test: `test/features/dive_log/data/repositories/fill_card_links_test.dart`, `test/features/dive_log/data/repositories/dive_repository_fill_card_test.dart`; extend `test/features/dive_log/data/services/hose_row_values_test.dart`

**Interfaces:**
- Consumes: Task 3's `DiveTank.fillCardId` / `fillCardFills`; Task 4's columns.
- Produces:

```dart
// fill_card_links.dart
class FillCardLinkCheck {
  final Set<String> existing; // every fill card id in the database
  final Set<String> visible;  // owned by the dive's diver, or shared with it
  /// The link and count to store for a tank. [stored] is the card the tank
  /// row already holds, null for a new tank.
  ({String? cardId, int? fills}) resolve({required String? cardId, required int? fills, required String? stored});
}
Future<FillCardLinkCheck> loadFillCardLinkCheck(AppDatabase db, {required String? diverId});
Future<Map<String, String>> storedFillCardLinks(AppDatabase db, String diveId); // tank id -> card id
```

- [ ] **Step 1: Write the failing tests.**

```dart
// resolve
// (null, 3, stored: null) -> (null, null)
// ('c1', null, stored: null) with c1 visible -> ('c1', 1)
// ('c1', 0, ...) -> ('c1', 1);  ('c1', 2, ...) -> ('c1', 2)
// ('c9', 1, stored: null) with c9 existing but not visible -> (null, null)
// ('c9', 2, stored: 'c9') with c9 existing, not visible -> ('c9', 2)     (Review Focus 3)
// ('gone', 1, stored: 'gone') not existing -> (null, null)
// repository (real test database)
// a dive saved with a tank naming the diver's card reads back the card and count
// a tank naming a regulator's id, or another diver's unshared card, reads back with no card
// a card shared through equipment_shares is accepted
// after the share row is deleted, saving the dive again keeps the link     (Review Focus 3)
// a hose row never stores a card
```

- [ ] **Step 2: Run; expect failures.**
- [ ] **Step 3: Implement.** `loadFillCardLinkCheck` is two queries: all ids with `type = 'fillCard'`; of those, `diver_id = ?1 OR id IN (SELECT equipment_id FROM equipment_shares WHERE diver_id = ?1)` (a null diver sees cards with a null owner only). Load it once per save beside `validSlots`; `createDive` passes `stored: null`, `updateDive` reads `storedFillCardLinks` before its tank writes. Write `fillCardId` and `fillCardFills` in all three tank companions and read them in both mappers. Bulk undo resolves a restored link the same way.
- [ ] **Step 4: Run the three files; expect PASS.**
- [ ] **Step 5: Commit** `feat(dive-log): tanks record their fill card`.

---

### Task 6: Clears and sync

**Files:**
- Modify: `lib/features/equipment/data/repositories/cylinder_gear_links.dart`, `lib/core/services/sync/sync_data_serializer.dart` (the `'equipment'` tombstone arm near 11277), `lib/core/services/sync/sync_service.dart` (`parentRefs['diveTanks']`, `alsoClearedWithParent`), `lib/core/services/sync/conflict_reference.dart`, `lib/features/settings/presentation/widgets/conflict_reference_labels.dart`, `lib/features/settings/presentation/conflicts/catalogue/dive_log_fields.dart`, ARB files (the two conflict labels)
- Test: `test/features/equipment/data/repositories/cylinder_gear_links_fill_card_test.dart`; extend `test/core/services/sync/sync_parent_refs_completeness_test.dart`, `test/features/settings/presentation/widgets/conflict_reference_labels_test.dart`, `test/features/divers/data/repositories/diver_delete_fk_sync_test.dart`; run `test/features/settings/presentation/conflicts/conflict_field_catalogue_coverage_test.dart` and `test/architecture/child_write_restamps_test.dart`

**Interfaces:**
- Consumes: Task 4 columns.
- Produces: `parentRefs` entry `(field: 'fillCardId', parent: 'equipment', nullable: true)`; `alsoClearedWithParent['diveTanks'] = {'fillCardId': ['fillCardFills']}`; `'fillCardId': 'equipment'` in the conflict reference map.

- [ ] **Step 1: Write the failing test** (Review Focus 4):

```dart
// two tanks on two dives name card c1 with 2 and 1 fills; a third tank names c2
// clearCylinderGearLinks(db, sync, ['c1'], now: t):
//   both c1 tanks read fill_card_id null AND fill_card_fills null, with a new hlc
//   both are pending in the sync repository as 'diveTanks'
//   the c2 tank is untouched and not pending
// applying a remote 'equipment' tombstone for c1 leaves no tank with fill_card_fills set
// deleting the diver who owns c1 stages the other diver's tank that used the shared card
```

- [ ] **Step 2: Run; expect failures.**
- [ ] **Step 3: Implement.** In `clearCylinderGearLinks`, add `OR t.fill_card_id IN ($marks)` to the select (four bindings per chunk now, so `_chunkSize` drops to 240 and its comment says a quarter) and one update nulling both columns with the shared `clearedAt`. The tombstone arm nulls both before the delete. Labels: "Fill card" for the reference, "Fills from card" for the count.
- [ ] **Step 4: Run the files listed; expect PASS.**
- [ ] **Step 5: Commit** `feat(dive-log): clear and sync fill card links`.

---

### Task 7: Copies, splits and merges

**Files:**
- Modify (each carries or drops the two fields per the spec's "Copies, splits and merges"): `lib/features/dive_log/data/repositories/duplicate_cylinder_repository.dart`, `lib/features/dive_log/domain/services/starter_cylinder.dart`, `lib/features/dive_log/domain/services/sequential_tank_merge.dart`, `lib/features/dive_log/data/services/dive_split_service.dart`, `dive_uncombine_service.dart`, `dive_consolidation_service.dart`, the dive duplication path (find with `grep -rn "duplicateDive\|copyDive" lib/features/dive_log`), `lib/features/dive_computer/data/services/reparse_service.dart` (near 2247), `unused_oc_gas_cleanup.dart` (near 96), `lib/features/agent_access/data/documents/dive_document.dart`
- Test: extend `test/.../duplicate_cylinder_repository_test.dart`, `starter_cylinder_test.dart`, the sequential merge, split, uncombine and consolidation tests that already exist for each file (find each with `grep -rl <ClassName> test`), and the reparse test that pins "diver-edited"

**Interfaces:**
- Consumes: `DiveTank.fillCardId`, `fillCardFills`, `copyWith(clearFillCard: true)`.

- [ ] **Step 1: Add one failing test per path:**

```dart
// duplicate cylinder: the copy has no card
// duplicate dive: no tank of the copy has a card
// starter cylinder of a new dive: no card
// split (Review Focus 6): a tank present in both parts keeps card and count on the first part, none on the second
// uncombine: the same rule
// consolidation: two tank rows kept apart each keep their own link
// sequential merge: A (c1, 1) + B (c1, 2) -> (c1, 3); A (c1, 1) + B (c2, 1) -> (c1, 1); A (none) + B (c2, 2) -> (c2, 2)
// reparse and unused-gas cleanup: a tank with a card is treated as edited by the diver and survives
// agent dive document: a tank's JSON shows fillCardId and fillCardFills
```

- [ ] **Step 2: Run each touched test file; expect the new cases to fail.**
- [ ] **Step 3: Implement each rule at its seam.** Regenerate the SQL column notes if `dive_document.dart` feeds them.
- [ ] **Step 4: Run the files; expect PASS. Run `test/architecture/agent_write_coverage_test.dart` only if a public repository write method was added (none is planned).**
- [ ] **Step 5: Commit** `feat(dive-log): a copied or split tank never doubles a fill`.

---

### Task 8: Reading cards and their dives

**Files:**
- Create: `lib/features/equipment/data/repositories/fill_card_repository.dart`, `lib/features/equipment/presentation/providers/fill_card_providers.dart`
- Test: `test/features/equipment/data/repositories/fill_card_repository_test.dart`, `test/features/equipment/presentation/providers/fill_card_providers_test.dart`

**Interfaces:**
- Produces:

```dart
class FillCardDive { final String diveId; final int? diveNumber; final DateTime date; final String? siteName; final int fills; }
class FillCardRepository {
  /// Fills linked on logged dives (not planned, not draft) of every profile, per card.
  Future<Map<String, int>> fillsUsedByCard();
  /// The card's dives [viewerDiverId] can open, newest first, and the fills on dives it cannot.
  Future<({List<FillCardDive> dives, int otherProfileFills})> divesOnCard(String cardId, {required String? viewerDiverId});
  Stream<void> watchChanges(); // dive_tanks, dives, equipment, equipment_attributes, equipment_shares
}
final fillCardRepositoryProvider = Provider<FillCardRepository>(...);
/// Every fill card the current diver can see, any status.
final fillCardsProvider = FutureProvider<List<EquipmentItem>>(...); // from allEquipmentProvider, type fillCard
final fillCardUsagesProvider = FutureProvider<Map<String, FillCardUsage>>(...); // by card id
final fillCardDivesProvider = FutureProvider.autoDispose.family<({List<FillCardDive> dives, int otherProfileFills}), String>(...);
```

- [ ] **Step 1: Write the failing tests.**

```dart
// fillsUsedByCard: 2 + 1 fills on two logged dives -> {'c1': 3}; a planned dive's and a draft's tanks add nothing;
//   a card with no links is absent; fills on another profile's dive count
// divesOnCard as the owner: both own dives newest first with their fills; a second profile's dive -> otherProfileFills
// divesOnCard: a dive with two tanks on the card is one row with the summed fills
// providers: fillCardsProvider holds only fill cards; fillCardUsagesProvider reflects a new link after the
//   dive save's tick (follow provider_change_tick_test's rule for how a provider learns of a change)
```

- [ ] **Step 2: Run; expect failures.**
- [ ] **Step 3: Implement.** A dive is one the viewer can open when `dives.diver_id = viewer` (follow the visibility helper the dive list uses if it is wider than that). Dive time ordering uses `COALESCE(d.entry_time, d.dive_date_time)`. Read `test/architecture/provider_change_tick_test.dart` before wiring invalidation and follow the pattern it enforces.
- [ ] **Step 4: Run both files and `test/architecture/provider_change_tick_test.dart`; expect PASS.**
- [ ] **Step 5: Commit** `feat(equipment): read fill card usage and dives`.

---

### Task 9: Tank editor picker, count and suggestion

**Files:**
- Create: `lib/features/dive_log/presentation/widgets/tank_fill_card_picker.dart`, `lib/features/equipment/presentation/utils/fill_card_text.dart`
- Modify: `lib/features/dive_log/presentation/widgets/tank_editor.dart` (`_currentTank` carries both fields; the picker sits above `TankRegulatorPickers`), `tank_editor_hose.dart` (near 48), `edit_sections/tank_row.dart` (collapsed line), `dive_detail/editing/dive_tanks_card_editor.dart`, `dive_detail/editing/dive_tank_rules.dart` (declined set), ARB files
- Test: `test/features/dive_log/presentation/widgets/tank_fill_card_picker_test.dart`, `test/features/dive_log/presentation/widgets/dive_detail/editing/dive_tanks_fill_card_test.dart`, `test/features/equipment/presentation/utils/fill_card_text_test.dart`

**Interfaces:**
- Consumes: Task 3 rules, Task 8 providers.
- Produces:

```dart
/// "5 of 8 left", "3 used", "Used up", "Used up, 1 over".
String fillCardLeftText(AppLocalizations l10n, FillCardUsage usage);
/// "Expired 12 Mar 2027", "Expires in 12 days", "Expires today", or null beyond 30 days / with no date.
String? fillCardExpiryText(AppLocalizations l10n, DateTime? expiresOn, DateTime today, String Function(DateTime) formatDate);

class TankFillCardPicker extends ConsumerWidget {
  const TankFillCardPicker({super.key, required this.tank, required this.diveDate,
    required this.onChanged}); // onChanged(DiveTank) with the link set, changed or cleared
}
/// The one-tap line under a collapsed or open tank; nothing when no card is suggested.
class TankFillCardSuggestion extends ConsumerWidget {
  const TankFillCardSuggestion({super.key, required this.tank, required this.diveDate,
    required this.onUse, required this.onDismiss});
}
// dive_tank_rules.dart
Set<String> fillCardDeclinedTankIds(EditSession<Dive> session);
void declineFillCardSuggestion(EditSession<Dive> session, String tankId);
```

Keys: `tank-fill-card-picker`, `tank-fill-card-fills`, `tank-fill-card-suggest-<tankId>`.

- [ ] **Step 1: Write the failing widget tests.**

```dart
// no fill cards at all: neither picker nor suggestion is in the tree (find.byKey findsNothing)
// only a used-up card and a wishlist card: still nothing
// a nitrox card (5 left) and an air card, EAN32 tank: picker lists None, the nitrox card, then the air card;
//   each entry shows "5 of 8 left"
// picking the nitrox card calls onChanged with fillCardId 'c1', fillCardFills 1
// the same on a TankRole.twinSet tank gives fillCardFills 2
// with a card picked, the Fills field shows; typing 3 calls onChanged with 3; clearing to None nulls both
// a tank already linked to a used-up or retired card still lists that card
// a card that expired before the dive date is not listed; one expiring that day is
// a planned dive and a hose row show nothing
// suggestion: EAN32 tank, no card, nitrox card with fills -> "Use Nitrox card? (5 left)"; tapping Use
//   sets card and default count; nothing is set before the tap
// suggestion: absent for a tank with a trip cylinder link, and after Dismiss for the rest of the sitting
// card editor: saving the sitting stores the link; reopening shows no suggestion on that tank
// text: left 5/8 -> "5 of 8 left"; left -1 -> "Used up, 1 over"; no capacity, used 3 -> "3 used";
//   expiry 12 days out -> "Expires in 12 days"; 31 days out -> null; yesterday -> "Expired <date>"
```

Also one layout test at 400 wide with a 40-character card name: no overflow, the name ellipsizes.

- [ ] **Step 2: Run; expect failures.**
- [ ] **Step 3: Implement.** The picker is a `DropdownButtonFormField<String?>` styled as `_buildTripCylinderPicker` is, with the Fills `NumberField` beside it at desktop width and under it at phone width. The gate (spec: "shown only when the picker would list at least one card for this dive or the tank already has a link") lives in one function used by the picker and the editor. The suggestion line uses the `auto_awesome` icon the trip suggestion uses. New strings: `diveLog_tank_fillCardLabel` "Fill card", `diveLog_tank_fillCardNone` "None", `diveLog_tank_fillCardFills` "Fills", `diveLog_tank_fillCardSuggest` "Use {card}? ({left} left)", `diveLog_tank_fillCardUse` "Use", `diveLog_tank_fillCardDismiss` "Not this tank", plus the `equipment_fillCard_*` strings `fill_card_text.dart` needs (plurals for fills, days and over).
- [ ] **Step 4: gen-l10n; run the three test files and the existing `tank_editor_phone_layout_test.dart`; expect PASS.**
- [ ] **Step 5: Commit** `feat(dive-log): pick a fill card on a tank`.

---

### Task 10: The dive's read-only lines

**Files:**
- Modify: `lib/features/dive_log/presentation/widgets/cylinders_card.dart` (beside the `slotLabel` line), `dive_detail/dive_detail_details_section.dart` (under the cost rows), `dive_detail/editing/dive_cost_rows.dart`, ARB files
- Test: `test/features/dive_log/presentation/widgets/cylinders_card_fill_card_test.dart`, extend `dive_detail/dive_detail_details_cost_test.dart` and `dive_detail/editing/dive_cost_rows_test.dart`

**Interfaces:**
- Consumes: `diveFillShare`, `fillCardsProvider`, `fillCardUsagesProvider`.
- Produces: keys `tank-fill-card-<tankId>`, `dive-fills-from-cards`.

- [ ] **Step 1: Write the failing tests.**

```dart
// cylinders card: a tank with card 'Trimix card' and 2 fills shows "Fill card: Trimix card, 2 fills";
//   with 1 fill the count is left out; tapping it goes to /equipment/c1; a tank with no card shows no line
// details: twinset 2 fills (EUR 32 each) + stage 1 fill (EUR 9.38) and own cost EUR 45
//   -> Cost still reads formatMoney(45, 'EUR'); a row "Fills from cards" reads "3 fills, " + formatMoney(73.38, 'EUR')
// details: two currencies -> both amounts, joined as the trip totals join currencies
// details: cards with no price -> "3 fills" and no money; no tank with a card -> no row at all
// details: the row stands beside a package line without replacing it
// cost editor: the same line under the Cost row, and nothing when no tank has a card
```

- [ ] **Step 2: Run; expect failures.**
- [ ] **Step 3: Implement.** One small widget, `DiveFillsFromCardsRow(dive)`, used by both the Details section and the Cost editor; it watches the two providers only when a tank has a card. Strings: `diveLog_tank_fillCardLine` "Fill card: {card}", `diveLog_tank_fillCardLineFills` "Fill card: {card}, {count} fills" (plural), `diveLog_detail_label_fillsFromCards` "Fills from cards", `diveLog_detail_fillsCount` (plural).
- [ ] **Step 4: gen-l10n; run the three files; expect PASS.**
- [ ] **Step 5: Commit** `feat(dive-log): show a dive's fills and their share`.

---

### Task 11: The card in the gear list and on its page

**Files:**
- Create: `lib/features/equipment/presentation/widgets/fill_card_fills_card.dart`
- Modify: `lib/features/equipment/presentation/widgets/equipment_tile_end_labels.dart`, `lib/core/constants/equipment_detail_sections.dart` (`fills`, after `details`, with its title), `lib/features/equipment/presentation/editing/equipment_detail_section_cards.dart` (`equipmentDetailSectionApplies`), `lib/features/equipment/presentation/pages/equipment_detail_page_body.dart` (`_section`), ARB files
- Test: `test/features/equipment/presentation/widgets/equipment_tile_fill_card_test.dart`, `fill_card_fills_card_test.dart`, `test/features/equipment/presentation/editing/equipment_detail_section_fill_card_test.dart`

**Interfaces:**
- Produces: `EquipmentDetailSectionId.fills`; `FillCardFillsCard({required EquipmentItem card})`; keys `fill-card-other-minus`, `fill-card-other-plus`, `fill-card-dives-show-all`.

- [ ] **Step 1: Write the failing tests.**

```dart
// tile second line, in this order of precedence:
//   status retired -> the status text (unchanged); used up -> "Used up"; over -> "Used up, 1 over";
//   expired -> "Expired <date>"; 12 days out -> "Expires in 12 days"; otherwise "5 of 8 left"; no capacity -> "3 used"
// a non-card item's tile is unchanged (location still shows)
// section applies: fills only for a fill card; exposure, components, serviceClocks and passport are false
//   for a fill card and unchanged for a regulator and a tank
// fills card: rows Fills left "5 of 8", Used on dives "2", Other fills used "1", Price per fill formatMoney(9.375,'EUR'),
//   Expires "<date> (in 77 days)"; rows with nothing to show are absent (no price -> no Price per fill row)
// tapping plus saves other_fills_used 2 through the equipment repository; minus never goes below 0
// dives list newest first; tapping a row goes to /dives/<id>; 12 dives show 10 and "Show all"
// other profiles' fills appear as one row "3 fills on other profiles' dives" and only when above 0
// 400 wide with a long site name: no overflow
```

- [ ] **Step 2: Run; expect failures.**
- [ ] **Step 3: Implement.** The plus and minus write the `other_fills_used` attribute through the same save the Details editor uses (find how a single attribute is saved outside a sitting; if none exists, write it through `EquipmentRepository.updateEquipment` with the item's other attributes kept). Check the card at 1 fill, 100 fills, and with no dives.
- [ ] **Step 4: gen-l10n; run the three files and `test/features/equipment/presentation/widgets/equipment_list_tile_layout_test.dart`; expect PASS.**
- [ ] **Step 5: Commit** `feat(equipment): fill card list line and Fills section`.

---

### Task 12: Keep cards out of worn-gear screens and gear money

**Files:**
- Modify: `lib/features/dive_log/presentation/widgets/pickers/equipment_picker_sheet.dart` (`_callerAllowed`), the set members editor (`lib/features/equipment/presentation/editing/equipment_set_card_editors.dart` or the widget it uses), `lib/features/equipment/domain/reports/report_gear_sets.dart` (`isEverOwned`, `isIdleCandidate`), `inventory_report.dart` (`_sum`), `lib/features/equipment/presentation/widgets/equipment_summary_widget.dart`, `lib/features/equipment/domain/services/equipment_findings_pass.dart` (near 98)
- Test: `test/features/equipment/domain/reports/fill_card_reports_test.dart`, `test/features/dive_log/presentation/widgets/pickers/equipment_picker_fill_card_test.dart`, and one case in the set editor's existing test

- [ ] **Step 1: Write the failing tests.**

```dart
// picker: a list holding a regulator, a battery and a fill card offers the first two only (batteries unchanged)
// set editor: the same
// isEverOwned(card) false; isIdleCandidate(card) false; both unchanged for a wetsuit
// inventory: a group holding a EUR 500 regulator and a EUR 75 card lists both rows, subtotal EUR 500
// summary widget: the owned total leaves the card's price out
// findings pass: a fill card yields no finding
```

- [ ] **Step 2: Run; expect failures.**
- [ ] **Step 3: Implement each filter with `!item.isFillCard`.** Trip packing is left alone.
- [ ] **Step 4: Run the files; expect PASS.**
- [ ] **Step 5: Commit** `feat(equipment): keep fill cards out of worn-gear screens and gear totals`.

---

### Task 13: Dive spending

**Files:**
- Modify: `lib/features/insights/data/repositories/dive_spending_repository.dart`
- Test: extend the repository's existing test (`grep -rl DiveSpendingRepository test`)

- [ ] **Step 1: Write the failing tests.**

```dart
// a EUR 75 card bought 2026-11-02 at centre c1 by diver d1 -> one source: 75, 'EUR', that date, centerId 'c1', no trip, no dive
// no purchase date -> dated by created_at
// a wanted card, a card with no price, and a card owned by d2 but shared with d1 add nothing for d1
// retired and sold cards still count
// a regulator with a price adds nothing
// watchChanges fires when a card's price changes
```

- [ ] **Step 2: Run; expect failures.**
- [ ] **Step 3: Implement** one more query in `load` (`type = 'fillCard' AND diver_id = ?1 AND purchase_price IS NOT NULL AND status <> 'wanted'`, `COALESCE(purchase_date, created_at) AS day`, `seller_dive_center_id AS dive_center_id`, `NULL AS trip_id`) and add `_db.equipment` to `watchChanges`. Confirm the units of `purchase_date` against `_utc` (epoch ms or a Drift dateTime) before reusing `source(r)`.
- [ ] **Step 4: Run; expect PASS. Run the insights spending widget test that reads these sources.**
- [ ] **Step 5: Commit** `feat(insights): a fill card counts as dive spending`.

---

### Task 14: Expiry reminder

**Files:**
- Create: `lib/features/equipment/domain/services/fill_card_reminder_plan.dart`
- Modify: `lib/core/services/notification_service.dart`, `lib/features/notifications/data/services/notification_scheduler.dart` (`scheduleAll`, `updateForEquipment`, new `updateFillCardReminders`), a new root listener provider beside `firmwareNotificationSyncProvider` registered in `lib/app.dart`, the equipment save path that already calls `_rescheduleNotifications` (or its item-save equivalent), ARB files
- Test: `test/features/equipment/domain/fill_card_reminder_plan_test.dart`, `test/features/notifications/data/services/notification_scheduler_fill_card_test.dart`; extend `test/architecture/demo_seal_engine_gates_test.dart` (the list near 347), `test/features/notifications/helpers/recording_notification_service.dart`

**Interfaces:**
- Produces:

```dart
const int kFillCardReminderLeadDays = 30;
enum FillCardReminderStage { lead, expiryDay }
typedef FillCardReminder = ({FillCardReminderStage stage, DateTime fireAt, int daysLeft});
/// Both reminders still ahead of [now], at [at] on their calendar day.
List<FillCardReminder> fillCardReminderPlan({required DateTime expiresOn, required DateTime now, required TimeOfDay at});
/// Whether [card] is reminded about at all: active, an expiry ahead, not used up.
bool fillCardReminds(EquipmentItem card, FillCardUsage usage, DateTime now);

// NotificationService
Future<int> scheduleFillCardReminder({required String cardId, required String title, required String body,
  required FillCardReminderStage stage, required DateTime scheduledDate});
Future<void> cancelFillCardReminders(String cardId);

// NotificationScheduler
Future<void> updateFillCardReminders({required AppSettings settings, String? diverId});
```

- [ ] **Step 1: Write the failing tests.**

```dart
// plan: expiry 2027-03-12, now 2027-01-01, at 09:00 -> lead at 2027-02-10 09:00 (30 days left), expiryDay at 2027-03-12 09:00
// plan: now inside the last 30 days -> only expiryDay; now after expiry -> empty
// plan: an expiry of 2027-04-10 gives a lead on 2027-03-11 09:00 local, across the DST change   (Review Focus 5)
// reminds: used up -> false; retired -> false; no expiry -> false; no capacity and an expiry ahead -> true
// scheduler: scheduleAll arms both stages for a card that reminds and none for one that does not
// scheduler: updateForEquipment on a card re-arms its reminders after cancelling
// scheduler: updateFillCardReminders cancels a card that became used up and arms one that came back
// scheduler: notifications off, or demo mode on -> nothing scheduled
// titles and bodies are localized by settings.locale
```

- [ ] **Step 2: Run; expect failures.**
- [ ] **Step 3: Implement.** Mirror `_armDocument`: cancel, then schedule each stage of the plan. Notification id `_stableNotificationId('fillCard#$cardId#${stage.name}')`; payload the bare equipment id, which already opens `/equipment/<id>` (confirm in `notificationPayloadRoute` and add a case to `notification_payload_route_test.dart` if not). Reuse the document channel's settings under a new channel `fill_card_expiry_reminders`. The root listener watches `fillCardUsagesProvider` and calls `updateFillCardReminders` when the set of used-up card ids changes. Only cards owned by the scheduling diver are armed. Strings: `notifications_fillCard_expiresSoon_title` "{card} expires soon", `_body` "{days} days left to use {left} fills" (plurals; without a capacity, a body with no count), `notifications_fillCard_expiresToday_title` "{card} expires today", `_body` "Its remaining fills cannot be used after today".
- [ ] **Step 4: gen-l10n; run the three test files, `demo_seal_engine_gates_test.dart` and the existing document scheduler test; expect PASS.**
- [ ] **Step 5: Commit** `feat(notifications): remind before a fill card expires`.

---

### Task 15: Whole-feature checks

- [ ] **Step 1: `dart format .` and `flutter analyze` (whole repo); fix everything.**
- [ ] **Step 2: Run the ARB guard tests by path** (`test/l10n/` files that scan new strings: parity, Arabic plurals, German register, kept-English values, Spanish homographs).
- [ ] **Step 3: Run every test file this plan created or changed, by path, in one command.**
- [ ] **Step 4: Walk the range by hand in widget tests already written:** no cards; one 1-fill card; thirty cards mostly used up; a 100-fill card; a 40-character name; the trimix dive with two cards; 400 and 900 wide. Add a case where one is missing.
- [ ] **Step 5: Re-check the rung:** `git fetch origin`, compare `currentSchemaVersion` on `origin/main` and in open PRs; renumber if 660 is taken.
- [ ] **Step 6: Capture the after screenshots** with `test/_pr_shots/fill_cards_shots_test.dart` (`--dart-define=STAGE=after`), adding the gear list tile and the card page; delete `test/_pr_shots/` before the push.
- [ ] **Step 7: Commit anything left** `feat(equipment): fill cards polish`.
