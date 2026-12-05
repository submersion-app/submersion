# Equipment catalogue browser Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline in this session. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Let a diver browse the built-in equipment catalogue by type, open a page per model with similar models, compare two to four models, pick a model from the gear editor, add a model to their gear or wanted list, and suggest corrections or missing models as issues in the catalogue repository.

**Architecture:** Pure domain functions (browse query, measure, similarity, in-your-gear index, suggestion URLs) under `lib/features/equipment/domain/catalogue/`, each with unit tests. Three routed pages under `lib/features/equipment/presentation/catalogue_browser/`, reading `equipmentCatalogueProvider`. The editor and new-item flows reuse the existing review sheet (`showGearCatalogueReview`, `holdGearCatalogueReview`). Suggestions reuse `openLinkOrOfferCopy` and `longestFittingPrefix`.

**Tech Stack:** Flutter, Riverpod (`core/providers/provider.dart`), go_router, ARB l10n (12 files).

**Spec:** `docs/design/specs/2026-12-05-equipment-catalogue-browser-design.md`

## Global Constraints

- No schema change; nothing touches the main database, sync or the catalogue cache.
- New files at most 800 lines, 200 to 400 typical; `app_router.dart` gains route entries only, from a `catalogueBrowserRoutes()` helper.
- `catalogue` routes go before the `:equipmentId` catch-all; `compare` before `:recordId`.
- Specs in the diver's units through `catalogueOfferValueText` / `formatAttributeValue`; choice keys through their localized label.
- Every string through ARB, in all 12 files (`app_en.arb` plus 11 locales), inserted by anchor line, never by JSON round trip; `flutter gen-l10n` only after every locale has its translation.
- Colours, type, spacing and radii from `docs/developer/ui-conventions.md`; no em-dashes anywhere.
- Attribute keys for specs, sorting, similarity, corrections and new-model specs come from `catalogueAttributeDefs(type)` only.
- Suggestion repository `submersion-app/equipment-catalogue`; forms `catalogue-correction.yml` and `new-model.yml`; URL limit `speciesSuggestionMaxUrlLength` (8000).
- Local tests: only the test files a task wrote or changed, by path (never a folder).

## Review Focus

1. A thickness like `"7/5"` or focal length `"8-15"` (and unparseable `"semi"`) in sort and similarity: leading figure, or text when none. Tested in Task 1 and Task 2.
2. A record id in the address that the catalogue on this device lacks (model page and compare): a not-found message, never a crash. Tested in Tasks 6 and 7.
3. A long maker plus model name (40+ characters) in a phone-width row, model page header and compare column: ellipsis, no overflow. Tested in Tasks 5, 6 and 7.
4. The catalogue not yet loaded or empty (web before load, a corrupt cache): browser shows the unavailable message. Tested in Task 5.
5. A new-model suggestion from an item that carries a per-item key (`identifier`, `size`) and purchase data: none of it in the URL. Tested in Task 3.

---

### Task 1: Browse query, measures and type counts

**Files:**
- Create: `lib/features/equipment/domain/catalogue/catalogue_browse.dart`
- Modify: `lib/features/equipment/domain/catalogue/equipment_catalogue.dart` (add `typeCounts`, `recordsOfType`)
- Test: `test/features/equipment/domain/catalogue/catalogue_browse_test.dart`

**Interfaces:**
- Produces:
  - `Map<EquipmentType, int> EquipmentCatalogue.typeCounts` (types with records only)
  - `List<EquipmentCatalogueRecord> EquipmentCatalogue.recordsOfType(EquipmentType type)` (catalogue order)
  - `double? catalogueMeasure(EquipmentAttributeDef def, Object? value)`: number kinds as `toDouble()`; thickness and focal length by leading figure (`RegExp(r'^\s*(\d+(?:[.,]\d+)?)')`, comma as decimal point); else null.
  - `List<EquipmentAttributeDef> catalogueSortDefs(EquipmentCatalogue c, EquipmentType type)`: defs of `catalogueAttributeDefs(type)` of kind number, thickness or focalLength that at least one record of the type has a measurable value for.
  - `class CatalogueBrowseQuery { final EquipmentType type; final String? maker; final String words; final String? sortKey; final bool ascending; copyWith(...) }` (sortKey null = by name)
  - `List<EquipmentCatalogueRecord> browseCatalogue(EquipmentCatalogue c, CatalogueBrowseQuery q)`
  - `List<String> catalogueRowSpecKeys(EquipmentCatalogueRecord r, {String? sortKey})`: up to 3 keys, `sortKey` first when the record has it, then `catalogueAttributeDefs` order.

- [ ] **Step 1: Write failing tests**: `typeCounts` skips empty types; `catalogueMeasure` gives 7 for `"7/5"`, 6.5 for `"6,5"`, 8 for `"8-15"`, null for `"semi"`, 1200 for num 1200; maker filter matches an alias; words match model alias via `catalogueNameKey` contains; sort by name is maker then model with `compareTextForSort`; sort by `lumens` descending puts records without lumens last ordered by name, ascending flips only the measured part; `catalogueRowSpecKeys` returns sortKey first then type order, max 3.
- [ ] **Step 2: Run** `flutter test test/features/equipment/domain/catalogue/catalogue_browse_test.dart`, expect compile failure.
- [ ] **Step 3: Implement** the interfaces above.
- [ ] **Step 4: Run** the test file, expect PASS.
- [ ] **Step 5: Commit** `feat(equipment): browse the equipment catalogue by type, maker and words`.

### Task 2: Similar models

**Files:**
- Create: `lib/features/equipment/domain/catalogue/catalogue_similarity.dart`
- Test: `test/features/equipment/domain/catalogue/catalogue_similarity_test.dart`

**Interfaces:**
- Consumes: `catalogueMeasure` (Task 1).
- Produces: `List<EquipmentCatalogueRecord> similarCatalogueRecords(EquipmentCatalogue c, EquipmentCatalogueRecord r, {int limit = 5})`.

Distance per shared key: measurable (both measures non-null) `|a-b| / max(|a|,|b|)`, 0 when both 0; otherwise normalised text equality (`catalogueNameKey` of `toString()`) 0 or 1. Mean over shared keys; records sharing no key are dropped; ties: same maker (by `catalogueNameKey`) first, then `compareTextForSort` on `"maker model"`.

- [ ] **Step 1: Write failing tests**: excludes `r` itself and other types; a record sharing no key is absent; 1000 lm is closer to 1200 lm than 500 lm; equal distance prefers same maker; `"7/5"` vs `"7"` distance 0; choice mismatch distance 1; limit honoured; empty when nothing shares a key.
- [ ] **Step 2: Run** the file, expect failure. **Step 3: Implement.** **Step 4: Run**, PASS.
- [ ] **Step 5: Commit** `feat(equipment): rank similar catalogue models by their specs`.

### Task 3: Suggestion URLs

**Files:**
- Create: `lib/features/equipment/domain/catalogue/catalogue_suggestion.dart` (entities), `lib/features/equipment/domain/catalogue/catalogue_suggestion_url.dart`
- Test: `test/features/equipment/domain/catalogue/catalogue_suggestion_url_test.dart`

**Interfaces:**
- Produces:
  - `const catalogueSuggestionRepository = 'submersion-app/equipment-catalogue'`, `catalogueCorrectionTemplate = 'catalogue-correction.yml'`, `catalogueNewModelTemplate = 'new-model.yml'`.
  - `class CatalogueCorrection { recordId, maker, model, EquipmentType type, String fieldLabel, String fieldKey, String current, String suggested, String? source, String? note, DateTime? catalogueDate }` with `copyWith`, Equatable.
  - `class CatalogueNewModel { maker, model, EquipmentType type, List<String> specLines, String? source, String? note }` with `copyWith`, Equatable.
  - `List<String> newModelSpecLines(EquipmentItem item, String Function(EquipmentAttributeDef def, EquipmentAttribute attr) shown)`: one `"<label>: <shown>"` per item attribute whose key is in `catalogueAttributeDefs(item.type)`, in that order. Labels are English (`EquipmentAttributeDef` English name), values via `shown`.
  - `Uri buildCatalogueCorrectionUrl({required CatalogueCorrection c, required String locale, required String appVersion})`: keys `template, title ("Correction: <maker> <model>"), record_id, record ("<maker> <model> (<type.name>)"), field ("<label> (<key>)"), current, suggested, source?, note?, catalogue_date? (yyyy-MM-dd), app_version, locale`.
  - `Uri buildCatalogueNewModelUrl({required CatalogueNewModel m, required String locale, required String appVersion})`: keys `template, title ("New model: <maker> <model>"), maker, model, type ("<displayName> (<name>)"), specs (lines joined "\n"), source?, note?, app_version, locale`.
  - Both trim with `longestFittingPrefix` to `speciesSuggestionMaxUrlLength`: note, then specs (or suggested for a correction, floor 1), then source, then model and maker last with floor 1.

- [ ] **Step 1: Write failing tests**: every key present for a full correction and new model; optional keys omitted when blank; a 20,000-character note is trimmed and the URL fits 8000 while maker and model survive whole; `newModelSpecLines` on an item with `identifier`, `size`, a purchase price and `lumens` yields only the lumens line (Review Focus 5); host is `github.com`, path `/submersion-app/equipment-catalogue/issues/new`.
- [ ] **Step 2 to 4:** run, implement, run.
- [ ] **Step 5: Commit** `feat(equipment): build catalogue correction and new-model issue links`.

### Task 4: In your gear, picked names, and the new-item request

**Files:**
- Create: `lib/features/equipment/domain/catalogue/catalogue_gear_index.dart`
- Modify: `lib/features/equipment/presentation/providers/equipment_catalogue_providers.dart` (add provider), `lib/features/equipment/domain/catalogue/equipment_catalogue_offer.dart` (`offerFor` gains `bool namesTicked = false`), `lib/features/equipment/presentation/editing/gear_item_new_sitting.dart` (`NewGearItemRequest` gains `catalogueId`, `status`), `lib/features/equipment/presentation/pages/equipment_detail_page_creating.dart` (seed status; open the review once)
- Test: `test/features/equipment/domain/catalogue/catalogue_gear_index_test.dart`, `test/features/equipment/domain/catalogue/equipment_catalogue_offer_test.dart` (add cases), `test/features/equipment/presentation/pages/equipment_detail_page_new_test.dart` (add cases)

**Interfaces:**
- Produces:
  - `Map<String, List<EquipmentItem>> catalogueGearIndex(List<EquipmentItem> items, EquipmentCatalogue c)`: keyed by `catalogueIdAfterRename(item, c)` when non-null and `c.byId` has it.
  - `final catalogueGearByRecordProvider = FutureProvider<Map<String, List<EquipmentItem>>>` from `allEquipmentProvider` and `equipmentCatalogueProvider` (every status; shared items are in `allEquipmentProvider`; confirm with a test that a shared item counts).
  - `offerFor(..., namesTicked: true)`: brand and model rows start ticked even when the item holds a value.
  - `NewGearItemRequest.fromQuery` reads `catalogue` and `status` (`EquipmentStatus.values.asNameMap()`, unknown ignored).
  - On a new item with `catalogueId` known to the catalogue: seed `type` from the record and `status` from the request; after the first frame, `showGearCatalogueReview(context, offerFor(working, record, catalogueDate: c.generatedAt))` once, and `holdGearCatalogueReview` with the result.

- [ ] **Step 1: Write failing tests**: index drops a renamed item whose names no longer name its record and an id the catalogue lacks; keeps a sold item; `namesTicked` brand row `startTicked` true for an existing "Other" brand; `fromQuery({'catalogue': 'x', 'status': 'wanted'})` and `status: 'bogus'` gives null; widget: `/equipment/new?type=light&catalogue=<id>&status=wanted` opens the review sheet with brand and model rows, Apply fills brand and model, status field shows Wanted.
- [ ] **Step 2 to 4:** run each file, implement, run.
- [ ] **Step 5: Commit** `feat(equipment): start a new item from a catalogue model, in gear or wanted`.

### Task 5: Routes and the browser page

**Files:**
- Create: `lib/features/equipment/presentation/catalogue_browser/catalogue_browser_routes.dart` (`List<RouteBase> catalogueBrowserRoutes()`, path constants), `catalogue_browser_page.dart`, `catalogue_browser_filters.dart`, `catalogue_record_row.dart`, `catalogue_browser_state.dart` (in-memory last type: `StateProvider<EquipmentType?> catalogueBrowserLastTypeProvider`; compare ticks live in the page's own `State`)
- Modify: `lib/core/router/app_router.dart` (spread `...catalogueBrowserRoutes()` before `catalogue-review`), `lib/l10n/arb/app_en.arb`
- Test: `test/features/equipment/presentation/catalogue_browser/catalogue_browser_page_test.dart`, `test/core/router/` route test if one exists for equipment (else in the page test with a GoRouter)

**Interfaces:**
- Produces:
  - Paths: `/equipment/catalogue`, `/equipment/catalogue/compare`, `/equipment/catalogue/:recordId`; `String catalogueRecordLocation(String id)`, `String catalogueCompareLocation(List<String> ids)`, `String catalogueBrowserLocation({EquipmentType? type, String? maker, String? words})`.
  - `class CatalogueBrowserPage extends ConsumerStatefulWidget { const CatalogueBrowserPage({CatalogueBrowseQuery? initial, ValueChanged<EquipmentCatalogueRecord>? onPick, bool typeLocked = false}) }`; `onPick != null` is pick mode (no checkboxes; model page action "Use this model").
  - `Future<EquipmentCatalogueRecord?> pickFromCatalogue(BuildContext context, {required EquipmentType type, required bool typeLocked, String? brand, String? model})` pushing the page with `Navigator.push` and returning the pick.
  - `class CatalogueRecordRow extends ConsumerWidget { record, sortKey, inYourGear, ticked (bool?), onTick, onTap }`.

Behaviour per spec "Browser": type dropdown with counts, maker dropdown reset on type change, search field, sort menu (`catalogueSortDefs`, name first) with ascending toggle, header `"<n> models · catalogue of <date>"`, empty result with "Suggest a model", last row "Can't find your model? Suggest it" (both call Task 9's `suggestCatalogueModel`, stubbed as a no-op callback parameter until Task 9), unavailable state, two-pane at width >= the app's master-detail breakpoint (selection in page state, the right pane is Task 6's `CatalogueModelView`; a placeholder until then), compare ticks max 4 with snack bar, "Compare (n)" app bar action at 2+.

- [ ] **Step 1: Write failing widget tests** (phone 390 and desktop 1200): type dropdown lists only types with records and their counts; switching type clears maker and ticks; typing filters; empty result shows the suggest button; a fifth tick shows the snack bar and stays at four; Compare appears at two; a record in your gear shows the tag; a 60-character model name ellipsizes with no overflow (Review Focus 3); a 2-record and a 359-record type render; catalogue empty shows the unavailable message (Review Focus 4); route `/equipment/catalogue` and `/equipment/catalogue/compare` are not taken by `:equipmentId`.
- [ ] **Step 2:** run, expect failure. **Step 3:** implement, adding English strings to `app_en.arb` under the `equipment_catalogueBrowser_` prefix, then `flutter gen-l10n`. **Step 4:** run, PASS.
- [ ] **Step 5: Commit** `feat(equipment): a catalogue browser page by type, maker and words`.

### Task 6: Model page

**Files:**
- Create: `lib/features/equipment/presentation/catalogue_browser/catalogue_model_page.dart` (route page), `catalogue_model_view.dart` (body, used by the page and the browser's right pane), `catalogue_model_sections.dart` (specs, aliases, links, sources, similar)
- Modify: `catalogue_browser_routes.dart`, `catalogue_browser_page.dart` (right pane), `app_en.arb`
- Test: `test/features/equipment/presentation/catalogue_browser/catalogue_model_page_test.dart`

**Interfaces:**
- Consumes: `similarCatalogueRecords` (Task 2), `catalogueGearByRecordProvider` (Task 4), `catalogueRowSpecKeys`/`CatalogueRecordRow` (Tasks 1, 5).
- Produces: `class CatalogueModelView extends ConsumerWidget { recordId, ValueChanged<EquipmentCatalogueRecord>? onPick, ValueChanged<String>? onOpenRecord }`; actions "Add to my gear" (`context.push('/equipment/new?type=<t>&catalogue=<id>')`), "Add to wanted" (same plus `&status=wanted`), "Suggest a correction" (Task 9 hook), "Use this model" in pick mode (calls `onPick`, hides both Adds).

- [ ] **Step 1: Write failing tests**: full record shows every spec in `catalogueAttributeDefs` order in metric and imperial settings (`lumens` unitless, `depth_rating_m` 100 m / 328 ft), aliases, links, a source line per source; a record with no attributes shows the no-specs line; one linked item shows "In your gear: <name>", two show "2 items in your gear", a sold one shows "Sold"; Similar models lists up to five and hides with none; unknown id shows the not-found message (Review Focus 2); Add to wanted pushes the expected location; pick mode shows Use this model and no Add; a 60-character name in the header does not overflow at 390.
- [ ] **Step 2 to 4:** run, implement (strings to `app_en.arb`, `flutter gen-l10n`), run.
- [ ] **Step 5: Commit** `feat(equipment): a page per catalogue model with its specs, sources and similar models`.

### Task 7: Compare

**Files:**
- Create: `lib/features/equipment/presentation/catalogue_browser/catalogue_compare_page.dart`
- Modify: `catalogue_browser_routes.dart`, `app_en.arb`
- Test: `test/features/equipment/presentation/catalogue_browser/catalogue_compare_page_test.dart`

**Interfaces:**
- Produces: `class CatalogueComparePage extends ConsumerWidget { const CatalogueComparePage({required List<String> ids}) }`. Rows: union of keys in `catalogueAttributeDefs` order, missing shows "Not listed"; a "Maker's pages" row; label column fixed, record columns in a horizontal scroll on phone; per-column remove (`context.replace(catalogueCompareLocation(rest))`, back to the browser at one left).

- [ ] **Step 1: Write failing tests**: 2 and 4 records render all union rows; a missing value shows Not listed; unknown ids dropped; fewer than two known shows the not-found message; remove drops the column; no colour or badge marks a larger value (assert no `Icon` of trend kind and identical text style across a row); phone width 390 with 4 columns has no overflow.
- [ ] **Step 2 to 4:** run, implement, run.
- [ ] **Step 5: Commit** `feat(equipment): compare two to four catalogue models side by side`.

### Task 8: Pick from the gear editor

**Files:**
- Create: `lib/features/equipment/presentation/editing/gear_item_catalogue_pick.dart`
- Modify: `lib/features/equipment/presentation/widgets/gear_catalogue_name_row.dart` (optional `VoidCallback? onBrowse`, an `IconButton` with tooltip "Browse catalogue" after the model field), `lib/features/equipment/presentation/editing/gear_item_details_editor.dart` (pass `onBrowse`)
- Test: `test/features/equipment/presentation/editing/gear_item_catalogue_pick_test.dart`

**Interfaces:**
- Consumes: `pickFromCatalogue` (Task 5), `offerFor(namesTicked: true)` (Task 4), `showGearCatalogueReview`, `holdGearCatalogueReview`.
- Produces: `Future<void> pickGearFromCatalogue(BuildContext context, WidgetRef ref, EditSession<EquipmentItem> session, {required bool isNew})`: opens the browser on the working type (`typeLocked: !isNew`), brand as maker filter when it names a maker of that type, model as words; on a pick opens the review with `namesTicked: true`; on Apply in a new item whose type differs, `session.set(gearTypeField, record.type)` before `holdGearCatalogueReview`; dismiss writes nothing.

- [ ] **Step 1: Write failing tests**: existing item "Other"/"X" picks a record, review shows brand and model rows ticked, Apply sets both and links; dismiss leaves brand, model and link unchanged; new item on regulator picks a light: Apply sets type light; existing item's browser has the type dropdown disabled.
- [ ] **Step 2 to 4:** run, implement, run.
- [ ] **Step 5: Commit** `feat(equipment): pick a gear item's model from the catalogue browser`.

### Task 9: Suggestion dialogs and entry points

**Files:**
- Create: `lib/features/equipment/presentation/catalogue_browser/catalogue_correction_dialog.dart`, `catalogue_new_model_dialog.dart`, `lib/features/equipment/presentation/helpers/catalogue_suggestion_actions.dart`
- Modify: `catalogue_model_view.dart` and `catalogue_browser_page.dart` (wire the hooks), `lib/features/equipment/presentation/pages/equipment_detail_page_menu.dart` ("Suggest for the catalogue" for an unlinked item with brand and model, value `'suggest-catalogue'`), `lib/features/equipment/presentation/widgets/gear_catalogue_notice.dart` (menu entry "Browse catalogue", value `kCatalogueBrowserMenuValue`, handled by the existing `handle...` pattern), `lib/features/equipment/presentation/pages/equipment_list_page.dart` (add the entry), `lib/features/equipment/presentation/widgets/gear_manufacturer_card.dart` ("View in catalogue" row opening `catalogueRecordLocation`)
- Test: `test/features/equipment/presentation/catalogue_browser/catalogue_suggestion_dialogs_test.dart`, plus cases in `equipment_detail_page_test.dart`, `equipment_list_page_test.dart`, `gear_manufacturer_card_test.dart`

**Interfaces:**
- Produces: `Future<void> suggestCatalogueCorrection(BuildContext context, WidgetRef ref, EquipmentCatalogueRecord record)`, `Future<void> suggestCatalogueModel(BuildContext context, WidgetRef ref, {EquipmentItem? item, EquipmentType? type, String? maker, String? model})`. Both: dialog, then the same version and locale handling as `suggestEquipmentCategory`, then `openLinkOrOfferCopy(context, uri, launch: ref.read(equipmentWebLinkLaunchProvider))`.

Correction dialog per spec: field dropdown (model, maker, type, each `catalogueAttributeDefs` key, three link kinds, Something else), current value read-only, suggested required (unit suffix for measurable keys in the diver's units), source, note, a preview of the public text, Open. New-model dialog: maker, model, type (required), ticked spec lines from `newModelSpecLines`, source, note, preview, Open.

- [ ] **Step 1: Write failing tests**: Open stays enabled and refuses an empty suggested value with an inline error; the launched URI for a correction carries `field=Lumens (lumens)`; new model from an item lists only catalogue keys and an unticked line is absent from the URI; the item menu shows the entry only for an unlinked item with brand and model; the list menu entry pushes `/equipment/catalogue`; the manufacturer card's new row pushes the record location.
- [ ] **Step 2 to 4:** run, implement, run.
- [ ] **Step 5: Commit** `feat(equipment): suggest catalogue corrections and missing models`.

### Task 10: Translations, program checks and the catalogue repository

**Files:**
- Modify: the 11 locale ARBs; `docs/design/specs/2026-12-05-equipment-catalogue-browser-design.md` only if a decision moved
- External: a branch and pull request in `submersion-app/equipment-catalogue` adding `.github/ISSUE_TEMPLATE/catalogue-correction.yml`, `new-model.yml`, `config.yml` (`blank_issues_enabled: true`), README "Suggesting a change"; labels `correction` and `new-model` via `gh label create --repo submersion-app/equipment-catalogue`

- [ ] **Step 1:** Insert every new `app_en.arb` key into each locale ARB by anchor line with a real translation; `json.loads` each file; `git diff --numstat -- lib/l10n/arb` shows the same added count per file and 0 removed.
- [ ] **Step 2:** `flutter gen-l10n`; `grep -A1 "get equipment_catalogueBrowser_title" lib/l10n/arb/app_localizations_de.dart` shows German.
- [ ] **Step 3:** Write the two forms with the field ids of Task 3 exactly; open the catalogue repository PR (no AI attribution), labels created; merge order noted in both PR bodies.
- [ ] **Step 4:** `dart format .`, `flutter analyze` clean, every test file touched in Tasks 1 to 9 run by path.
- [ ] **Step 5: Commit** `feat(equipment): translate the catalogue browser`.
