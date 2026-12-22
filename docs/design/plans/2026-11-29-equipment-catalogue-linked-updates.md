# Updates to linked catalogue records Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Offer a catalogue correction to a value the diver already holds, for linked gear and linked dive sites, beside the diver's value and with what the catalogue said before; never replace it without a review.

**Architecture:** Each linked item's and site's synced answers JSON gains `seen` (per record: the catalogue's date and the value of each field the diver last saw). Pure domain functions compare the current record with `seen` to find updates; the existing offers, pairings, review lists, sheets, editor and site page lines carry them; the existing write paths record `seen`. A one-time catch-up seeds `seen` for links that have none, after a completed sync pull when sync is set up.

**Tech Stack:** Flutter, Riverpod (StateNotifier, FutureProvider), Drift (the main database and the site catalogue cache), SharedPreferences.

**Spec:** `docs/design/specs/2026-11-29-equipment-catalogue-linked-updates-design.md` (issue #5218)

## Global Constraints

- No schema change; `seen` lives in `equipment.catalogue_answers` and `dive_sites.catalogue_answers`. The site catalogue cache's meta table gains a row, not a column.
- Nothing replaces a diver's value without a ticked review and Apply; a field taken only while it still holds the value the offer showed.
- An older catalogue than `seen[R].asOf` neither offers an update for R nor rewrites `seen[R]`.
- A site's position is never an update; a site type the diver added is never removed.
- Values in the diver's units (`UnitFormatter`); strings in all 12 ARBs; no em or en dashes; no literal "1" in `=1` plural branches; spacing from `Spacing.*`, colours from the theme.
- Run only the test files a task writes or changes; the pre-push hook runs the rest.

## Review Focus

1. Two devices, one with a newer catalogue: the older one never offers the old value back and never rewrites `seen` (Task 3 and Task 8 tests "an older catalogue offers nothing").
2. A list Apply on a row that has an unticked update: the update stays offered (Task 5 test "the list leaves an unticked update offered").
3. The catch-up while sync is set up but no pull has completed: nothing is written until one does (Task 6 test "waits for a completed pull").
4. A site with a type the diver added: an update to the record's types never removes it (Task 9 test "a type the diver added stays").
5. A pounds diver: the gear "Changed:" line and the sheet's "was" show pounds (Task 5 test "changes read in the diver's units").

---

### Task 0: Before screenshots

**Files:** a throwaway harness in the scratchpad only (never committed).

- [ ] **Step 1:** Capture, before any code change, light and dark, phone and desktop where layout differs: the gear review page ("Catalogue details for your gear") with a Same model row, the gear review sheet for a linked item, the gear editor's catalogue line for a linked item, Fill gaps with a linked site, and the site comparison sheet. Name them `<nn>-<screen>-before[-dark][-phone].png` in the scratchpad.

### Task 1: Gear `seen` in the answers

**Files:**
- Modify: `lib/features/equipment/domain/entities/equipment_catalogue_answers.dart`
- Test: `test/features/equipment/domain/entities/equipment_catalogue_answers_seen_test.dart`

**Interfaces:**
- Produces: `typedef CatalogueSeen = ({DateTime asOf, Map<String, Object> values});` (in the same file); field `final Map<String, CatalogueSeen> seen;` JSON key `seen` as `{recordId: {"at": iso8601, "v": {field: value}}}`; `EquipmentCatalogueAnswers withSeen(String recordId, DateTime asOf, Map<String, Object> values)` (merges into existing values field by field, `asOf` becomes the later of the two); `EquipmentCatalogueAnswers withoutSeen(String recordId)`; `seen` counts in `isEmpty` and `props`.

- [ ] **Step 1: Failing tests:** `seen round-trips through the stored text` (a num, a text and a bool-as-1 value); `withSeen merges fields and keeps the later date`; `withoutSeen drops the record`; `a malformed seen entry is skipped, the rest kept`; `seen keeps the encode stable` (same answers encode alike); `answers with only seen are not empty`.
- [ ] **Step 2:** Run; expect compile failure.
- [ ] **Step 3:** Implement in `decode`/`encode`/`copyWith` beside `estimates`.
- [ ] **Step 4:** Run; expect PASS.
- [ ] **Step 5:** Commit `feat(equipment): remember catalogue values the diver has seen`.

### Task 2: Site `seen` in the answers

**Files:**
- Modify: `lib/features/dive_sites/domain/entities/site_catalogue_answers.dart`
- Test: `test/features/dive_sites/domain/entities/site_catalogue_answers_seen_test.dart`

**Interfaces:**
- Consumes: `CatalogueSeen` (Task 1); import it, do not redefine it.
- Produces: the same `seen`, `withSeen`, `withoutSeen` on `SiteCatalogueAnswers`; values are JSON-safe (`num`, `String`, `List<num>` for depth, sorted `List<String>` for lists).

- [ ] **Step 1: Failing tests:** the five from Task 1, plus `a list value round-trips sorted`.
- [ ] **Step 2-4:** Run, implement, pass.
- [ ] **Step 5:** Commit `feat(dive-sites): remember catalogue values the diver has seen`.

### Task 3: Gear updates in the offer

**Files:**
- Modify: `lib/features/equipment/domain/catalogue/equipment_catalogue_offer.dart` (`CatalogueOfferRow`, `CatalogueOffer`, `offerFor`, `showOfferLine`) and every caller of `offerFor` (`gear_catalogue_offer_line.dart`, `gear_catalogue_pairing.dart`, `gear_catalogue_apply_service.dart`)
- Test: `test/features/equipment/domain/catalogue/gear_catalogue_updates_test.dart`

**Interfaces:**
- Consumes: Task 1's `seen`.
- Produces: `CatalogueOfferRow.previousValue` (`Object?`; non-null marks an update row); `CatalogueOffer.updates` (`List<CatalogueOfferRow>`, the update rows) and `bool get hasUpdates`; `CatalogueOffer offerFor(EquipmentItem working, EquipmentCatalogueRecord record, {DateTime? catalogueDate})`; `Map<String, Object> catalogueSeenValues(EquipmentCatalogueRecord record)` (brand, model and each attribute in comparable form); `showOfferLine` true for a linked item also when `offer.hasUpdates`.
- Rule (spec, "When an update is offered"): a differing row for field F is an update when `seen[R]` holds F with value O, the record's value N differs from O, the item's value V is not empty or estimated, and `catalogueDate` is not before `seen[R].asOf`; it starts ticked when V equals O. A null `catalogueDate` offers no update.

- [ ] **Step 1: Failing tests:** `a changed value the diver took arrives ticked, with was`; `a changed value the diver typed arrives unticked`; `no seen, no update` (a differing value stays a plain unticked row, `previousValue` null); `an older catalogue offers nothing`; `a value equal to the new one is no update`; `an empty or estimated field stays a gap`; `a field the record dropped offers nothing`; `a linked item with an update shows the editor line`.
- [ ] **Step 2-4:** Run, implement, pass; update callers to pass `catalogue.generatedAt`.
- [ ] **Step 5:** Commit `feat(equipment): find catalogue updates to values the diver holds`.

### Task 4: Gear writes of `seen`

**Files:**
- Modify: `lib/features/equipment/domain/catalogue/gear_catalogue_apply.dart`, `lib/features/equipment/data/catalogue/gear_catalogue_apply_service.dart`, `lib/features/equipment/presentation/editing/gear_item_catalogue_sitting.dart`, `lib/features/equipment/presentation/editing/gear_item_edit_fields.dart` (`gearItemCatalogueAtSave`), the manufacturer card's Unlink
- Test: `test/features/equipment/domain/catalogue/gear_catalogue_apply_test.dart`, `test/features/equipment/presentation/widgets/gear_catalogue_review_test.dart`

**Interfaces:**
- Consumes: Tasks 1 and 3.
- Produces: `gearItemWithCatalogueApplied(EquipmentItem item, CatalogueOffer offer, Set<String> ticked, {DateTime? catalogueDate, bool settleUnticked = true})`. Linking (`offer.addsLink`) writes `seen[R]` from `catalogueSeenValues` for every field; on a linked item it writes `seen[R][F] = N` for each update row taken or (with `settleUnticked`) left unticked, and for each taken gap. Nothing is written to `seen` when `catalogueDate` is null or before `seen[R].asOf`. `GearCatalogueApplyRequest` gains `bool settleUnticked`. Not this model, Unlink and a link dropped at Save call `withoutSeen(R)`. No thanks keeps every offered update (`seen` moves to N) and declines gaps as today.

- [ ] **Step 1: Failing tests:** `linking remembers every field`; `taking an update moves seen`; `keeping an update moves seen and leaves the value`; `the list leaves an unticked update unsettled` (`settleUnticked: false`); `an older catalogue writes no seen`; `Not this model forgets seen`; `Unlink forgets seen`; `a rename that drops the link forgets seen`; `No thanks keeps the updates` (sheet and service).
- [ ] **Step 2-4:** Run, implement, pass.
- [ ] **Step 5:** Commit `feat(equipment): record what the diver saw of a catalogue record`.

### Task 5: Gear review list, sheet and editor line

**Files:**
- Modify: `gear_catalogue_pairing.dart` (`GearPairKind.updated`, linked items with updates listed, key includes each update as `field=newValue`), `gear_catalogue_review_providers.dart` (requests from the list carry `settleUnticked: false`; a row in Updated starts ticked when any field starts ticked), `gear_catalogue_review_page.dart` (section between Same model and Check these; row "Changed:" line), `gear_catalogue_review_sheet.dart` (update rows show the old value), `gear_catalogue_offer_line.dart` (updated text), ARBs
- Test: `gear_catalogue_pairing_test.dart`, `gear_catalogue_review_page_test.dart`, `gear_catalogue_review_test.dart`

**Interfaces:**
- Strings: `equipment_catalogueReview_sectionUpdated` "Updated in the catalogue ({count})"; `equipment_catalogueReview_changed` "Changed: {fields}"; `equipment_catalogueReview_changedField` "{field} {value} (yours {yours})"; `equipment_catalogue_was` "was {value}"; `equipment_catalogue_updatedLine` "The catalogue has updated details for this model".

- [ ] **Step 1: Failing tests:** `a linked item with an update is listed as updated` (pairing); `an update makes a new key`; `the Updated section sits between the others`; `changes read in the diver's units` (pounds); `the list leaves an unticked update offered` (page: Apply, then the row is still in Updated); `the sheet shows what the catalogue said before`; `the editor line names an update`.
- [ ] **Step 2-4:** Run, implement, pass.
- [ ] **Step 5:** Commit `feat(equipment): show catalogue updates in the gear review`.

### Task 6: Gear catch-up

**Files:**
- Create: `lib/features/equipment/data/catalogue/gear_catalogue_seen_catch_up.dart`, a provider in `gear_catalogue_review_providers.dart`, its start in the app's existing post-launch hooks (beside the catalogue refresher)
- Test: `test/features/equipment/data/catalogue/gear_catalogue_seen_catch_up_test.dart`

**Interfaces:**
- Produces: `class GearCatalogueSeenCatchUp { Future<int> run(EquipmentCatalogue catalogue); }` seeding `seen[R]` for each linked item (names still name R) with none, inside one transaction per item that re-reads the answers, under `ChangeLogScope.suppressed(label: 'catalogue_seen', source: ChangeLogSource.system)`; `gearCatalogueSeenCatchUpProvider` runs it when the catalogue is read and either `isSyncEnabledProvider` is false or `syncStateProvider` has reached `SyncStatus.success` in this session.

- [ ] **Step 1: Failing tests:** `seeds a link that has no seen`; `leaves seen that exists`; `skips an item whose names left its record`; `waits for a completed pull` (sync enabled, no success yet: nothing written; after success: written); `runs at once with sync off`; `records no diver change` (no change-log operation from the diver).
- [ ] **Step 2-4:** Run, implement, pass.
- [ ] **Step 5:** Commit `feat(equipment): remember current catalogue values for existing links`.

### Task 7: The site catalogue's date

**Files:**
- Modify: `lib/features/dive_sites/data/catalogue/site_catalogue_importer.dart` (meta row `generated_at` from the file's `metadata.generated_at`; `kSiteCatalogueImportRevision` to 7 so installed copies re-import once), `lib/features/dive_sites/data/catalogue/local_site_catalogue.dart` (`Future<DateTime?> generatedAt()`), a provider `siteCatalogueDateProvider` beside `siteCatalogueProvider`
- Test: `test/features/dive_sites/data/catalogue/site_catalogue_importer_test.dart`, `test/features/dive_sites/data/catalogue/local_site_catalogue_test.dart`

- [ ] **Step 1: Failing tests:** `the import keeps the catalogue's date`; `generatedAt is null before an import`; `revision 7 re-imports an unchanged version`.
- [ ] **Step 2-4:** Run, implement, pass.
- [ ] **Step 5:** Commit `feat(dive-sites): keep the site catalogue's date`.

### Task 8: Site updates in the pairing

**Files:**
- Create: `lib/features/dive_sites/domain/catalogue_gaps/catalogue_updates.dart`
- Modify: `catalogue_pair.dart` (`updates`, `hasUpdates`, key, `preTicked`), `catalogue_pairing.dart` (linked sites with updates listed), `catalogue_gap_service.dart` (passes the catalogue date and site type ids)
- Test: `test/features/dive_sites/domain/catalogue_gaps/catalogue_updates_test.dart`, the pairing test

**Interfaces:**
- Produces: `typedef SiteFieldUpdate = ({Object was, Object now, Object yours, bool startTicked});`; `Object? siteCatalogueValue(CatalogueGapField field, {DiveSite? site, CatalogueSite? record, Set<String> typeIds})` (canonical form, spec "What is remembered"; position returns null); `Map<String, Object> siteCatalogueSeenValues(CatalogueSite record)`; `Map<CatalogueGapField, SiteFieldUpdate> catalogueUpdatesFor(DiveSite site, {required CatalogueSite record, required Set<String> siteTypeIds, required DateTime? catalogueDate})`. Site types: V is the site's types within O or N. Place fields follow the existing place rule. Body of water: V is compared with O in the form the fill wrote (the localised sea name), so a taken value is recognised.

- [ ] **Step 1: Failing tests:** `a corrected depth the diver took arrives ticked`; `a value the diver typed arrives unticked`; `no seen, no update`; `an older catalogue offers nothing`; `a position is never an update`; `a place field away from the record's place is not offered`; `a type the diver added does not untick`; `a linked site with an update is listed`; `an update makes a new key`; `a researched record's update is not pre-ticked`.
- [ ] **Step 2-4:** Run, implement, pass.
- [ ] **Step 5:** Commit `feat(dive-sites): find catalogue updates to values the diver holds`.

### Task 9: Site writes

**Files:**
- Modify: `site_catalogue_fill_repository.dart` (`applyFill` gains `Map<CatalogueGapField, SiteFieldUpdate> take`, `Set<CatalogueGapField> keep`, `DateTime? catalogueDate`; writes taken values only while the stored value still equals `yours`; writes `seen`), `catalogue_gap_service.dart` (`CatalogueApplyRequest` gains `updates` and `settleUnticked`; `answerNotSame` forgets `seen`; `declineAll` keeps updates), every path that clears `dive_sites.catalogue_id` forgets `seen` for the old record (find them with a search for writes of `catalogue_id`, including the merge in `site_repository_impl.dart`)
- Test: the fill repository and gap service tests

- [ ] **Step 1: Failing tests:** `linking remembers every field`; `taking a depth update writes it and moves seen`; `a value changed since the offer is not overwritten`; `keeping moves seen and leaves the value`; `a type the diver added stays` (taking N adds N's new types, removes only O's dropped ones); `an older catalogue writes no seen`; `Not this model forgets seen`; `No thanks keeps the updates`; `a shared site the diver may not edit is not written`.
- [ ] **Step 2-4:** Run, implement, pass.
- [ ] **Step 5:** Commit `feat(dive-sites): record what the diver saw of a catalogue record`.

### Task 10: Site screens

**Files:**
- Modify: the Fill gaps page and its notifier (`catalogue_gap_review_page.dart`, `catalogue_gap_review_notifier.dart`: section "Updated in the catalogue (n)" between Same site and Check these; list requests carry `settleUnticked: false`), `catalogue_gap_comparison_sheet.dart` (update rows: the site's value, the record's, and the old one), `catalogue_gap_display.dart` (the "Changed:" line), the site page's catalogue line, ARBs
- Test: the Fill gaps page, comparison sheet and site page line tests

**Interfaces:**
- Strings: `diveSites_gapReview_sectionUpdated` "Updated in the catalogue ({count})"; `diveSites_gapReview_changed` "Changed: {fields}"; `diveSites_gapCompare_yours` "Yours"; `diveSites_gapCompare_was` "was {value}".

- [ ] **Step 1: Failing tests:** `the Updated section sits between the others`; `the sheet shows the site's value and the old one`; `the list leaves an unticked update offered`; `the site page line shows an update`; `depths read in the diver's units`.
- [ ] **Step 2-4:** Run, implement, pass.
- [ ] **Step 5:** Commit `feat(dive-sites): show catalogue updates in Fill gaps`.

### Task 11: Site catch-up

**Files:**
- Create: `lib/features/dive_sites/data/services/site_catalogue_seen_catch_up.dart` and its provider, started where the site catalogue import completes
- Test: `test/features/dive_sites/data/services/site_catalogue_seen_catch_up_test.dart`

**Interfaces:**
- Produces: `class SiteCatalogueSeenCatchUp { Future<int> run(); }` with the same rules as Task 6, skipping shared library sites the profile may not edit.

- [ ] **Step 1: Failing tests:** the six from Task 6 for sites, plus `skips a site the diver may not edit`.
- [ ] **Step 2-4:** Run, implement, pass.
- [ ] **Step 5:** Commit `feat(dive-sites): remember current catalogue values for existing links`.

### Task 12: User guide and after screenshots

**Files:**
- Modify: `docs/user/equipment.md` (in "Linking gear you already have": "Corrections from the catalogue"), `docs/user/dive-sites.md` (its Fill gaps section)
- After screenshots of Task 0's screens, plus the new Updated sections, in the scratchpad (never committed)

- [ ] **Step 1:** Write both sections: what an update is, ticked versus unticked, keep mine, and that nothing changes without Apply.
- [ ] **Step 2:** After screenshots.
- [ ] **Step 3:** Commit `docs(equipment): describe catalogue corrections`.
