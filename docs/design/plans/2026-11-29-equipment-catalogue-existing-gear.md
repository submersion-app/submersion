# Checking existing gear against the catalogue Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A Gear page list that pairs the diver's existing items with equipment catalogue records (exact matches ticked, near misses to check), applied in bulk or one by one, with near-miss links staying live.

**Architecture:** A pure domain pairing (`findGearCataloguePairs`) and a pure apply (`gearItemWithCatalogueApplied`) sit beside phase 1's offer code; a small service writes through the existing repository calls (`updateEquipment`, `setCatalogueLink`) inside one bulk change-log operation; a review notifier, page and notice mirror the site check (`CatalogueGapReviewPage`, `CatalogueGapNotice`). Phase 1's link test widens to accept the extra-words match.

**Tech Stack:** Flutter, Riverpod (StateNotifier), Drift through `EquipmentRepository`, SharedPreferences for the notice.

**Spec:** `docs/design/specs/2026-11-29-equipment-catalogue-existing-gear-design.md` (issue #5196)

## Global Constraints

- No schema change; links and answers use phase 1's `catalogue_id` and `catalogue_answers`.
- Apply never replaces a value the item holds, and never touches name or notes; a ticked field is set only while it still equals the offer row's `itemValue`.
- No matching across types; no spelling-typo matches.
- Strings in all 12 ARBs; no em or en dashes; no literal "1" in `=1` plural branches; UI spacing from `Spacing.*`, colours from the theme.
- Values in the diver's units (`UnitFormatter`).
- Web works (bundled catalogue); nothing device-only.

## Review Focus

1. A diver with 0 items, or 300: the page shows its empty state, or lists lazily; the notice shows only with something new.
2. Two identical items (same brand, model, type): both listed, both link to one record.
3. An item edited on another device between listing and Apply: Apply re-reads it and fills only fields still empty, so the edit wins.
4. A near-miss link, then the item renamed in the editor to another model: the link is dropped at Save as phase 1 does.
5. A pounds diver: the "adds" summary shows weights in pounds.

---

### Task 1: The widened link test

**Files:**
- Create: `lib/features/equipment/domain/catalogue/catalogue_name_match.dart`
- Modify: `lib/features/equipment/domain/catalogue/equipment_catalogue_offer.dart` (`catalogueIdAfterRename`)
- Test: `test/features/equipment/domain/catalogue/catalogue_name_match_test.dart`, and a case in `test/features/equipment/presentation/widgets/gear_manufacturer_card_test.dart`

**Interfaces:**
- Produces: `List<String> catalogueNameWords(String value)` (runs of letters and digits after `catalogueNameKey`'s folding: lower case, "+" as "plus"); `bool catalogueExtraWordsMatch(String a, String b)` (every word of the shorter is a whole word of the longer, and both have at least one word); `bool catalogueNamesRecord(EquipmentItem item, EquipmentCatalogueRecord record, EquipmentCatalogue catalogue)` (exact resolve to `record`, or same type, maker by name or alias, and `catalogueExtraWordsMatch` against the record's model or an alias).

- [ ] **Step 1: Failing tests:** `extra words match whole words only` (`catalogueExtraWordsMatch('MTX-R', 'MTX-R 2nd stage')` true; `('Mk 2', 'Mk 25')` false; `('Perdix', 'Perdix 2')` true; `('', 'X')` false); `a near-miss link stays at Save` (`catalogueIdAfterRename` keeps `apeks-mtx-r` for brand Apeks, model "MTX-R 2nd stage", type secondStage); `a rename to another model drops it` (model "XTX50" drops it); `the manufacturer card shows a near-miss link's pages`.
- [ ] **Step 2:** Run; expect compile failure / false.
- [ ] **Step 3:** Implement; `catalogueIdAfterRename` returns the link when `catalogueNamesRecord` holds for its record.
- [ ] **Step 4:** Run those files and `equipment_catalogue_offer_test.dart`, `gear_item_details_editor_catalogue_test.dart`, `gear_item_edit_fields_test.dart`; expect PASS.
- [ ] **Step 5:** Commit `feat(equipment): keep a near-miss catalogue link live`.

### Task 2: Pairing

**Files:**
- Create: `lib/features/equipment/domain/catalogue/gear_catalogue_pairing.dart`
- Test: `test/features/equipment/domain/catalogue/gear_catalogue_pairing_test.dart`

**Interfaces:**
- Consumes: Task 1's `catalogueExtraWordsMatch`, `catalogueNamesRecord`; phase 1's `offerFor`, `EquipmentCatalogue.resolve`, `recordsOf`.
- Produces: `enum GearPairKind { sameModel, checkThese }`; `class GearCataloguePair { EquipmentItem item; EquipmentCatalogueRecord record; GearPairKind kind; CatalogueOffer offer; String get key; }` where `key` is `'${item.id}|${record.id}|'` plus the sorted names of the offer's default-ticked rows (a grown offer is a new key); `List<GearCataloguePair> findGearCataloguePairs(List<EquipmentItem> items, EquipmentCatalogue catalogue)`, sorted by item name with `compareTextForSort`.

- [ ] **Step 1: Failing tests** (fixture catalogue in the test): `an exact match is Same model`; `extra words is Check these`; `no brand, model equals one record of the type, is Check these`; `no brand and two makers' records match: nothing`; `two rule 1 candidates tie: nothing`, and `the one sharing more words wins`; `a notSame record is excluded before the tie-break`; `a linked item appears only with new empty-field values, as Same model`; `a linked item whose names no longer name its record is left off`; `an offer with nothing to add is left off`; `two identical items both pair with one record`; `another type never pairs`; `a typo never pairs` ("Perdx 2"); `an estimated weight counts as empty` (row ticked).
- [ ] **Step 2:** Run; expect failure.
- [ ] **Step 3:** Implement per the spec's Matching section.
- [ ] **Step 4:** Run; expect PASS.
- [ ] **Step 5:** Commit `feat(equipment): pair existing gear with catalogue records`.

### Task 3: Applying and answering

**Files:**
- Create: `lib/features/equipment/domain/catalogue/gear_catalogue_apply.dart`, `lib/features/equipment/data/catalogue/gear_catalogue_apply_service.dart`
- Test: `test/features/equipment/domain/catalogue/gear_catalogue_apply_test.dart`, `test/features/equipment/data/catalogue/gear_catalogue_apply_service_test.dart` (test database)

**Interfaces:**
- Produces: `EquipmentItem gearItemWithCatalogueApplied(EquipmentItem item, CatalogueOffer offer, Set<String> ticked)` (sets each ticked row whose current value equals `itemValue`, links `offer.record.id`, records unticked empty rows as declined; the same semantics as `holdGearCatalogueReview`'s Apply); `class GearCatalogueApplyService { Future<int> apply(List<({GearCataloguePair pair, Set<String> ticked})> requests); Future<void> notSame(GearCataloguePair pair); Future<void> noThanks(GearCataloguePair pair); }` (re-reads each item with `getEquipmentById`, re-runs `offerFor` against the fresh item, writes `updateEquipment(notify: false)` then `setCatalogueLink(notify: false)`, all inside `ChangeLogScope.bulk(label: ChangeLogLabels.bulkEdit)`, one `SyncEventBus.notifyLocalChange()` at the end; returns items written). `noThanks` declines every default-ticked row for the record.

- [ ] **Step 1: Failing tests:** `ticked empty fields fill, held values stay`; `a value changed since listing is not overwritten` (item re-read); `unticked empty rows are declined`; `brand and model spelling rows apply only when ticked`; `apply links every requested item`; `notSame records the answer`; `noThanks declines the offered fields`; `nothing is written for an item deleted since listing`.
- [ ] **Step 2:** Run; expect failure.
- [ ] **Step 3:** Implement; keep `holdGearCatalogueReview`'s field rules and this pure function in step (share the row-to-attribute conversion if it fits).
- [ ] **Step 4:** Run; expect PASS.
- [ ] **Step 5:** Commit `feat(equipment): apply catalogue pairings to existing gear`.

### Task 4: The review sheet's No thanks

**Files:**
- Modify: `lib/features/equipment/presentation/editing/gear_item_catalogue_sitting.dart` (`GearCatalogueNoThanks`), `lib/features/equipment/presentation/widgets/gear_catalogue_review_sheet.dart`; ARBs (`equipment_catalogue_noThanks` "No thanks")
- Test: `test/features/equipment/presentation/widgets/gear_catalogue_review_test.dart`

- [ ] **Step 1: Failing tests:** `an already linked item's sheet offers No thanks` (pops `GearCatalogueNoThanks`); `an unlinked item's sheet does not`. In the editor, `holdGearCatalogueReview` treats `GearCatalogueNoThanks` as declining the default-ticked rows.
- [ ] **Step 2-4:** Run, implement (`!offer.addsLink` shows the button), pass.
- [ ] **Step 5:** Commit `feat(equipment): let a linked item turn down new catalogue details`.

### Task 5: Providers, review state and notice state

**Files:**
- Create: `lib/features/equipment/presentation/providers/gear_catalogue_review_providers.dart`
- Test: `test/features/equipment/presentation/providers/gear_catalogue_review_providers_test.dart`

**Interfaces:**
- Produces: `gearCataloguePairsProvider` (`FutureProvider<List<GearCataloguePair>>` from `allEquipmentProvider` and `equipmentCatalogueProvider`); `gearCatalogueApplyServiceProvider`; `GearCatalogueReviewNotifier` / `gearCatalogueReviewProvider` with state `{pairs, ticked (pair keys), fieldsByKey, isWriting}`, Same model rows ticked at load, `toggle`, `toggleSection`, `setFields`, `applyTicked() -> Future<int?>`, `applyOne`, `notSame`, `noThanks`, each invalidating `gearCataloguePairsProvider` and the equipment list providers after writing; `gearCatalogueNoticeSeenProvider` (prefs key `gear_catalogue_notice_seen_<diverId>`, as `CatalogueGapNoticeNotifier`) and `gearCatalogueNoticeCountProvider` (0 hides).

- [ ] **Step 1: Failing tests:** `Same model rows start ticked, Check these unticked`; `applyTicked writes ticked rows and refreshes`; `the notice counts only while a pair is unseen`; `dismissing remembers the pairs per diver`; `a grown offer shows the notice again`.
- [ ] **Step 2-4:** Run, implement, pass.
- [ ] **Step 5:** Commit `feat(equipment): review state for checking gear against the catalogue`.

### Task 6: The page, route, menu and notice

**Files:**
- Create: `lib/features/equipment/presentation/pages/gear_catalogue_review_page.dart`, `lib/features/equipment/presentation/widgets/gear_catalogue_notice.dart`
- Modify: `lib/core/router/app_router.dart` (route `catalogue-review` under the equipment routes, name `gearCatalogueReview`), `lib/features/equipment/presentation/pages/equipment_list_page.dart` (overflow entry), `lib/features/equipment/presentation/widgets/equipment_list_content.dart` (notice above the list when no filter is active); ARBs
- Test: `test/features/equipment/presentation/pages/gear_catalogue_review_page_test.dart`, `test/features/equipment/presentation/widgets/gear_catalogue_notice_test.dart`

**Interfaces:**
- Strings: `equipment_catalogueReview_menu` "Check gear against equipment catalogue", `_title` "Catalogue details for your gear", `_sectionSame` "Same model ({count})", `_sectionCheck` "Check these ({count})", `_adds` "Adds: {fields}", `_apply` (plural on count), `_empty` "Nothing in the catalogue matches your gear yet. New models arrive with catalogue updates.", `_applied` (plural on count: "Linked {count} items"), `_error`, `_notice` "Catalogue details are available for your gear", `_noticeReview` "Review".

- [ ] **Step 1: Failing tests:** `the page lists both sections with counts`; `a row names item, record and what it adds, in the diver's units`; `Apply writes the ticked rows and shows the count`; `tapping a row opens the review sheet and Not this model removes it`; `the empty state shows with no pairs`; `the menu opens the page`; `the notice shows, opens the page and dismisses`; `the notice hides while a filter is active`.
- [ ] **Step 2-4:** Run, implement, pass; `dart format .`, `flutter analyze`.
- [ ] **Step 5:** Commit `feat(equipment): check existing gear against the equipment catalogue`.

### Task 7: User guide and screenshots

**Files:**
- Modify: `docs/user/equipment.md` (a "Linking gear you already have" section after the catalogue section)

- [ ] **Step 1:** Write the section: entry, notice, two groups and their rules, Apply, the sheet, answers.
- [ ] **Step 2:** After screenshots (throwaway widget goldens, never committed): the review page (both sections), the empty state, the notice on the Gear list, the editor's linked line for a near-miss link; light and dark, phone and desktop. Before shots for the Gear list and the editor linked line are taken before Task 1.
- [ ] **Step 3:** Commit `docs(equipment): describe checking gear against the catalogue`.
