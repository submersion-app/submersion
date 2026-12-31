# Dive types from the site: implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans
> to implement this plan task-by-task (inline, in this session). Steps use
> checkbox (`- [ ]`) syntax for tracking.

**Goal:** Let a diver edit which dive types each site type adds (name matches
included, untickable) and give a site its own dive type list that replaces
what its types add.

**Architecture:** A new synced, per-diver table `site_type_dive_types` holds
only the differences from the #2070 name match; a nullable JSON column
`dive_sites.dive_type_ids` holds a site's own list. One pure resolver turns
(site list, site types, dive types, mapping rows) into the dive type ids a
site adds; both existing callers (editor assigner, data-layer snap) use it and
feed the unchanged `diveTypesAfterSiteAssign`.

**Tech Stack:** Flutter, Drift (schema rung + `beforeOpen` backstop), HLC
sync serializer, Riverpod, record-editing sittings.

**Spec:** `docs/design/specs/2026-12-06-site-dive-types-design.md`

## Global Constraints

- Schema version 420 (main holds 419, open work claims 418). No backfill;
  the compatibility floor does not move.
- New tables go in `lib/core/database/tables/`, rungs in
  `lib/core/database/migrations/`, never in `database.dart` beyond
  registration.
- Saved dives are never rewritten; an empty mapping table and null site
  lists reproduce #2070 behaviour exactly.
- Every user-visible string is localised in every ARB the project keeps;
  UI uses the APIs in `docs/developer/ui-conventions.md`, no literals.
- Paths via `p.join`; tests restore any process-wide state they replace.
- Precedents to copy: synced table with a natural-key apply =
  `trip_site_wishes` (#5167); new site column end to end = `opening_hours`
  (#5099).

## Review Focus

1. A logbook upgraded to 420 with no edits: every site adds exactly what
   #2070 added (wreck/cave/cavern and same-named custom types). Pinned in
   Task 1 (`no rows and null list equal the name match`) and Task 5.
2. Two devices tick the same pair offline, then sync: one row, not two;
   the later `linked` wins. Pinned in Task 3.
3. A site's own list naming a deleted custom dive type, or another diver's
   custom type on a shared site: the id is dropped on read, never shown as a
   blank chip. Pinned in Task 1 and Task 7.
4. Hidden built-in dive type that a site type links: still added (no
   behaviour change) and shown ticked-with-hidden-mark in the sheet so the
   sheet stays honest. Pinned in Task 6.
5. Own list of zero types: assigning the site adds nothing and takes back
   what the previous site added. Pinned in Task 1 and Task 5.

---

### Task 1: Pure resolver

**Files:**
- Create: `lib/features/site_types/domain/entities/site_type_dive_type_link.dart`
- Modify: `lib/features/dive_log/presentation/utils/dive_type_autofill.dart`
- Test: `test/features/dive_log/presentation/utils/dive_type_autofill_test.dart`

**Interfaces:**
- Produces: `class SiteTypeDiveTypeLink extends Equatable { id, diverId,
  siteTypeId, diveTypeId, bool linked, createdAt, updatedAt; copyWith }`.
- Produces: `Set<String> mappedDiveTypeIds({required SiteTypeEntity
  siteType, required List<DiveTypeEntity> diveTypes, required
  List<SiteTypeDiveTypeLink> links})`: the effective mapping of one site
  type (name match, plus `linked` rows, minus unlinked rows, restricted to
  ids present in `diveTypes`). Used by the sheet (Task 6).
- Produces: `List<String> diveTypeIdsForSite({required List<String>?
  siteDiveTypeIds, required List<SiteTypeEntity> siteTypes, required
  List<DiveTypeEntity> diveTypes, required List<SiteTypeDiveTypeLink>
  links})`: when `siteDiveTypeIds` is non-null, those ids present in
  `diveTypes`; else the union of `mappedDiveTypeIds` over `siteTypes`;
  either way in `diveTypes` order.
- `diveTypeIdsForSiteTypes` stays (name match only) and is what
  `mappedDiveTypeIds` builds on.

- [ ] **Step 1: Write failing tests** in the existing file, new group
  `diveTypeIdsForSite`:
  - `no rows and null list equal the name match`: site types [wreck, reef],
    all built-in dive types, links [] → `['wreck']` (same as
    `diveTypeIdsForSiteTypes`).
  - `a linked row adds a pair the names do not match`: quarry + link
    (quarry, training, linked) → `['training']`.
  - `an unlinked row switches a name match off`: wreck + link (wreck,
    wreck, linked: false) → `[]`.
  - `own list replaces the site types`: list `['cave']`, site types
    [cenote] with link (cenote, cavern) → `['cave']`.
  - `own empty list adds nothing`: list `[]`, site types [wreck] → `[]`.
  - `own list drops ids the diver does not have`: list `['cave',
    'custom-gone']` → `['cave']`.
  - `result follows dive type order`: list `['night', 'cave']` → `['cave',
    'night']` (cave sorts before night in the seed).
  - `mappedDiveTypeIds` for a custom site type named like a custom dive type
    → contains that dive type; with an unlinked row → does not.
- [ ] **Step 2:** `flutter test test/features/dive_log/presentation/utils/dive_type_autofill_test.dart` → FAIL (undefined).
- [ ] **Step 3:** Implement the entity and both functions.
- [ ] **Step 4:** Same command → PASS.
- [ ] **Step 5:** Commit `feat(dive-log): resolve a site's dive types from its own list and the mapping`.

### Task 2: Schema

**Files:**
- Create: `lib/core/database/tables/site_type_dive_type_tables.dart`
  (`SiteTypeDiveTypes`: `id` text PK, `diverId` text FK `divers`
  cascade, `siteTypeId` text, `diveTypeId` text, `linked` bool default
  true, `createdAt`, `updatedAt` int, `hlc` text nullable).
- Modify: `lib/core/database/tables/site_tables.dart` (`DiveSites.diveTypeIds`
  text nullable, comment: JSON array, null = follow site types).
- Create: `lib/core/database/migrations/helpers/site_dive_type_migrations.dart`
  (`assertSiteDiveTypesSchema()`: CREATE TABLE IF NOT EXISTS, unique index
  `(diver_id, site_type_id, dive_type_id)`, ADD COLUMN if missing).
- Modify: `database.dart` (register table, `currentSchemaVersion = 420`),
  `migrations/app_database_migrations.dart`,
  `migrations/ladder/rungs_v340_onward.dart` (v420 comment + call),
  `migrations/before_open_table_backstops.dart` and
  `before_open_child_columns.dart` (re-assert), `docs/developer/database.md`.
- Test: `test/core/database/migrations/migration_v420_site_dive_types_test.dart`
  (copy the shape of `migration_v409_trip_site_wishes_test.dart`).

- [ ] **Step 1:** Test: a v419 database migrates to 420 with the table, the
  unique index and the nullable column; an existing site's `dive_type_ids`
  is null; re-running the backstop is a no-op.
- [ ] **Step 2:** Run it → FAIL.
- [ ] **Step 3:** Implement; run build_runner unfiltered in the background
  (never `--build-filter`).
- [ ] **Step 4:** Run it → PASS; `flutter analyze`.
- [ ] **Step 5:** Commit `feat(dive-sites): schema for site dive types and the site type mapping`.

### Task 3: Mapping repository and sync

**Files:**
- Create: `lib/features/site_types/data/repositories/site_type_dive_type_repository.dart`
- Modify: sync plumbing exactly as #5167 did for `trip_site_wishes`:
  `sync_data_serializer.dart` (field, export, list entry, apply cases,
  `_applySiteTypeDiveTypeRows` by natural key (diver, site type, dive
  type), later `updatedAt` wins, ties by hlc), `sync_service.dart`,
  `sync_repository.dart`, `change_log_policy.dart` (tracked; parent root
  `divers` via `diver_id`), `diver_delete_steps.dart`, the sync parent-refs
  completeness test list.
- Modify: `site_type_repository.dart` and `dive_type_repository.dart`
  delete paths: delete mapping rows naming the deleted id.
- Modify: full UDDF export/import (`uddf_site_classification_writers.dart`,
  `uddf_site_classification_source.dart`, `uddf_full_import_service.dart`)
  to carry the mapping rows beside the custom site types, by slug or id.
- Test: `test/features/site_types/data/repositories/site_type_dive_type_repository_test.dart`,
  `test/core/services/sync/site_type_dive_type_sync_test.dart`.

**Interfaces:**
- Produces: `SiteTypeDiveTypeRepository` with
  `Future<List<SiteTypeDiveTypeLink>> getLinks(String? diverId)` and
  `Future<void> setMapping({required String diverId, required
  SiteTypeEntity siteType, required List<DiveTypeEntity> diveTypes,
  required Set<String> selectedDiveTypeIds})`, which writes only
  differences from the name match: for each dive type, desired =
  selected; nameMatch = `diveTypeIdsForSiteTypes([siteType], [t])`
  non-empty; desired == nameMatch → delete any row; else upsert row with
  `linked = desired`.
- Produces: `siteTypeDiveTypeLinksProvider` (FutureProvider, current
  diver, invalidated by the table) in
  `lib/features/site_types/presentation/providers/site_type_providers.dart`.

- [ ] **Step 1:** Repository tests: ticking a non-matched pair writes one
  linked row; unticking a name match writes one unlinked row; re-ticking it
  deletes the row; setting the mapping equal to the name match leaves the
  table empty; deleting a site type or dive type removes its rows; rows are
  per diver.
- [ ] **Step 2:** Sync tests: export/apply round trip; two devices with the
  same pair under different ids converge on one row with the later
  `linked`; a delete propagates.
- [ ] **Step 3:** Run both → FAIL. Implement. Run → PASS. `flutter analyze`.
- [ ] **Step 4:** Commit `feat(site-types): store and sync the site type to dive type mapping`.

### Task 4: Site column end to end

**Files (precedent #5099, `opening_hours`):**
- Modify: `dive_sites/domain/entities/dive_site.dart` (`final
  List<String>? diveTypeIds`, copyWith with a clear sentinel as the entity
  does for other nullable fields, props), `data/mappers/dive_site_row_mapper.dart`
  (JSON decode, tolerant: unreadable → null), `site_repository_impl.dart`
  (create/update companions), `core/services/shared_library/site_document.dart`
  and `site_document_bridge.dart`, `conflicts/catalogue/site_trip_fields.dart`,
  `site_merge_page*.dart` (survivor's list kept; offered as a field like
  others), `uddf_export_builders.dart` / `uddf_import_parsers.dart` /
  `uddf_entity_importer.dart` (Submersion extension element, as site
  classification is written), `docs/developer/reference/entities.md`.
- Test: mapper round trip, repository save/read, UDDF round trip,
  shared-library document round trip (extend the existing tests of each).

- [ ] **Step 1:** Tests: null stays null; `[]` stays `[]`; `['cave']`
  survives repository, UDDF full export/import and document bridge;
  malformed JSON reads as null.
- [ ] **Step 2:** Run → FAIL. Implement. Run → PASS. Commit
  `feat(dive-sites): a site's own dive type list`.

### Task 5: Wire resolution into every site-assign path

**Files:**
- Modify: `dive_log/presentation/widgets/dive_detail/editing/dive_site_row.dart`
  (`readDiveSiteAssigner`: read the site row's `diveTypeIds`, site types,
  dive types and `siteTypeDiveTypeLinksProvider`; call
  `diveTypeIdsForSite`).
- Modify: `dive_log/data/repositories/dive_site_snap.dart`
  (`diveTypeIdsForSite(siteId, diverId)` keeps its signature, now reads the
  site's list and the diver's links). Callers in `dive_repository_impl.dart`
  and `agent_access/.../dive_writes.dart` unchanged; drop the
  `siteTypes.isEmpty` short-circuit since an own list needs no types.
- Test: extend `dive_edit_site_dive_types_test.dart` and the data-layer
  snap tests.

- [ ] **Step 1:** Tests: assigning a site with own list `['cave']` and type
  cenote adds cave only; a quarry site with a (quarry, training) link adds
  training; a wreck site with an unlinked (wreck, wreck) row adds nothing
  and still takes back the previous site's additions; a site with own `[]`
  takes back the previous site's additions; bulk relink applies the same.
- [ ] **Step 2:** Run → FAIL. Implement. Run → PASS. Commit
  `feat(dive-log): assign a site's own and mapped dive types`.

### Task 6: Mapping sheet on Settings > Site types

**Files:**
- Create: `lib/features/site_types/presentation/widgets/site_type_dive_types_sheet.dart`
- Modify: `site_types_page.dart` (row subtitle appends the effective
  mapping, e.g. "1 site · Adds Cavern" / "Adds no dive types"; tapping a
  row, built-in or custom, opens the sheet).
- Modify: ARB files (`siteTypes_addsDiveTypes(names)`,
  `siteTypes_addsNoDiveTypes`, `siteTypes_mappingSheet_title(name)`,
  `siteTypes_mappingSheet_matchesByName`, `common` hidden marker if none
  exists).
- Test: `test/features/site_types/presentation/widgets/site_type_dive_types_sheet_test.dart`, extend `site_types_page_test.dart`.

- [ ] **Step 1:** Tests: Wreck's sheet opens with Wreck ticked and a
  "Matches by name" hint; unticking and saving writes one unlinked row and
  the subtitle reads "Adds no dive types"; ticking Training on Quarry shows
  "Adds Training"; a hidden built-in that is linked shows ticked with the
  hidden mark, a hidden one not linked is absent.
- [ ] **Step 2:** Run → FAIL. Implement (FilterChips in a `Wrap` inside a
  scrollable sheet, Save writes via `setMapping`). Run → PASS. Commit
  `feat(site-types): edit which dive types a site type adds`.

### Task 7: "Dive types here" in the site editor

**Files:**
- Modify: `dive_sites/presentation/editing/site_plain_fields.dart`
  (`siteDiveTypeIdsField`, an `EditField<DiveSite, List<String>?>` on
  `diveTypeIds`), `site_header_card_editor.dart` (new section below the
  Site types chips), `site_reader_sitting.dart` (a reader's sitting shows
  it read-only and never suggests it).
- Create: `dive_sites/presentation/editing/site_dive_types_field.dart`
  (the widget: Following line "From site types: Cavern" / "None from site
  types" + "Choose for this site"; Own list chips + "Use site type
  defaults"; own empty list reads "No dive types from this site"; the
  Following line recomputes from the sitting's current site types).
- ARB: `diveSites_diveTypesHere`, `diveSites_diveTypesFromSiteTypes(names)`,
  `diveSites_diveTypesNoneFromSiteTypes`, `diveSites_diveTypesChooseForSite`,
  `diveSites_diveTypesUseDefaults`, `diveSites_diveTypesNoneFromSite`.
- Test: `test/features/dive_sites/presentation/editing/site_dive_types_field_test.dart`.

- [ ] **Step 1:** Tests: a cenote site with a (cenote, cavern) link shows
  "From site types: Cavern"; Choose starts the chips at Cavern ticked and
  sets the field to `['cavern']`; ticking Cave writes `['cavern','cave']`
  in dive type order; Use site type defaults sets null; changing the site
  types in the sitting updates the Following line; a deleted custom id in
  the list shows no chip; a reader sitting shows chips disabled.
- [ ] **Step 2:** Run → FAIL. Implement. Run → PASS. Commit
  `feat(dive-sites): choose a site's own dive types`.

### Task 8: Site detail, agent access, demo data

**Files:**
- Modify: `site_detail_page.dart` (where types show: "Dive types here:
  Cave" when the site has its own list).
- Modify: agent access `site_records.dart` / `site_documents.dart` /
  `site_writes.dart` (`diveTypeIds`), add a record + write family for the
  mapping as `agent_write_coverage` requires, regenerate
  `sql_column_notes.generated.dart` with its tool.
- Modify: `tool/demo_data/src/seeders/` site seeder (two sites with own
  lists, one Quarry → Training link).
- Test: extend the site records/writes tests; detail page widget test.

- [ ] **Step 1:** Tests, run → FAIL, implement, run → PASS. Commit
  `feat(dive-sites): show and expose a site's dive types`.

### Finish

- [ ] `dart format .`, `flutter analyze`, the changed test files only.
- [ ] After screenshots with the throwaway golden (same screens and widths
  as before, plus the mapping sheet), then delete the throwaway test and
  its `goldens/` directory before committing.
