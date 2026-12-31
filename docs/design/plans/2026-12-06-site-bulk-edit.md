# Site bulk edit Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans
> to implement this plan task-by-task, inline (the build-feature workflow runs
> it natively). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** An Edit action in the site list's selection mode that opens a page
editing location, water type, difficulty, site types, tags, and entry and exit
methods across every selected site, with one transaction and Undo.

**Architecture:** A pure request and snapshot model in `domain/`, a
`BulkSiteEditService` in `data/services/` that writes the site rows and the
tag and type junctions inside `ChangeLogScope.bulk`, and a `SiteBulkEditPage`
(main file plus `part` files) reached by a new `bulkEditSites` route. The page
reuses `BulkFieldGate` and `BulkMembershipEditor` from the dive bulk edit.

**Tech Stack:** Flutter, Riverpod, Drift, go_router, ARB localisation.

**Spec:** `docs/design/specs/2026-12-06-site-bulk-edit-design.md`

## Global Constraints

- Only switched-on columns are written; a site whose columns would not change
  is neither written nor marked pending.
- Library sites the profile may not edit (`LibraryEditStamper.mayEdit`) are
  skipped and counted; editable library sites are stamped after commit.
- Country changes set `countryCode` from `countryCodeOnSave`; a cleared country
  clears the code.
- Tags and types change only through `SiteClassificationRepository`'s many-site
  writers; the site row is not marked pending for them.
- Apply and undo each run in `ChangeLogScope.bulk(label: ChangeLogLabels.bulkEdit)`
  and end with one `SyncEventBus.notifyLocalChange()`.
- Undo restores only the columns the edit wrote (plus `countryCode` with
  country) and the touched tag and type ids.
- No new public write method on any repository (the agent write coverage
  guard counts them); the service writes through the database directly, as
  `BulkDiveEditService` does.
- Every string in all 12 ARB files (ar, de, en, es, fr, he, hu, it, ja, nl,
  pt, zh), feature-grouped next to the `diveSites_list_*` keys; Arabic plurals
  carry zero, one, two, few, many, other.
- Files 200 to 400 lines typical, 800 max. No emojis. No em-dashes.

## Review Focus

1. A selection mixing editable sites and library sites the profile reads only:
   the read-only ones keep every value and every tag, and the count of skipped
   sites is shown. (Task 2 test, Task 4 test.)
2. A field switched on and left blank: it is cleared on every edited site, and
   Undo puts each site's own old value back. (Task 2 test.)
3. Tags already on some of the selection, left as is: untouched on every site;
   Undo after "off all" restores exactly the sites that had it. (Task 2 test.)
4. Entry methods Add on sites that already hold one of them: no duplicate, and
   the site's existing order is kept. (Task 1 test.)
5. A sync change to another column landing between apply and Undo: survives
   the Undo. (Task 2 test.)

---

### Task 1: Request, methods op and snapshot model

**Files:**
- Create: `lib/features/dive_sites/domain/entities/site_bulk_edit_request.dart`
- Test: `test/features/dive_sites/domain/entities/site_bulk_edit_request_test.dart`

**Interfaces:**
- Produces:
  - `enum SiteMethodsMode { add, remove, replace }`
  - `class SiteMethodsOp { final SiteMethodsMode mode; final List<EntryMethod> methods; List<EntryMethod> applyTo(List<EntryMethod> current); }`
  - `class SiteBulkEditRequest { final List<String> siteIds; final DiveSitesCompanion scalars; final bool countryChanged; final SiteMethodsOp? entryMethods; final SiteMethodsOp? exitMethods; final MembershipDelta tags; final MembershipDelta types; bool get isEmpty; }`
    (`scalars` holds only switched-on columns among country, region, city,
    island, bodyOfWater, waterType, difficulty; never countryCode, entryMethod
    or exitMethod, which the service derives per site.)
  - `class SiteBulkEditSnapshot { final Map<String, DiveSite> priorRows; final Set<String> writtenColumns; final Map<String, List<String>> priorTagIds; final Map<String, List<String>> priorTypeIds; final List<String> touchedTagIds; final List<String> touchedTypeIds; final List<String> librarySiteIds; }`
    (`DiveSite` is the Drift row class; `writtenColumns` uses Drift column
    names such as `country`, `country_code`, `entry_method`.)

- [ ] **Step 1: Write the failing tests**

```dart
test('add keeps order and drops duplicates', () {
  const op = SiteMethodsOp(mode: SiteMethodsMode.add,
      methods: [EntryMethod.shore, EntryMethod.boat]);
  expect(op.applyTo([EntryMethod.boat, EntryMethod.giantStride]),
      [EntryMethod.boat, EntryMethod.giantStride, EntryMethod.shore]);
});
test('remove drops only the named methods', () { ... expect([EntryMethod.giantStride]) });
test('replace with nothing clears', () { ... expect(isEmpty) });
test('an empty request reports isEmpty', () {
  expect(const SiteBulkEditRequest(siteIds: ['a']).isEmpty, isTrue);
});
test('a tag delta alone is not empty', () { ... isFalse });
```

(Use the real `EntryMethod` values from `lib/core/constants/enums.dart`.)

- [ ] **Step 2: Run** `flutter test test/features/dive_sites/domain/entities/site_bulk_edit_request_test.dart`; expect compile failure.
- [ ] **Step 3: Implement** the types above; `isEmpty` is true when `scalars.toColumns(false)` is empty, both method ops are null, and both deltas are empty.
- [ ] **Step 4: Run the test**; expect PASS.
- [ ] **Step 5: Commit** `feat(dive-sites): bulk edit request model for sites`.

### Task 2: BulkSiteEditService apply and undo

**Files:**
- Create: `lib/features/dive_sites/data/services/bulk_site_edit_service.dart`
- Test: `test/features/dive_sites/data/services/bulk_site_edit_service_test.dart`

**Interfaces:**
- Consumes: Task 1 types; `SiteClassificationRepository.getTagIdsBySite`,
  `getTypeIdsBySite`, `addTagsToSites`, `removeTagsFromSites`,
  `addTypesToSites`, `removeTypesFromSites`; `LibraryEditStamper.mayEdit`,
  `stamp`; `SiteRepository.getSitesByIds`, `stampLibraryEdit`;
  `countryCodeOnSave`; `encodeEntryMethods`; `SyncRepository.markRecordPending`.
- Produces:
  - `class BulkSiteEditService { Future<({List<String> editable, List<String> skipped})> partitionEditable(List<String> siteIds, {String? actingDiverId}); Future<SiteBulkEditSnapshot> apply(SiteBulkEditRequest req, {String? actingDiverId}); Future<void> undo(SiteBulkEditSnapshot snapshot, {String? actingDiverId}); }`
  - `final bulkSiteEditServiceProvider = Provider<BulkSiteEditService>(...)`

- [ ] **Step 1: Write the failing tests** (test database via `setUpTestDatabase`, sites via `seedSite` plus direct companion inserts for the columns under test):
  - `apply sets region on every site and leaves city alone`
  - `blank country clears country and its code`
  - `a changed country takes its code from countryCodeOnSave` (`'Mexico'` gives `'MX'`)
  - `entry methods add merges per site` (two sites with different lists)
  - `an unchanged site is not marked pending` (one site already holds the value; assert its `updatedAt` is unchanged)
  - `tags on all adds the tag to sites without it, off all removes it everywhere, left as is is untouched`
  - `types follow the same rules as tags`
  - `partitionEditable skips a library site the profile may not edit` (seed a site with `sharedLibraryId` and no editor membership)
  - `undo restores each site's own prior region and tags`
  - `undo keeps a later change to another column` (apply region, then write `hazards` directly, undo, expect hazards kept and region restored)
  - `apply and undo each fire one local change notification`
- [ ] **Step 2: Run the file**; expect failures.
- [ ] **Step 3: Implement.**
  - `apply`: inside `ChangeLogScope.bulk(db, label: ChangeLogLabels.bulkEdit, body: ...)`. Read prior rows (`select diveSites where id in`), prior tag and type ids (only when the matching delta is non-empty), then one `_db.transaction`: per site build the companion (request scalars, plus `countryCode` when `countryChanged`, plus `entryMethod` / `exitMethod` from `op.applyTo(decoded current)` via `encodeEntryMethods`), skip it when `current.copyWithCompanion(companion) == current`, else write with `updatedAt` and `markRecordPending(entityType: 'diveSites', ...)`. Then the junction writes: add ids missing per site, remove ids present per site, with `notify: false` semantics (the many-site writers already skip notifying). After commit: stamp library sites (`stampLibraryEdit(before, after)` for columns; `LibraryEditStamper.stamp(id, {'tags'})` / `{'siteTypes'}` when their links changed), then `SyncEventBus.notifyLocalChange()`.
  - `undo`: same scope; per site write only `writtenColumns` back from `priorRows`, skipping unchanged; restore membership of `touchedTagIds` / `touchedTypeIds` to `priorTagIds` / `priorTypeIds`; stamp and notify as above.
  - Chunk `isIn` reads by 500 ids.
- [ ] **Step 4: Run the file**; expect PASS.
- [ ] **Step 5: Commit** `feat(dive-sites): bulk site edit service with undo`.

### Task 3: Route and Edit action

**Files:**
- Modify: `lib/core/router/app_router.dart` (beside `mergeSite`, about line 733)
- Modify: `lib/features/dive_sites/presentation/widgets/site_list_content.dart` (`_bulkActions`, about line 1371)
- Create: `lib/features/dive_sites/presentation/pages/site_bulk_edit_page.dart` (a stub `SiteBulkEditPage({required List<String> siteIds})` here; Task 4 fills it)
- Test: `test/features/dive_sites/presentation/widgets/site_list_content_bulk_edit_test.dart`

**Interfaces:**
- Produces: route `GoRoute(path: 'bulk-edit', name: 'bulkEditSites')` under `/sites`, `redirect` to `/sites` when `state.extra` has no ids, `builder` passing `siteIds`; `BulkAction(id: 'edit', icon: Icons.edit, label: l10n.diveSites_list_selection_editTooltip, minCount: 1, onInvoke: _openBulkEdit)` placed first in `_bulkActions`.

- [ ] **Step 1: Write the failing test** (harness as in `site_list_content_library_test.dart`, with a router that has a `bulkEditSites` route rendering `Text('edit ${ids.join(',')}')`): select two sites, tap `selection_action_edit` (or the overflow's `selection_menu_edit`), expect `edit a,b`.
- [ ] **Step 2: Run**; expect FAIL.
- [ ] **Step 3: Implement** the action (`context.pushNamed('bulkEditSites', extra: ids)`, returns `BulkActionOutcome.completed`), the route, the stub page, and the ARB key `diveSites_list_selection_editTooltip` ("Edit") in all 12 locales.
- [ ] **Step 4: Run**; expect PASS.
- [ ] **Step 5: Commit** `feat(dive-sites): Edit action for selected sites`.

### Task 4: The bulk edit page

**Files:**
- Modify: `lib/features/dive_sites/presentation/pages/site_bulk_edit_page.dart` (state, load, scaffold, sections)
- Create: `lib/features/dive_sites/presentation/pages/site_bulk_edit_page_rows.dart` (part: text, enum and methods rows)
- Create: `lib/features/dive_sites/presentation/pages/site_bulk_edit_page_classification.dart` (part: tags and types editors and their add dialogs)
- Create: `lib/features/dive_sites/presentation/pages/site_bulk_edit_page_save.dart` (part: build request, confirm dialog, apply, Undo SnackBar)
- Modify: all 12 `lib/l10n/arb/app_*.arb`
- Test: `test/features/dive_sites/presentation/pages/site_bulk_edit_page_test.dart`

**Interfaces:**
- Consumes: Task 2's service and `partitionEditable`; `BulkFieldGate`
  (`lib/features/dive_log/presentation/widgets/bulk_field_gate.dart`);
  `BulkMembershipEditor`, `BulkMembershipLabels`, `MembershipDelta`,
  `BulkChangeSummary`, `summarizeBulkMembership`; `FormSection`,
  `ResponsiveFormColumns`; `siteTypesProvider`, `hiddenBuiltInIdsProvider`,
  `TagInputWidget`, `showTagPickerSheet(scope: TagScope.sites)`;
  `WaterType` / `SiteDifficulty` `localizedName`; `EntryMethod.localizedName`.
- Produces: `SiteBulkEditPage` (ConsumerStatefulWidget).

Layout: AppBar title `diveSites_bulkEdit_title(count)` ("Edit {count} sites",
plural), Save action. Sections: Location (country, region, city, island, body
of water as gated `TextFormField`s; water type and difficulty as gated
dropdowns with a "None" item), Classification (site types, tags), Access
(entry, exit: gated `SegmentedButton<SiteMethodsMode>` plus `FilterChip`s of
`EntryMethod.values`). A skipped line `diveSites_bulkEdit_skipped(n)` ("{n}
library sites you can't edit are skipped", plural) under the sections when
`n > 0`; when every site is skipped the body is that message only
(`diveSites_bulkEdit_allSkipped`) and Save is absent.

Save: an empty request shows `diveSites_bulkEdit_nothingToSave` in a SnackBar.
Otherwise a confirm `AlertDialog` (`diveSites_bulkEdit_confirmTitle`, apply
button `diveSites_bulkEdit_confirmApply`) lists each switched-on field as
"Set {field} to {value}" or "Clear {field}" (`diveSites_bulkEdit_setField`,
`diveSites_bulkEdit_clearField`) plus `BulkChangeSummary` for tags and types.
On apply: pop the page, SnackBar `diveSites_bulkEdit_done(count)` with action
`diveSites_list_bulkDelete_undo` calling `service.undo(snapshot)` and
`persist: false`; on error a SnackBar `diveSites_bulkEdit_failed` and the page
stays. SnackBars go through the messenger captured before the pop, as the dive
bulk save does.

- [ ] **Step 1: Write the failing widget tests:**
  - `shows the count in the title and the three sections`
  - `switching on region and typing writes it to every site` (tap Save, confirm, read the rows)
  - `a library site the profile cannot edit is counted and left alone`
  - `all sites read-only shows the message and no Save`
  - `Save with nothing switched on says so and writes nothing`
  - `Undo restores the region` (tap the SnackBar action)
  - `phone width lays out without overflow` (390 x 844)
- [ ] **Step 2: Run**; expect FAIL.
- [ ] **Step 3: Implement** the page and the ARB keys (all 12 locales, translated, grouped with `diveSites_list_*`).
- [ ] **Step 4: Run** the page test, then `flutter test test/l10n` only if an l10n guard file exists for plurals in this repo (run the specific file by path); expect PASS.
- [ ] **Step 5: Commit** `feat(dive-sites): bulk edit page for sites`.

### Task 5: Finish

- [ ] `dart format .`, `flutter analyze` (whole repo), and the four new test files by path. Expect no issues and PASS.
- [ ] Delete `test/_pr_shots/` from the working tree before any push (it is untracked).
