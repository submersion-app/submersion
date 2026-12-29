# Site Catalogue Browser Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A browser at `/sites/catalogue` for the built-in dive sites, wrecks and reefs, and lakes, which takes over the lake map's entry point, the Import page and the Settings list of every lake, and drops "3D" from every lake map label.

**Architecture:** New read-only browse queries sit beside the existing `SiteCatalogue` in their own interface and class. The browser is one page widget whose level (section, country, region) comes from the address; deeper levels are pushed, a section switch replaces the address in place. The lakes section is built in the lake map feature from pieces #6208 added and is hosted by the browser. Removals (map button, site view link, Import page, lake list page, the grouped Settings list) follow once the browser can replace them.

**Tech Stack:** Flutter, Riverpod, go_router, Drift (local cache database), gen-l10n ARB files (12 locales).

**Spec:** `docs/design/specs/2026-12-27-site-catalogue-browser-design.md` (issue #6219)

## Global Constraints

- Colours, type, spacing and radii come from `docs/developer/ui-conventions.md` (`Spacing`, `Radii`, theme), never from literals. Read it before the first widget.
- Depths are shown in the active diver's unit, through the project's unit formatter.
- No file over 800 lines; aim for 200 to 400.
- Every new user-facing string exists in all 12 ARB files, placed beside a neighbouring key of its feature group. Run `flutter gen-l10n` after every ARB change and commit the generated files.
- No lake map label says "3D" in any language.
- Regions are shown for a country only when it has more than 50 records in the section and at least one record with a region.
- Search result groups are capped at 50.
- Paths in tests are built with `p.join`; a test that replaces process-wide state restores it in `addTearDown`.
- Local test runs name test files by path, one command per changed file. Never a folder, never the suite. Background runs are wrapped in `timeout 900` and log to a `.txt` file in the scratchpad.
- Nothing written to the repository or GitHub names an AI tool. No em-dashes anywhere.
- `dart format .` and `flutter analyze` are clean before every commit.

## Review Focus

Conditions the spec implies that are most likely to bite, each pinned by a test in the task named:

1. **A record with no country, or no region.** It must appear under "Other", be counted there, and be reachable by the address `country=other` / `region=other`. (Task 1 for the reads, Task 4 for the levels.)
2. **A group of thousands** (Florida wrecks: 3,533). The list must build only the rows on screen and stay responsive. (Task 4: 5,000 fake records, assert the built row count is small.)
3. **Long names at 320 px**, and a diver with thousands of sites. No overflow in a record row or a lake row; the "in my sites" lookup is one map built once, not a scan per row. (Tasks 4 and 6: measure the label against its row, not `takeException`.)
4. **The lakes section when lakes cannot be shown**: a build or device without the lake map, the pack still loading, the pack unreachable with and without downloaded lakes. `section=lakes` must never show an empty or broken page. (Task 6.)
5. **An address that names something the catalogue does not hold**: an unknown section, country or region, or one that vanished in a newer catalogue. The level above it is shown. (Task 2 for parsing, Task 4 for the levels.)
6. **A view-only browser and demo mode.** The browser opens in both; nothing in it offers to change the logbook in a view-only browser. (Task 2 for routes, Task 8 for the ways in.)

## File Structure

New, dive sites feature:

| File | Responsibility |
| --- | --- |
| `lib/features/dive_sites/domain/entities/catalogue_browse.dart` | `CatalogueSection`, `CatalogueCountryCount`, `CatalogueRegionCount`, `CatalogueBrowseScope`, `CatalogueBrowseRecord`, `kCatalogueOther` |
| `lib/features/dive_sites/domain/repositories/site_catalogue_browse.dart` | The `SiteCatalogueBrowse` interface |
| `lib/features/dive_sites/data/catalogue/local_site_catalogue_browse.dart` | Its Drift implementation |
| `lib/features/dive_sites/presentation/catalogue_browser/site_catalogue_address.dart` | `SiteCatalogueAddress`: parse and build the browser's address |
| `.../catalogue_browser/site_catalogue_browser_routes.dart` | The browser's routes and the two redirects |
| `.../catalogue_browser/site_catalogue_browser_providers.dart` | Providers for counts, countries, regions, records, search, owned records |
| `.../catalogue_browser/site_catalogue_browser_page.dart` | Scaffold, title per level, wide layout with the record pane |
| `.../catalogue_browser/catalogue_browser_top_level.dart` | Search field, section chips, country list |
| `.../catalogue_browser/catalogue_browser_levels.dart` | Regions of a country; records of a country or region |
| `.../catalogue_browser/catalogue_browser_record_row.dart` | One record row |
| `.../catalogue_browser/catalogue_browser_search_results.dart` | Results grouped by section |
| `test/helpers/fake_site_catalogue_browse.dart` | In-memory fake with the real rules |

New, lake map feature:

| File | Responsibility |
| --- | --- |
| `lib/features/lake_map/presentation/providers/lake_browse_providers.dart` | Diver's sites per lake; offline summary per country |
| `lib/features/lake_map/presentation/widgets/lake_catalogue_section.dart` | Lake countries, a country's lakes, lake search results, the section's loading and error states |

Deleted: `site_import_page.dart`, `catalogue_import_site_card.dart`, `site_catalogue_search_providers.dart` (after its adoption helper moves, if anything still needs it), `lake_list_page.dart`, `lake_list_folds_provider.dart`, `lake_map_button.dart`, `lake_offline_country_list.dart`, and the tests of each.

---

### Task 0: Before screenshots

No code changes. Shots are throwaway widget goldens (the standing route for PR screenshots; never a dev build, never an integration test).

**Files:**
- Create (uncommitted, deleted before the first push): `test/_pr_shots/before_test.dart`

- [ ] **Step 1:** Write a golden test that pumps, with real fonts loaded through `FontLoader` (Roboto and MaterialIcons from the SDK's `bin/cache/artifacts/material_fonts`), at devicePixelRatio 2, light theme:
  - the Import page with a search run (phone 390 wide, desktop 1280 wide);
  - the "Lakes in 3D" list with one country open (phone);
  - the Offline maps lake section (phone, desktop);
  - the sites map control card with the lake button (`SiteMapContent`'s card, desktop) and the phone map page's corner controls;
  - the site terrain dock with the lake map link;
  - the sites list menu showing "Import".
- [ ] **Step 2:** Run `flutter test --update-goldens test/_pr_shots/before_test.dart`; copy the PNGs to the scratchpad as `NN-<screen>-before[-phone].png`. Open each and confirm it shows the screen, not a blank or tofu text.

### Task 1: Catalogue browse reads

**Files:**
- Create: `lib/features/dive_sites/domain/entities/catalogue_browse.dart`, `lib/features/dive_sites/domain/repositories/site_catalogue_browse.dart`, `lib/features/dive_sites/data/catalogue/local_site_catalogue_browse.dart`, `test/helpers/fake_site_catalogue_browse.dart`
- Modify: `lib/features/dive_sites/domain/repositories/site_catalogue.dart` and `local_site_catalogue.dart` (`search` gains `CatalogueKind? kind`), `test/helpers/fake_site_catalogue.dart`, `lib/features/dive_sites/presentation/providers/site_catalogue_providers.dart`
- Test: `test/features/dive_sites/data/catalogue/local_site_catalogue_browse_test.dart`, `test/features/dive_sites/data/catalogue/local_site_catalogue_test.dart` (one added group for `kind`)

**Interfaces (produced):**

```dart
const kCatalogueOther = 'other';

enum CatalogueSection { sites, wrecks, lakes }   // .kind: site, register, null

class CatalogueCountryCount { final String code; final String? name; final int count; }
    // code is the ISO code upper case, or kCatalogueOther; name is the catalogue's English name
class CatalogueRegionCount { final String? region; final int count; }   // null region = no region
class CatalogueBrowseScope {
  final CatalogueKind kind;
  final String country;          // ISO code or kCatalogueOther
  final String? region;          // a region name, or kCatalogueOther, or null for the whole country
}
class CatalogueBrowseRecord {
  final String id; final String name; final String? place;   // locality, else body of water
  final double? maxDepth; final CatalogueKind kind; final List<String> typeIds;
}

abstract interface class SiteCatalogueBrowse {
  Future<int> count(CatalogueKind kind);
  Future<List<CatalogueCountryCount>> countries(CatalogueKind kind);            // by code
  Future<List<CatalogueRegionCount>> regions(CatalogueKind kind, String country); // named by name, null last
  Future<List<CatalogueBrowseRecord>> records(CatalogueBrowseScope scope, {String words = ''}); // by name
}

final siteCatalogueBrowseProvider = Provider<SiteCatalogueBrowse>(...);
```

`records` reads only the columns a row shows (`selectOnly`), filters `words` in SQL against `searchText` with the same every-word rule and LIKE escaping as `search`, and has no limit: the largest scope today is 3,533 rows. All four reads answer empty when the database is not open or a query fails, as `LocalSiteCatalogue._read` does.

- [ ] **Step 1: Failing tests** against an in-memory `LocalCacheDatabase` seeded with rows that include: two countries, one with regions and records without a region, one record with a null and one with an empty country code, both kinds. Assert: `count` per kind; `countries` gives `('other', count 2)` for the two countryless rows and never mixes kinds; `regions` puts the null-region group last with its count; `records` for `region: 'other'` returns exactly the regionless rows, for a named region only that region, for `region: null` the whole country, all sorted by name ignoring case and accents; `words: 'pin'` narrows to matching names and escapes `%` and `_`; a closed database answers empty. For `search(kind:)`: only that kind returns, and the cap counts that kind alone.
- [ ] **Step 2:** Run the two test files; expect compile failures.
- [ ] **Step 3:** Implement the entities, interface, implementation, fake and provider. Measure `countries` and the largest `records` read against the bundled catalogue in a plain test with a stopwatch print; add an index only if a read passes 50 ms (an index needs a local cache schema rung, which is its own step with its own test).
- [ ] **Step 4:** Run both test files; expect PASS.
- [ ] **Step 5:** Commit `feat(dive-sites): browse reads for the site catalogue`.

### Task 2: The browser's address and routes

**Files:**
- Create: `.../catalogue_browser/site_catalogue_address.dart`, `.../catalogue_browser/site_catalogue_browser_routes.dart`, `.../catalogue_browser/site_catalogue_browser_page.dart` (a titled scaffold only, filled in by later tasks)
- Modify: `lib/core/router/app_router.dart` (sites routes), `lib/core/router/view_only_routes.dart`, `lib/features/demo_mode/presentation/demo_sealed_routes.dart`, `docs/developer/navigation.md`
- Test: `test/features/dive_sites/presentation/catalogue_browser/site_catalogue_address_test.dart`, `test/core/router/site_catalogue_browser_route_test.dart`, `test/core/router/view_only_routes_test.dart`, `test/core/router/catalogue_site_route_test.dart`

**Interfaces (produced):**

```dart
const kSiteCatalogueBrowserPath = '/sites/catalogue';

class SiteCatalogueAddress {
  const SiteCatalogueAddress({this.section = CatalogueSection.sites, this.country, this.region, this.words = ''});
  factory SiteCatalogueAddress.fromUri(Uri uri);   // unknown section -> sites; region without country dropped
  String get location;                             // omits defaults and blanks
  SiteCatalogueAddress get parent;                 // region -> country -> top; top returns itself
  SiteCatalogueAddress copyWith({...});
}

List<RouteBase> siteCatalogueBrowserRoutes();
```

Routes: `catalogue` builds the browser from `SiteCatalogueAddress.fromUri(state.uri)` and keeps `:catalogueId` (name `catalogueSite`) as its child; `import` redirects to the browser carrying `q`; `lakes` redirects to `?section=lakes`; `lakes/:waterId` (name `lakeMap`) becomes a sibling of `lakes`, keeping its own `lakeMapOffered` redirect to `/sites/map`. All stay ahead of `:siteId`.

- [ ] **Step 1: Failing tests.** Address: round trip of every field; `?section=nonsense` gives sites; `?region=Florida` without a country drops the region; `parent` of each level; a blank `q` is omitted from `location`. Routes: `/sites/catalogue?section=wrecks&country=US` builds the page with that address; `/sites/catalogue/osm_node_1` still builds `CatalogueSitePage`; `/sites/import?q=blue hole` lands on `/sites/catalogue?q=blue+hole`; `/sites/lakes` lands on the lakes section; `/sites/lakes/ch-rotsee` still builds the lake map page and is not redirected to the browser. View-only: `/sites/catalogue` and `/sites/import` are open, not sealed; demo: `/sites/import` is not sealed.
- [ ] **Step 2:** Run each test file; expect failures.
- [ ] **Step 3:** Implement; update the route table in `docs/developer/navigation.md`.
- [ ] **Step 4:** Run each test file; expect PASS.
- [ ] **Step 5:** Commit `feat(dive-sites): address and routes for the site catalogue browser`.

### Task 3: Top level, sections and countries

**Files:**
- Create: `.../catalogue_browser/site_catalogue_browser_providers.dart`, `.../catalogue_browser/catalogue_browser_top_level.dart`
- Modify: `.../catalogue_browser/site_catalogue_browser_page.dart`, `lib/l10n/arb/app_en.arb` (first `siteCatalogue_` strings)
- Test: `test/features/dive_sites/presentation/catalogue_browser/catalogue_browser_top_level_test.dart`

**Interfaces (produced):**

```dart
final catalogueSectionCountProvider = FutureProvider.autoDispose.family<int, CatalogueKind>(...);
final catalogueCountriesProvider = FutureProvider.autoDispose.family<List<CatalogueCountryCount>, CatalogueKind>(...);
String catalogueCountryLabel(BuildContext context, CatalogueCountryCount country);
    // localized through lakeCountryName; "Other" for kCatalogueOther
```

Behaviour: title "Site catalogue"; a search field; three chips with counts, "Lakes" only when `lakeMapUsableProvider` is true (its count arrives in Task 6; until the pack is known the chip shows no number); a chip switch calls `context.replace(address.copyWith(section: ...).location)` with country and region cleared, so the page is updated in place. Countries are sorted by their shown name, "Other" last, each with its count and a chevron; a tap pushes the country's address. While `siteCatalogueImportingProvider` is true and the list is empty the body is a progress indicator with the catalogue's existing loading wording. The providers also watch the import so the list fills when it lands.

English strings: `siteCatalogue_title` "Site catalogue", `siteCatalogue_searchHint` "Search the catalogue", `siteCatalogue_section_sites` "Dive sites", `siteCatalogue_section_wrecks` "Wrecks and reefs", `siteCatalogue_section_lakes` "Lakes", `siteCatalogue_sectionCount` "{label} · {count}", `siteCatalogue_other` "Other".

- [ ] **Step 1: Failing widget tests** with `FakeSiteCatalogueBrowse`: three chips when the lake map is usable and two when it is not; the selected chip follows the address; countries appear by shown name with counts and "Other" last; a country with one record and one with 7,202 both render their counts; tapping a country pushes `?section=wrecks&country=US`; tapping "Lakes" replaces the address without pushing (the back stack length is unchanged); an importing catalogue shows the progress state, then the list once the fake fills.
- [ ] **Step 2:** Run the test file; expect failures.
- [ ] **Step 3:** Implement. Run `flutter gen-l10n`.
- [ ] **Step 4:** Run the test file; expect PASS.
- [ ] **Step 5:** Commit `feat(dive-sites): sections and countries in the site catalogue browser`.

### Task 4: Country and record levels

**Files:**
- Create: `.../catalogue_browser/catalogue_browser_levels.dart`, `.../catalogue_browser/catalogue_browser_record_row.dart`
- Modify: `.../site_catalogue_browser_providers.dart`, `.../site_catalogue_browser_page.dart`, `app_en.arb`
- Test: `test/features/dive_sites/presentation/catalogue_browser/catalogue_browser_levels_test.dart`, `.../catalogue_browser_record_row_test.dart`

**Interfaces (produced):**

```dart
const kCatalogueRegionThreshold = 50;
bool catalogueShowsRegions(int countryCount, List<CatalogueRegionCount> regions);
    // more than the threshold AND at least one named region

final catalogueRegionsProvider = FutureProvider.autoDispose.family<List<CatalogueRegionCount>, ({CatalogueKind kind, String country})>(...);
final catalogueRecordsProvider = FutureProvider.autoDispose.family<List<CatalogueBrowseRecord>, ({CatalogueBrowseScope scope, String words})>(...);
final catalogueOwnedRecordsProvider = Provider.autoDispose<Map<String, String>>(...);
    // catalogue id -> the diver's site id, from linkedCatalogueIds' rule, built once per change of the diver's sites
```

Behaviour: the country level titles itself with the country, shows a line "{section} · {count}", and lists regions by name with "Other" last, each pushing its address. When `catalogueShowsRegions` is false the country's address shows its records instead. The record level titles itself with the region (or country), has a field that narrows the list ("Search in {place}", debounced, kept in widget state) and a `ListView.builder` over the records. A row shows the kind glyph, the name on one ellipsized line, a second line of place and maximum depth in the diver's unit (either part left out when unknown), and an "In my sites" mark for an owned record. A tap opens `/sites/<siteId>` for an owned record and the record page otherwise. An address whose country or region the catalogue does not hold shows its `parent` level (replace, not push).

English strings: `siteCatalogue_levelCount` "{section} · {count}", `siteCatalogue_searchIn` "Search in {place}", `siteCatalogue_inMySites` "In my sites", `siteCatalogue_noMatch` "Nothing here matches \"{words}\".".

- [ ] **Step 1: Failing tests.** `catalogueShowsRegions`: 50 records gives false, 51 with a named region true, 5,000 with only regionless records false. Levels: a 51-record country lists regions and "Other"; a 50-record country lists records; `country=other` lists the countryless records; `region=other` lists the regionless ones; an unknown country lands on the top level and an unknown region on the country; with 5,000 records fewer than 40 rows are built (`find.byType(CatalogueBrowserRecordRow, skipOffstage: false)`); typing "pin" narrows after the debounce and an unmatched word shows the no-match line. Row: depth renders in feet for an imperial diver and metres for a metric one; no depth and no place leaves the second line out; at 320 px a 120-character name does not make the title wider than its row; an owned record shows the mark and opens the diver's site, an unowned one opens `/sites/catalogue/<id>`.
- [ ] **Step 2:** Run both test files; expect failures.
- [ ] **Step 3:** Implement. Run `flutter gen-l10n`.
- [ ] **Step 4:** Run both test files; expect PASS.
- [ ] **Step 5:** Commit `feat(dive-sites): browse the site catalogue by country and region`.

### Task 5: Search across the sections

**Files:**
- Create: `.../catalogue_browser/catalogue_browser_search_results.dart`
- Modify: `.../site_catalogue_browser_providers.dart`, `.../catalogue_browser_top_level.dart`, `app_en.arb`
- Test: `test/features/dive_sites/presentation/catalogue_browser/catalogue_browser_search_test.dart`

**Interfaces (produced):**

```dart
const kCatalogueSearchGroupCap = 50;
final catalogueSearchProvider = FutureProvider.autoDispose.family<
    ({List<CatalogueSite> sites, bool sitesCut, List<CatalogueSite> wrecks, bool wrecksCut}), String>(...);
    // reads cap + 1 of each kind through SiteCatalogue.search(kind:) to learn whether it was cut
```

Behaviour: the top-level field opens with the address's `q` and runs it; with words present the country list gives way to results grouped under section headings with their counts, dive sites, then wrecks and reefs, then lakes (the lake group is a slot filled in Task 6). A cut group ends with the existing "showing the first {count}" wording. Rows are the Task 4 row, built from a `CatalogueSite`. Clearing the field brings the countries back. Nothing found in any group shows the Task 4 no-match line.

English strings: `siteCatalogue_resultsHeading` "{section} ({count})", `siteCatalogue_resultsCut` "Showing the first {count}. Search for something more specific to see the rest.".

- [ ] **Step 1: Failing tests:** `?q=blue hole` opens with the field filled and both groups shown; 60 matching sites show 50 rows and the cut line, 50 show none; a kind with no match shows no heading; clearing the field restores the countries; a search that finds nothing shows the no-match line with the words.
- [ ] **Step 2:** Run the test file; expect failures.
- [ ] **Step 3:** Implement. Run `flutter gen-l10n`.
- [ ] **Step 4:** Run the test file; expect PASS.
- [ ] **Step 5:** Commit `feat(dive-sites): search the whole site catalogue from the browser`.

### Task 6: The lakes section

**Files:**
- Create: `lib/features/lake_map/presentation/providers/lake_browse_providers.dart`, `lib/features/lake_map/presentation/widgets/lake_catalogue_section.dart`
- Modify: `lib/features/lake_map/presentation/widgets/lake_offline_tile.dart`, `.../catalogue_browser/site_catalogue_browser_page.dart`, `.../catalogue_browser_top_level.dart`, `.../catalogue_browser_search_results.dart`, `app_en.arb`
- Test: `test/features/lake_map/presentation/lake_browse_providers_test.dart`, `test/features/lake_map/presentation/lake_catalogue_section_test.dart`, `test/features/lake_map/presentation/lake_offline_section_test.dart` (the tile's new parameters)

**Interfaces (produced):**

```dart
// lake_offline_tile.dart
const LakeOfflineTile({super.key, required this.water, this.onTap, this.note, this.indent = Spacing.s32});
    // note: a line shown before the size or state; onTap: the row's own tap

// lake_browse_providers.dart
final lakeSiteCountsProvider = FutureProvider.autoDispose<Map<String, int>>(...);
    // water id -> how many of the diver's located sites lie in it, one pass through LakeLocator.waterAt
typedef LakeCountryOffline = ({int offline, int unfinished});
final lakeCountryOfflineProvider = Provider.autoDispose.family<LakeCountryOffline, String>(...);   // by country code

// lake_catalogue_section.dart
class LakeCatalogueCountries extends ConsumerWidget { const LakeCatalogueCountries({required this.onCountry}); }
class LakeCatalogueLakes extends ConsumerWidget { const LakeCatalogueLakes({required this.country, this.words = ''}); }
class LakeCatalogueResults extends ConsumerWidget { const LakeCatalogueResults({required this.words, required this.cap}); }
final lakeCatalogueCountProvider = Provider.autoDispose<int?>(...);   // null until the pack is known
```

Behaviour: the section reads `lakeScreenManifestProvider` and reuses the lake list page's three states (pending message, retry message, "no lake data"). Countries are `groupLakesByCountry` with `lakeCountryName`, each row showing the lake count and, when any, the offline summary with the existing `lakeMap_offline_savedCount` and `lakeMap_offline_unfinishedCount` strings. A country's lakes are `LakeOfflineTile`s with `onTap` pushing `/sites/lakes/<id>` and `note` "N of your sites" when the count is above zero. Lake search uses `searchLakeGroups`, flattened, capped. In the browser: the chip shows `lakeCatalogueCountProvider`; `section=lakes` renders these widgets; when `lakeMapUsableProvider` is false the address is treated as `section=sites`; the country level for lakes has no regions.

English string: `siteCatalogue_lake_yourSites` "{count, plural, =1{1 of your sites} other{{count} of your sites}}". A country's lakes narrow with the Task 4 field and its `siteCatalogue_searchIn` string.

- [ ] **Step 1: Failing tests.** Counts: a diver with 2,000 located sites yields the right map and `waterAt` is called once per site (count the calls through a recording locator); a site with no location is skipped; no pack gives an empty map. Offline summary: one finished and one stopped lake in a country gives `(offline: 1, unfinished: 1)`. Section: loading shows the pending message, a failed pack the retry, an empty pack "No lake data is available.", offline with two downloaded lakes lists those two; a border lake appears under both its countries; a 60-character lake name at 320 px does not overflow; tapping a lake pushes its map and tapping its download button does not; "N of your sites" shows for 1 and 3 and is absent for 0. Browser: with the lake map unusable `?section=lakes` shows the dive sites countries and no Lakes chip; lake results appear as the third group, capped.
- [ ] **Step 2:** Run each test file; expect failures.
- [ ] **Step 3:** Implement. Run `flutter gen-l10n`.
- [ ] **Step 4:** Run each test file; expect PASS.
- [ ] **Step 5:** Commit `feat(lake-map): lakes in the site catalogue browser`.

### Task 7: Wide layout with the record beside the list

**Files:**
- Modify: `.../catalogue_browser/site_catalogue_browser_page.dart`, `lib/features/dive_sites/presentation/pages/catalogue_site_page.dart`, `app_en.arb`
- Test: `test/features/dive_sites/presentation/catalogue_browser/site_catalogue_browser_wide_test.dart`, `test/features/dive_sites/presentation/pages/catalogue_site_page_add_test.dart` (one added case)

**Interfaces (produced):**

```dart
const CatalogueSitePage({super.key, required this.catalogueId, this.onOwnSite});
    // onOwnSite set: the page is a pane. It calls onOwnSite(siteId) where it would have replaced itself,
    // and its app bar shows no back button.
```

Behaviour: at master-detail width (`ResponsiveBreakpoints.isMasterDetail`) the levels sit in a left pane of the equipment browser's list width and the right side shows the chosen record's page, or the prompt "Choose a site to see its details." with nothing chosen. The chosen id is widget state, cleared when the address changes. A tap on an unowned record selects it; on an owned record it pushes the diver's site. `onOwnSite` from the pane pushes `/sites/<id>` and clears the selection. A lake still opens its map as a full page.

English string: `siteCatalogue_choosePrompt` "Choose a site to see its details.".

- [ ] **Step 1: Failing tests** at 1280 wide: the prompt shows first; tapping a record shows its page in the pane and pushes nothing; tapping another swaps the pane; adding the record from the pane pushes the diver's site and leaves the browser beneath; the pane's app bar has no back button. At 390 wide the same tap pushes the record page. `CatalogueSitePage` without `onOwnSite` behaves as before (the existing add test stays green).
- [ ] **Step 2:** Run both test files; expect failures.
- [ ] **Step 3:** Implement. Run `flutter gen-l10n`.
- [ ] **Step 4:** Run both test files; expect PASS.
- [ ] **Step 5:** Commit `feat(dive-sites): show a catalogue record beside the browser on a wide window`.

### Task 8: Ways in, and what the browser replaces

**Files:**
- Modify: `lib/features/dive_sites/presentation/widgets/site_list_content.dart` (both menus, the empty state), `site_summary_widget.dart`, `search_built_in_sites_row.dart`, `built_in_layers_button.dart`, `lib/features/dive_sites/presentation/pages/site_map_page.dart`, `lib/features/dive_sites/presentation/widgets/site_map_content.dart`, `lib/features/site_scape/presentation/site_terrain_dock.dart`, `site_terrain_pane.dart`, `app_en.arb`
- Delete: `site_import_page.dart`, `catalogue_import_site_card.dart`, `site_catalogue_search_providers.dart`, `lake_list_page.dart`, `lake_map_button.dart`, and their tests. `lake_list_folds_provider.dart` stays until Task 9: the Settings list still reads it.
- Test: `test/features/dive_sites/presentation/widgets/search_built_in_sites_row_test.dart`, `test/features/dive_sites/presentation/pages/site_map_page_test.dart`, `test/features/dive_sites/presentation/widgets/built_in_layers_button_test.dart` (create if absent), `test/features/site_scape/presentation/site_terrain_pane_lake_test.dart`, `test/features/lake_map/presentation/lake_map_widgets_test.dart`, `test/features/dive_sites/presentation/pages/site_list_page_test.dart`

Behaviour:
- Sites list menus: the "Import" entry becomes "Site catalogue" (`Icons.travel_explore`), pushes `/sites/catalogue`, and is no longer in the set of entries hidden from a view-only browser. The empty state's and the summary widget's Import buttons carry the same label and target.
- Search row: `Search the site catalogue for "{text}"`, pushing `/sites/catalogue?q=...`; shown in demo mode and in a view-only browser.
- Built-in layers menu: after the two layer rows, a divider and a `MenuItemButton` "Site catalogue" that closes the menu and pushes the browser.
- Sites map: no lake button in the app bar, the corner controls or the control card; `_lakesOnMap` goes with it. Lake outline taps are untouched.
- Site terrain dock: `onOpenLakeMap` and its button are removed from the dock and the pane.

English strings: `diveSites_list_menu_catalogue`, `diveSites_list_empty_catalogue`, `diveSites_summary_action_catalogue` "Site catalogue"; `diveSites_search_catalogue` "Search the site catalogue for \"{text}\""; `diveSites_map_layers_catalogue` "Site catalogue". The keys they replace are removed in Task 10.

- [ ] **Step 1: Failing tests:** the menu entry is present in a view-only browser and opens the browser; the search row is present in demo mode and opens `?q=`; the layers menu's last row opens the browser and closes the menu; no widget with key `lakeMapButton` at 390 or 1280 wide with the lake map usable; no widget with key `seascapeOpenLakeMap` on a site in a pack lake; a lake outline tap still pushes its map.
- [ ] **Step 2:** Run each test file; expect failures.
- [ ] **Step 3:** Implement and delete. Move anything the deleted search providers file exported that is still used (check `captureRulesAfterCreate` and the adoption path) before deleting it. `flutter analyze` must be clean: it is what finds a leftover import.
- [ ] **Step 4:** Run each test file; expect PASS.
- [ ] **Step 5:** Commit `feat(dive-sites): open the site catalogue browser from the sites list and map`.

### Task 9: Offline maps lists only the lakes on the device

**Files:**
- Modify: `lib/features/lake_map/presentation/widgets/lake_offline_section.dart`, `lib/features/lake_map/application/lake_offline_providers.dart` (only if a "lakes on the device" list is not already derivable), `app_en.arb`
- Delete: `lib/features/lake_map/presentation/widgets/lake_offline_country_list.dart`, `lib/features/lake_map/presentation/providers/lake_list_folds_provider.dart`, their tests
- Test: `test/features/lake_map/presentation/lake_offline_section_test.dart`, `test/features/maps/presentation/pages/offline_maps_page_test.dart`

Behaviour: heading, the "Viewed lake tiles" card and the hint as today; then one `LakeOfflineTile` per lake that has an offline copy (current or outdated), a running download or a stopped one, by name; then a last row "Find lakes to download" (`Icons.add`, chevron) pushing `/sites/catalogue?section=lakes`. With nothing on the device the section is the card, the hint and the last row. The loading, error and no-pack rows stay. A lake that is on the device but no longer in the pack still lists (the provider's offline fallback supplies it).

English string: `lakeMap_offline_find` "Find lakes to download".

- [ ] **Step 1: Failing tests:** nothing downloaded gives no lake rows and the find row; one finished, one stopped, one running and one outdated lake list in name order with their controls and no other lake; 300 downloaded lakes build lazily (a sliver list, fewer than 40 tiles built); the find row pushes the lakes section; no search field and no country header remain.
- [ ] **Step 2:** Run both test files; expect failures.
- [ ] **Step 3:** Implement and delete.
- [ ] **Step 4:** Run both test files; expect PASS.
- [ ] **Step 5:** Commit `feat(lake-map): list only downloaded lakes in offline maps`.

### Task 10: Wording, translations and the user guide

**Files:**
- Modify: all 12 `lib/l10n/arb/app_*.arb`, the generated `app_localizations*.dart`, `lib/features/lake_map/presentation/widgets/lake_outline_layer.dart` only if its string key changes, `docs/user/dive-sites.md`, any other user doc that names the Import page or the lake list (grep `docs/user`)
- Test: the `test/l10n/` guard files that cover new and changed strings, each by path (parity, plural categories, the German and Spanish wording guards, kept-English values)

Changes:
- Values: `lakeMap_title` "Lake map"; `lakeMap_error_unsupported` "This device cannot draw the lake map."; `lakeMap_offline_section` "Lake maps"; `lakeMap_offline_hint` "Download a lake to view it without a connection."; `lakeMap_overlay_open` "Lake map of {lake}". Each locale drops its own rendering of "3D" and keeps its own word order and separators.
- Every `@` description that says "3D lake map" says "lake map".
- Removed keys, in all 12 files: `lakeMap_action_open`, `lakeMap_lakes_title`, `lakeMap_action_openFull`, `lakeMap_lakes_count` if unused, `lakeMap_offline_searchHint`, `lakeMap_offline_noMatch`, every `diveSites_import_*` key with no remaining user, `diveSites_list_menu_import`, `diveSites_list_empty_import`, `diveSites_summary_action_import`, `diveSites_search_builtIn`. Find the unused ones by grepping `lib/` for each key after Tasks 8 and 9, not by guessing.
- Added keys from Tasks 3 to 9 translated into the 11 other locales. The Arabic plural needs `two`, `few` and `many`; the `=1` branch is the CLDR `one` category, so no hardcoded digit in French or Portuguese.
- User guide: the section "3D lake map" becomes "Lake map"; the site catalogue browser gets its own section (what the three sections hold, browsing by country and region, search, adding a site from a record, downloading a lake); the ways in are corrected; the Offline maps paragraph describes the shorter list.

- [ ] **Step 1:** Run this check and note what it lists today (it is the failing state): for every `app_*.arb`, each value whose key starts with `lakeMap_` or `siteCatalogue_` and contains "3D", "3-D", "3d" or the full-width "３Ｄ". It is a one-off check run from the scratchpad, not a committed test: the spec rules a committed guard out, because it could turn main red when an older pull request that adds such a label merges.
- [ ] **Step 2:** Make the ARB changes; run `flutter gen-l10n`; grep the added non-ASCII text in the diff for decoded escapes.
- [ ] **Step 3:** Run the check again; expect it to list nothing. Run each l10n guard file by path; expect PASS.
- [ ] **Step 4:** Rewrite the user guide sections. Run `python3.14 scripts/checks/check_docs_links.py`; expect all "ok".
- [ ] **Step 5:** Commit `feat(lake-map): call it the lake map, and document the site catalogue browser`.

### Task 11: After screenshots and the pull request

- [ ] **Step 1:** `dart format .`; `flutter analyze` (whole repo); every test file created or changed in Tasks 1 to 10, one command each. All clean.
- [ ] **Step 2:** `test/_pr_shots/after_test.dart` (uncommitted): the browser's top level per section, a country's regions, a region's records with an owned record, search results, the lakes of a country with a download running, the wide layout with a record in the pane, the slimmed Offline maps section, the sites map control card and corner controls without the lake button, the site terrain dock without the link, the sites list menu with "Site catalogue". Phone and desktop widths where layout differs. Copy the PNGs to the scratchpad as `NN-<screen>-after[-phone].png`, then delete `test/_pr_shots/`.
- [ ] **Step 3:** Push. Upload before and after shots to the project's current screenshot gist (re-list the gists first; `pngquant` the files; check the clone's `size-pack`), and open the pull request from the template: `Closes #6219`, links to the spec and this plan, the Screenshots section with pinned raw URLs, a note at the top that the switch to `releases/latest` follows once the lake pack's first dated release exists, and the overlap with the open lake pull requests.

### Task 12: Read the lake pack's latest release (held until that release exists)

Start only when `curl -sIL https://github.com/submersion-app/submersion-bathymetry-pack/releases/latest/download/manifest.json` answers 200.

**Files:**
- Modify: `lib/features/lake_map/data/lake_pack_client.dart`, `lib/features/lake_map/domain/entities/lake_pack_manifest.dart`
- Create: `test/fixtures/lake_pack/manifest_v1_sample.json` (the first dated release's manifest cut to a handful of waters covering a border lake, a share-alike source and a water with `bedSurvey`)
- Test: `test/features/lake_map/data/lake_pack_client_test.dart`, `test/features/lake_map/domain/lake_pack_manifest_test.dart`

- [ ] **Step 1: Failing tests:** `kLakePackManifestUrl`'s default is the `releases/latest/download/manifest.json` address; a schema version 1 manifest without `prototype` parses with `prototype == false`; the fixture parses and every water resolves its sources; schema version 2 is still `unsupportedFormat`.
- [ ] **Step 2:** Run both test files; expect failures.
- [ ] **Step 3:** Change the default address and `supportedSchemaVersions` to `{0, 1}`; update the comments that explain the `v0` pin.
- [ ] **Step 4:** Run both test files; expect PASS. Fetch the live address once and confirm it parses with the app's parser in a plain test run locally (not committed).
- [ ] **Step 5:** Commit `feat(lake-map): read the lake pack from its latest release`. If the pull request has already merged, this is a pull request of its own with `Refs #6219`.
