# Insights map step 2 (more measures and categories) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans (inline, chosen by the build-feature workflow) to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add Species seen, Money spent, Spent per dive, First visit, Last visit, the 12-month comparison, Gear used, Tide state, Tag, Custom field and Training course as Size by and Color by choices on the Insights map's Sites layer (issue #5896).

**Architecture:** The site values gain new fields that combine across merged bubbles. First and last visit come from step 1's aggregate query; species, money, gear and the 12-month counts come from on-demand providers that a new `siteMapSitesProvider` merges into the aggregates only while a choice needs them. Categories extend step 1's per-site key counts. Money is split in a pure domain function from the Dive spending report's existing sources.

**Tech Stack:** Flutter, Riverpod 3 (legacy `StateProvider`), Drift `customSelect`, flutter_map.

**Spec:** `docs/design/specs/2026-12-18-insights-map-measures-design.md` (step 1: `docs/design/specs/2026-12-18-insights-map-design.md`).

## Global Constraints

- Every new choice follows the Insights filter (`insightsFilterProvider`) and the diver (`currentDiverIdProvider`), like step 1's providers: tick on `watchInsightsChanges`, `retainFor` five minutes, `awaitInsightsFilterCaches`. `watchInsightsChanges` does not watch the tables step 2 adds, so each new read also ticks on what it reads: money on `DiveSpendingRepository.watchChanges()` (trip costs, fills, dives, trips), and the tag, tide, custom field and course reads (categories and pickers) on `watchSiteMapMeasureChanges()` (Task 6).
- Each query stays one row per site, or per site and key.
- Amounts never add across currencies; a null currency is the diver's default (`defaultCurrencyProvider`).
- Money reads the view filter only (`_viewFilterOnly`), never `DiveStatsScope`; planned and draft dives land nothing. Everything else reads `_diveFilter` (the statistics scope), as step 1 does.
- The 12-month comparison reads the filter with `clearStartDate: true, clearEndDate: true`.
- Dive times are wall-clock-as-UTC epoch ms; "now" is built the same way: `DateTime.utc(n.year, n.month, n.day, n.hour, n.minute, n.second)` from `DateTime.now()`.
- Colours from `MapDataColors`, spacing from `Spacing`, type from the theme; no literals (docs/developer/ui-conventions.md).
- All strings in all 12 ARB files (ar, de, en, es, fr, he, hu, it, ja, nl, pt, zh), then `flutter gen-l10n`.
- No em-dashes anywhere. Files under 800 lines. Paths via `p.join` in tests. Tests restore any global state.
- Run only the test files a task names, by path.

## Review Focus

1. A filter that keeps none of a trip's dives: that trip's money must land nowhere, and other trips' shares must not change. (Task 3 test `filter does not inflate shares`.)
2. Money in two currencies where the default currency has none: the currency row must default to the largest, and the legend title must name it. (Task 7 test `currency defaults to the largest when the default has none`.)
3. A picked gear item, field key or currency that leaves scope after a filter change: the choice must fall back to the first present one, not show an empty map. (Task 7 test `a vanished choice falls back to the first present`.)
4. A merged bubble over sites where one has species and one has none, or one has 12-month counts and one has none: the merged value must be the union or sum, never null because one part was empty. (Task 1 test `combine treats empty extras as zero`.)
5. A log with no tags, courses, tide records, custom fields or gear at all: the choice must show disabled with its reason (pickers) or every bubble grey with the choice's own no-value words (categories). (Task 9 test `empty pickers show the choice disabled with a reason`; Task 8 test `no-value labels speak in the choice's words`.)

---

### Task 1: Options and site values

**Files:**
- Modify: `lib/features/insights/domain/map/site_map_options.dart`
- Modify: `lib/features/insights/domain/map/site_map_values.dart`
- Test: `test/features/insights/domain/map/site_map_values_test.dart`

**Interfaces:**
- Produces:
  - `SiteMapSizeBy` gains `species`, `money` (after `time`, before `same`).
  - `SiteMapMeasure` gains `species`, `spentPerDive`, `firstVisit`, `lastVisit`, `yearChange`, `gearShare` (in that order, after `rating`).
  - `SiteMapCategory` gains `tide`, `tag`, `customField`, `course` (in that order, after `visibility`).
  - `SiteMapValues` gains named fields `DateTime? firstDive`, `DateTime? lastDive`, `Set<String> speciesIds = const {}`, `SumCount money = SumCount.zero` (sum = amount, count = dives with money behind them), `int? gearDives`, `int? recentDives`, `int? priorDives`; `copyWith` and `props` carry them; `combine` takes min/max of the dates, the union of species, adds money and adds the three ints where any part has a value (a part's null counts as 0; all null stays null).
  - `measure(m)`: `species` = `speciesIds.length` or null when empty; `spentPerDive` = `money.mean`; `firstVisit` / `lastVisit` = the date's `millisecondsSinceEpoch` as a double, or null; `yearChange` = `recentDives - priorDives`, null when both are null or both 0; `gearShare` = `100 * gearDives / diveCount`, null when `gearDives` is null or `diveCount` is 0.
  - `size(s)`: `species` = `speciesIds.length`, `money` = `money.sum`.

- [ ] **Step 1: Write the failing tests** in `site_map_values_test.dart`:
  - `measure reads the new values`: values with `speciesIds {a,b,c}`, `money SumCount(300, 2)`, `firstDive 2014-03-01`, `lastDive 2025-06-01`, `recentDives 5, priorDives 2`, `gearDives 3, diveCount 4` give 3, 150, the two dates' ms, 3, 75.
  - `measure is null without the new values`: default values give null for all six new measures; `recentDives 0, priorDives 0` gives null for `yearChange`.
  - `combine treats empty extras as zero`: parts `(species {a}, recent 2, prior null)` and `(species {}, recent null, prior 1)` combine to species `{a}`, recent 2, prior 1, so `yearChange` is 1.
  - `combine takes earliest first visit, latest last visit, union of species, summed money`.
  - `size reads species and money`.
- [ ] **Step 2: Run** `flutter test test/features/insights/domain/map/site_map_values_test.dart`. Expected: compile failure on the missing enum values and fields.
- [ ] **Step 3: Implement** the enum values and `SiteMapValues` changes above. Every exhaustive `switch` over the three enums elsewhere in `lib/` must still compile: add the new cases to `site_map_labels.dart` returning placeholder strings from the enum `name` for now (Task 8 replaces them) and to `siteMapKeyColor` (categorical by rank).
- [ ] **Step 4: Run** the test file. Expected: all pass. Run `flutter analyze lib/features/insights`. Expected: no issues.
- [ ] **Step 5: Commit** `feat(insights): site map values for step 2 measures`.

### Task 2: Two-sided classes and the diverging ramp

**Files:**
- Modify: `lib/features/insights/domain/map/site_map_scales.dart`
- Modify: `lib/core/theme/map_data_colors.dart`
- Test: `test/features/insights/domain/map/site_map_scales_test.dart`, `test/core/theme/map_data_colors_test.dart`

**Interfaces:**
- Produces:
  - `int divergingSplit(Iterable<double> values)`: the median of the absolute non-zero values rounded up, at least 2; 2 when there are none.
  - `int divergingClass(double value, int split)`: 0 for `value <= -split`, 1 for `-split < value < 0`, 2 for 0, 3 for `0 < value < split`, 4 for `value >= split`.
  - `MapDataColors.diverging`: five colours, fewer-strong to more-strong, index 2 a neutral grey distinct from `noData`. Builder picks the hues within the spec's rules (no water blues, lightness readable without hue).

- [ ] **Step 1: Write the failing tests**: `divergingSplit([1, -3, 4, 0, -6])` is 4; `divergingSplit([])` is 2; `divergingSplit([1, -1])` is 2; `divergingClass` over `-5, -1, 0, 1, 5` with split 4 gives `0, 1, 2, 3, 4`. In `map_data_colors_test.dart`: `diverging has five colours, its ends darker than its middle` (relative luminance of index 0 and 4 below index 2), `diverging middle differs from noData`.
- [ ] **Step 2: Run** both files. Expected: FAIL, undefined names.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** both files. Expected: PASS.
- [ ] **Step 5: Commit** `feat(insights): two-sided classes for the map's 12-month comparison`.

### Task 3: Money split across a trip's dives

**Files:**
- Create: `lib/features/insights/domain/map/site_map_money.dart`
- Test: `test/features/insights/domain/map/site_map_money_test.dart`

**Interfaces:**
- Consumes: `SpendingSource` (`lib/features/insights/domain/dive_spending.dart`), `SumCount`.
- Produces:
  - `typedef SiteMapDive = ({String diveId, String siteId, String? tripId});`
  - `Map<String, Map<String, SumCount>> siteMoneyByCurrency({required List<SpendingSource> sources, required Map<String, int> loggedDivesByTrip, required Map<String, String> parentOfTrip, required List<SiteMapDive> dives, required String defaultCurrency})`: currency to siteId to (amount, dives with money).
  - `List<String> currenciesByTotal(Map<String, Map<String, SumCount>> byCurrency)`: currencies with any money, largest total first, ties by code.

- [ ] **Step 1: Write the failing tests:**
  - `a dive's own cost lands at its site`.
  - `trip money splits evenly over the trip's logged dives`: trip T with 4 logged dives and a 400 line; 3 of its dives in `dives` (one off the map) land 100 each, the site total is 300 over 3 dives.
  - `filter does not inflate shares`: same trip, only 1 dive in `dives`: it carries 100, not 400.
  - `a side trip's dive takes shares of its own and its parent's money`: parent P (count 4, includes side trip S's dives) with 400, S (count 2) with 50: a dive on S carries 100 + 25.
  - `a trip with no logged dives lands nothing`.
  - `currencies stay apart and a null currency is the default`: EUR and null(USD default) sources give two keys, `USD` and `EUR`.
  - `currenciesByTotal orders largest first`.
- [ ] **Step 2: Run** `flutter test test/features/insights/domain/map/site_map_money_test.dart`. Expected: FAIL, file missing.
- [ ] **Step 3: Implement.** A source with `diveId` adds to that dive if it is in `dives`. A source with `tripId` and no `diveId` divides by `loggedDivesByTrip[tripId]` (skip when 0 or missing) and adds the share to each dive in `dives` whose `tripId` is that trip or whose trip's `parentOfTrip` entry is that trip. A source with neither is skipped. A dive counts toward the site's `count` when it carries more than 0 in that currency.
- [ ] **Step 4: Run** the file. Expected: PASS.
- [ ] **Step 5: Commit** `feat(insights): split trip money across its dives for the map`.

### Task 4: Repository reads for dates, species and the 12-month comparison

**Files:**
- Modify: `lib/features/insights/data/repositories/insights_repository_map.dart` (aggregate gains `first_dive`, `last_dive`)
- Create: `lib/features/insights/data/repositories/insights_repository_map_measures.dart` (a `part of 'insights_repository.dart'`, extension `InsightsRepositoryMapMeasures`)
- Modify: `lib/features/insights/data/repositories/insights_repository.dart` (one `part` line)
- Test: `test/features/insights/data/repositories/insights_repository_map_test.dart`, Create `test/features/insights/data/repositories/insights_repository_map_measures_test.dart` (seed with `map_test_seed.dart` helpers, extending them where needed)

**Interfaces:**
- Produces:
  - `SiteMapAggregate.values.firstDive` / `lastDive` filled (UTC from epoch ms, as the journey query reads `t`).
  - `Future<Map<String, Set<String>>> getSiteMapSpecies({String? diverId, DiveFilterState filter = const DiveFilterState()})`: on-map sites, `_diveFilter`, distinct `sightings.species_id`.
  - `Future<Map<String, ({int recent, int prior})>> getSiteMapYearChange({required DateTime now, String? diverId, DiveFilterState filter = const DiveFilterState()})`: `_diveFilter` over `filter.copyWith(clearStartDate: true, clearEndDate: true)`; recent is `oneYearBefore < t <= now`, prior is `twoYearsBefore < t <= oneYearBefore`, where `oneYearBefore = DateTime.utc(now.year - 1, now.month, now.day, now.hour, now.minute, now.second)` and likewise for two years. Sites with neither are left out.

- [ ] **Step 1: Write the failing tests:**
  - `aggregates carry first and last dive dates`.
  - `species are distinct per site and follow the filter` (a sighting on an excluded dive does not count).
  - `year change counts the last 12 months and the 12 before` with `now = 2026-12-18 12:00Z`: dives on 2026-06-01 (recent), 2025-12-19 (recent), 2025-12-17 (prior), 2024-12-19 (prior), 2024-12-17 (neither).
  - `year change ignores the filter's date range but keeps its other parts`: a filter with `startDate 2026-01-01` and a `siteIds` narrowing still counts the 2025 dives, only for the kept site.
- [ ] **Step 2: Run** the two files. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** the two files and `insights_repository_map_categories_test.dart`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(insights): map reads for visits, species and the 12-month comparison`.

### Task 5: Repository reads for gear, custom field keys and money dives

**Files:**
- Modify: `lib/features/insights/data/repositories/insights_repository_map_measures.dart`
- Test: `test/features/insights/data/repositories/insights_repository_map_measures_test.dart`

**Interfaces:**
- Produces:
  - `Future<Map<String, int>> getSiteMapGearDives({required String equipmentId, String? diverId, DiveFilterState filter = const DiveFilterState()})`: siteId to dives in scope with a `dive_equipment` row for the item.
  - `Future<List<({String id, String name, int dives})>> getSiteMapGearItems({String? diverId, DiveFilterState filter = const DiveFilterState()})`: items on any on-map dive in scope, most dives first, ties by name. Builder's call on assembly parts (spec).
  - `Future<List<({String key, int dives})>> getSiteMapCustomFieldKeys({String? diverId, DiveFilterState filter = const DiveFilterState()})`: keys with a non-blank trimmed value, most dives first, ties by key.
  - `Future<List<SiteMapDive>> getSiteMapMoneyDives({String? diverId, DiveFilterState filter = const DiveFilterState()})`: on-map dives under `_viewFilterOnly`, `is_planned = 0 AND is_draft = 0`, with `trip_id`.

- [ ] **Step 1: Write the failing tests:** `gear dives count dives that used the item`, `gear items rank by dives`, `custom field keys skip blank values`, `money dives keep excluded dives and drop planned and draft ones`.
- [ ] **Step 2: Run** the file. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** the file. Expected: PASS.
- [ ] **Step 5: Commit** `feat(insights): map reads for gear, custom fields and money`.

### Task 6: Four new categories

**Files:**
- Modify: `lib/features/insights/data/repositories/insights_repository_map.dart` (`getSiteMapCategoryCounts` gains `String? customFieldKey`; `_siteMapCategoryQuery` gains four cases)
- Test: `test/features/insights/data/repositories/insights_repository_map_categories_test.dart`

**Interfaces:**
- Produces `Stream<void> watchSiteMapMeasureChanges()` in `insights_repository_map_measures.dart`: table updates on `dive_tags`, `tags`, `tide_records`, `dive_custom_fields` and `courses`, debounced like `watchInsightsChanges`. `siteMapCategoryCountsProvider` also ticks on it.
- Produces keys: tide = `tide_records.tide_state` (no record: `kSiteMapNoValueKey`); tag = tag **name** per `dive_tags` row, a dive with none once under no value (the dive type pattern: typed UNION ALL untyped); custom field = `TRIM(field_value)` of the row with `field_key = customFieldKey`, blank or missing is no value, and a null `customFieldKey` makes every dive no value; course = course **name** via `dives.course_id`, none is no value. Keyed by name so same-named tags and courses read as one.

- [ ] **Step 1: Write the failing tests:** one per category with a site holding a dive of each shape, asserting the per-site key map (for tag: a dive with two tags counts under both); `the measure change stream fires on a tag, tide, custom field or course change`.
- [ ] **Step 2: Run** the file. Expected: FAIL on the missing enum cases' SQL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** the file. Expected: PASS.
- [ ] **Step 5: Commit** `feat(insights): tide, tag, custom field and course categories on the map`.

### Task 7: Providers and the enriched sites

**Files:**
- Modify: `lib/features/insights/presentation/providers/insights_map_providers.dart` (choice state only)
- Create: `lib/features/insights/presentation/providers/site_map_measure_providers.dart`
- Modify: `lib/features/insights/presentation/map/layers/site_map_paint.dart`, `layers/sites_layer.dart` (watch `siteMapSitesProvider` instead of `siteMapAggregatesProvider`)
- Modify: `lib/features/insights/presentation/pages/insights_map_page.dart` (the selected site, which the page hands to `SiteMapCard`, is looked up in `siteMapSitesProvider`, so the card shows the enriched values; framing and fit-all keep reading `siteMapAggregatesProvider`)
- Test: Create `test/features/insights/presentation/providers/site_map_measure_providers_test.dart`

**Interfaces:**
- Consumes: Tasks 1, 3, 4, 5; `diveSpendingRepositoryProvider`, `defaultCurrencyProvider`.
- Produces:
  - In `insights_map_providers.dart`: `siteMapCurrencyChoiceProvider`, `siteMapGearItemChoiceProvider`, `siteMapCustomFieldKeyChoiceProvider` (all `StateProvider<String?>`, null); `siteMapNowProvider = Provider<DateTime>` (wall-clock-as-UTC now).
  - In `site_map_measure_providers.dart`, each following the Global Constraints' provider pattern:
    - `siteMapSpeciesProvider` (`FutureProvider<Map<String, Set<String>>>`), `siteMapYearChangeProvider`.
    - `siteMapMoneyByCurrencyProvider` (`FutureProvider<Map<String, Map<String, SumCount>>>`; empty when there is no diver); `siteMapCurrenciesProvider` (`FutureProvider<List<String>>`); `siteMapCurrencyProvider` (`FutureProvider<String?>`): the choice if present, else the default currency if present, else the first; null with none.
    - `siteMapGearItemsProvider`, `siteMapGearItemProvider` (effective id: the choice if present, else the first), `siteMapGearDivesProvider`.
    - `siteMapCustomFieldKeysProvider`, `siteMapCustomFieldKeyProvider` (effective key, same rule).
    - `siteMapSitesProvider = Provider<AsyncValue<List<SiteMapAggregate>>>`: the aggregates with only the extras the current Size by and Color by need merged in through `copyWith` (sites missing from an extras map get empty species, `SumCount.zero`, gear 0, recent 0 / prior 0). Keeps the last value while reloading, as `siteMapPaintProvider` does.
  - `siteMapCategoryCountsProvider` passes `siteMapCustomFieldKeyProvider`'s value for `customField`.

- [ ] **Step 1: Write the failing tests** (override the repository reads with fakes):
  - `sites carry only the extras the choices need` (Color by Species: species filled, money zero, no money fetch made).
  - `currency defaults to the largest when the default has none`.
  - `a vanished choice falls back to the first present` (gear choice `x` not in items `[a, b]` gives `a`).
  - `money size and spent per dive read one currency`.
  - `money and categories refresh when their own tables change` (a `trip_costs` insert re-reads money; a `dive_tags` insert re-reads tag counts).
- [ ] **Step 2: Run** the file. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** the file plus `sites_layer_test.dart` and `insights_map_providers_test.dart`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(insights): providers for the map's step 2 measures`.

### Task 8: Strings, labels and formatting

**Files:**
- Modify: the 12 `lib/l10n/arb/app_*.arb` files, then `flutter gen-l10n`
- Modify: `lib/features/insights/presentation/formatters/site_map_labels.dart`
- Test: `test/features/insights/presentation/formatters/site_map_labels_test.dart`

**Interfaces:**
- Produces:
  - Labels: `siteMapSizeByLabel` (Species seen, Money spent), `siteMapMeasureLabel` (Species seen, Spent per dive, First visit, Last visit, Last 12 months vs the 12 before, Gear used), `siteMapCategoryLabel` (Tide, Tag, Custom field, Training course).
  - `class SiteMapFormat { const SiteMapFormat({required this.units, required this.l10n, required this.now, this.currency}); }` and `String formatSiteMapMeasure(SiteMapMeasure m, double value, SiteMapFormat f)` (replaces the `units` parameter at both call sites): species a count, money via `formatMoney(value, f.currency!)`, first visit a month and year, last visit an age ("3 months ago"), year change signed ("+3", "-2"), gear a whole percentage.
  - `String formatSiteMapRange(SiteMapMeasure m, double from, double to, SiteMapFormat f)` for legend rows: first visit as years ("2014–2017", or month spans when the whole range is under two years), last visit as age spans ("Under 1 month", "1–6 months", "2–5 years"), others as step 1's `a–b`.
  - `formatSiteMapSize` handles species and money (needs `SiteMapFormat`; same signature change).
  - `String siteMapNoValueLabel(SiteMapColorBy c, AppLocalizations l10n, {String? currency})`: species "No species logged", spent per dive "No money in {currency}", year change "No dives in either period", tide "No tide recorded", tag "No tags", custom field "Field not set", course "No course dives", otherwise step 1's "No data".
  - `siteMapKeyLabel`: tide via `TideState.localizedName`; tag, course, custom field show the key itself.
  - `siteMapFixedKeyOrder(SiteMapCategory.tide)` = `['rising', 'slackHigh', 'falling', 'slackLow']`; tide colours from the categorical palette by that order.
  - New strings also cover Task 9 and 10 copy: "Field", "Item", "Currency", the three disabled reasons ("No custom fields logged", "No gear logged", "No costs logged"), and "Ignores the date range".
- [ ] **Step 1: Write the failing tests:** each label, each format (pin a `now`), `no-value labels speak in the choice's words`, tide fixed order.
- [ ] **Step 2: Run** the file. Expected: FAIL.
- [ ] **Step 3: Implement**, adding the strings to all 12 ARBs (reuse the step 1 add-strings script approach) and running `flutter gen-l10n`.
- [ ] **Step 4: Run** the file and `test/l10n/arb_parity_test.dart`, `test/l10n/arb_no_duplicate_keys_test.dart`, `test/l10n/untranslated_english_values_test.dart`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(insights): labels and formats for the map's step 2 choices`.

### Task 9: Paint, legend and card

**Files:**
- Modify: `lib/features/insights/presentation/map/layers/site_map_paint.dart` (year change uses `divergingSplit` / `divergingClass` and `MapDataColors.diverging`; `SiteMapPaint` gains `int? split`)
- Modify: `lib/features/insights/presentation/map/layers/sites_legend.dart` (diverging rows "N or more fewer" ... "No change" ... "N or more more"; ranges via `formatSiteMapRange`; no-value row via `siteMapNoValueLabel`; currency in the money title; "Ignores the date range" line when the filter has a start or end date and Color by is year change)
- Modify: `lib/features/insights/presentation/map/site_map_card.dart` (value via the new formatter and no-value label)
- Test: `test/features/insights/presentation/map/sites_layer_test.dart`, `test/features/insights/presentation/pages/insights_map_page_test.dart`

**Interfaces:**
- Consumes: Tasks 1, 2, 7, 8.
- [ ] **Step 1: Write the failing tests:** `year change colours two-sided` (sites at -5, 0, +5 get diverging 0, 2, 4), `the legend lists the two-sided rows`, `the legend notes the ignored date range`, `money legend names the currency`, `the card shows species seen` (pumped through `InsightsMapPage` with a site selected, not the card alone).
- [ ] **Step 2: Run** both files. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** both files. Expected: PASS.
- [ ] **Step 5: Commit** `feat(insights): paint and legend for the map's step 2 choices`.

### Task 10: Sites options

**Files:**
- Modify: `lib/features/insights/presentation/map/layers/sites_options.dart` (split the extra rows into a new `layers/sites_option_rows.dart` if the file passes ~200 lines)
- Test: Create `test/features/insights/presentation/map/sites_options_test.dart`

**Interfaces:**
- Consumes: Tasks 1, 7, 8.
- Produces keys `insights_map_fieldKey`, `insights_map_gearItem`, `insights_map_currency` on the three extra `DropdownButton`s; the extra rows appear only for Custom field, Gear used, and money choices with more than one currency.
- [ ] **Step 1: Write the failing tests:** `the lists hold the new choices` (Size by 5, Color by measures 10, categories 10), `the field row appears for custom field`, `the item row appears for gear used`, `the currency row appears only with two currencies`, `empty pickers show the choice disabled with a reason`.
- [ ] **Step 2: Run** the file. Expected: FAIL.
- [ ] **Step 3: Implement.** A disabled entry is a `DropdownMenuItem(enabled: false)` with the label and its reason in `bodySmall` `onSurfaceVariant` beneath.
- [ ] **Step 4: Run** the file and `insights_map_page_test.dart`. Expected: PASS.
- [ ] **Step 5: Commit** `feat(insights): Sites options for the map's step 2 choices`.

### Task 11: Finish

- [ ] **Step 1:** `dart format .` and `flutter analyze` (whole repo). Expected: no issues.
- [ ] **Step 2:** After screenshots with the scratchpad harness (`zz_shot_5896.dart`, `SHOT=after`): the two menus, the phone panel, plus desktop maps coloured by Species seen, Spent per dive (two currencies, currency row), the 12-month comparison, Tide, and Gear used, light and one dark. Delete the harness and goldens from the tree afterwards.
- [ ] **Step 3:** Commit any format-only changes as `style: format`.
