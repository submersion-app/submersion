# Filter by Altitude Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Dives and sites can be filtered by altitude in rules, the query language, both list filter panels and the dive table's Altitude column (#5783).

**Architecture:** A new `FieldDimension.altitude` follows the diver's `AltitudeUnit`. An `altitude` query field on the dive entity (effective altitude, dive's own else its site's) and on the site entity carries rules and advanced filters. `DiveFilterState` and `SiteFilterState` gain `minAltitude` / `maxAltitude` axes that lower to that field, edited by range rows in the Refine panel and the site filter sheet.

**Tech Stack:** Flutter, Riverpod, Drift (SQLite), the app's query registry (`lib/core/query`).

**Spec:** `docs/design/specs/2026-12-19-filter-by-altitude-design.md`

## Global Constraints

- Altitude is stored in metres everywhere; bounds are typed and shown in the diver's `AltitudeUnit`, never the depth unit.
- A dive's altitude is `diveEffectiveAltitudeSql('{r}')` (`lib/features/dive_log/data/sql/multi_cylinder_sac_sql.dart`), the SQL twin of `Dive.effectiveAltitude`.
- Bounds are inclusive (`>=`, `<=`), like depth.
- Every new ARB key goes into all 12 locales (ar, de, en, es, fr, he, hu, it, ja, nl, pt, zh), inserted next to its sibling key in each file's feature group; then `flutter gen-l10n` and `python3.14 scripts/codegen/gen_query_label_lookup.py`.
- No em-dashes or en-dashes as punctuation anywhere, including ARB values.
- Run only the test files this plan names, by path.

## Review Focus

1. A diver with depth in feet and altitude in metres types 800 in the altitude range: it must mean 800 m (Task 3 and Task 4 tests set `depthUnit: feet` with metric altitude).
2. A dive whose own altitude differs from its site's: the dive's own value wins (Task 2 fixture: d2 own 900 m at a 10 m site).
3. A dive with no site and no altitude, or a site with none: excluded by any bound, matched by `altitude:none` (Task 2).
4. Below sea level (Dead Sea dives near -430 m): the range fields accept a negative number (Task 3 and Task 4 tests type `-430`).
5. The dive altitude chip must not read like the depth chip (">800m"): it names Altitude (Task 3 chip label test).

---

### Task 1: Altitude query dimension

**Files:**
- Modify: `lib/core/query/registry/query_field.dart` (enum `FieldDimension`)
- Modify: `lib/core/query/units/unit_prefs.dart`
- Modify: `lib/core/query/syntax/query_parser.dart:731`, `lib/core/query/compiler/query_validator.dart:239`, `lib/features/explore/domain/explore_fields.dart:270`
- Modify: `lib/features/query/presentation/providers/query_unit_prefs_provider.dart`, `lib/features/agent_access/data/diver_context.dart:96`
- Test: `test/core/query/units/unit_prefs_test.dart`, `test/core/query/units/unit_prefs_equality_test.dart`

**Interfaces:**
- Produces: `FieldDimension.altitude`; `UnitPrefs.altitude` (`AltitudeUnit`, constructor default `AltitudeUnit.meters`, part of `==`/`hashCode`); `bool unitFitsDimension(QueryUnit unit, FieldDimension dimension)` in `unit_prefs.dart` (true when `dimensionOfUnit(unit) == dimension`, or when `dimension` is altitude and the unit is `m`/`ft`).

- [ ] **Step 1: Write failing tests** in `unit_prefs_test.dart`, group `altitude dimension (#5783)`:
  - `unitForDimension(FieldDimension.altitude, prefs)` is `QueryUnit.m` for metric altitude and `QueryUnit.ft` for `altitude: AltitudeUnit.feet`, independent of `depth` (depth feet + altitude metres gives `m`).
  - `groundToStorage(2625, null, altitude, feetAltitudePrefs)` is `closeTo(800.1, 0.01)`; `groundToStorage(800, QueryUnit.m, altitude, feetAltitudePrefs) == 800`.
  - `storageToDisplay(800, null, altitude, feetAltitudePrefs).$1` is `closeTo(2624.67, 0.01)`.
  - `displaySuffix(FieldDimension.altitude, feetAltitudePrefs) == 'ft'`.
  - `unitFitsDimension(QueryUnit.ft, FieldDimension.altitude)` true; `unitFitsDimension(QueryUnit.c, FieldDimension.altitude)` false; `unitFitsDimension(QueryUnit.m, FieldDimension.depth)` true.
  - In `unit_prefs_equality_test.dart`: two prefs differing only in `altitude` are not equal.
- [ ] **Step 2:** `flutter test test/core/query/units/unit_prefs_test.dart test/core/query/units/unit_prefs_equality_test.dart`; expect compile failure (no `altitude`).
- [ ] **Step 3: Implement.** Add `altitude` to `FieldDimension` after `depth`. In `unit_prefs.dart`: the `altitude` field, each switch's altitude case (`AltitudeUnit.convert`), `_displayDecimals` altitude `=> 0` (the app shows altitude whole), and `unitFitsDimension`. Replace the three `dimensionOfUnit(x) != / == dimension` comparisons with `unitFitsDimension`. Pass `altitude: settings.altitudeUnit` in both `UnitPrefs` builders. Fix any other exhaustive switch `flutter analyze` reports.
- [ ] **Step 4:** Re-run the two files; expect PASS. `flutter analyze` clean.
- [ ] **Step 5: Commit** `feat(query): an altitude unit dimension that follows the altitude setting`.

### Task 2: `altitude` query field on dives and sites

**Files:**
- Create: `lib/features/dive_log/query/dive_altitude_field.dart`
- Modify: `lib/features/dive_log/query/dive_query_entity.dart` (fields list, one line), `lib/features/dive_sites/query/site_query_entity.dart` (after `maxDepth`)
- Modify: 12 ARBs (`query_dives_altitude`, `query_sites_altitude`, both "Altitude"), regenerated `lib/features/query/presentation/query_label_lookup.dart`
- Test: Create `test/features/dive_log/query/dive_query_altitude_test.dart`; modify `test/features/dive_sites/query/site_query_entity_test.dart`, `test/features/rules/data/rule_engine_test.dart`

**Interfaces:**
- Consumes: `FieldDimension.altitude`, `UnitPrefs.altitude` (Task 1).
- Produces: `QueryField diveAltitudeField(String labelKey)` (key `altitude`, `FieldType.number`, dimension altitude, `sql: diveEffectiveAltitudeSql('{r}')`, `emptySql: '<sql> IS NULL'`, `tables: ['dive_sites']`); site field key `altitude` on `{r}.altitude`, label `query_sites_altitude`.

- [ ] **Step 1: Write failing tests.** `dive_query_altitude_test.dart` uses `seedQueryFixture` plus: site s1 altitude 10, s3 altitude 850, d2 own altitude 900 (s1), everything else null. With `kMetricPrefs`:
  - `altitude >= 800` gives `{d2, d5}` (d6 belongs to `other`).
  - `altitude < 800` gives `{d1}`.
  - `altitude:none` gives `{d3, d4}`.
  - With prefs `altitude: AltitudeUnit.feet`, `altitude >= 2625` gives `{d2, d5}`; `altitude >= 800m` gives the same.
  - With prefs `depth: DepthUnit.feet` (altitude metres), `altitude >= 800` gives `{d2, d5}`.
  - `altitude > 30c` fails to parse with `QueryErrorCode.wrongUnitForField`.
  - `site_query_entity_test.dart`: a site at 1200 m and one with none; `altitude >= 800` keeps the first, `altitude:none` the second.
  - `rule_engine_test.dart`: `'an altitude condition reaches dives through their site (#5783)'`: d35 at a site with altitude 900, d20 at sea level; rule `ConditionNode(FieldPath(['altitude']), QueryOp.gte, NumberValue(800, null))` with `tagCold`; after `engine.run(request())` only d35 is tagged.
- [ ] **Step 2:** Run the three files; expect FAIL (unknown field `altitude`).
- [ ] **Step 3: Implement** the two fields and the ARB keys; run `flutter gen-l10n` and the label lookup script.
- [ ] **Step 4:** Run the three files plus `test/features/dive_log/query/dive_column_filters_census_test.dart`; expect PASS.
- [ ] **Step 5: Commit** `feat(query): filter dives and sites by altitude`.

### Task 3: Dive list altitude axis (state, lowering, Refine, chips, table column)

**Files:**
- Modify: `lib/features/dive_log/domain/models/dive_filter_state.dart` (fields after `maxDepth`, constructor, `activeFilterCount`, `==`, `hashCode`, `copyWith` with `clearMinAltitude` / `clearMaxAltitude`)
- Modify: `lib/features/dive_log/query/dive_filter_query.dart` (after depth: `altitude >= min`, `altitude <= max`)
- Modify: `lib/features/dive_log/query/dive_column_filters.dart` (`DiveField.altitude: DiveColumnFilter('altitude', DiveColumnFilterKind.number)`; remove it from `kUnfilterableDiveColumns`), `dive_column_filter_edits.dart` (`_hasAxis` / `_clearAxis` for `DiveField.altitude`), `dive_cell_filter_options.dart` (`DiveField.altitude => dive.effectiveAltitude`)
- Modify: `lib/features/dive_log/presentation/widgets/refine/groups/refine_conditions_group.dart` (fields set, `activeCount`, controllers, `_seed`, listen on `altitudeUnit`, a row after Depth: keys `refine-altitude-min/max`, icon `Icons.landscape`, suffix `units.altitudeSymbol`, `allowNegative: true`, stored with `units.altitudeToMeters`)
- Modify: `lib/features/dive_log/presentation/widgets/active_filter_chip_labels.dart` (min/max/both chips, as water temperature's)
- Modify: 12 ARBs: `diveLog_filter_sectionAltitudeRangeUnit` "Altitude Range ({unit})"; `diveLog_filterChip_altitudeRange` "Altitude {min} to {max}{unit}"; `diveLog_filterChip_altitudeMin` "Altitude over {value}{unit}"; `diveLog_filterChip_altitudeMax` "Altitude under {value}{unit}"
- Test: `test/features/dive_log/domain/models/dive_filter_state_test.dart`, `test/features/dive_log/query/dive_filter_query_test.dart`, `dive_filter_save_census_test.dart` (samples `minAltitude: 800`, `maxAltitude: 2400.5`), `dive_column_filter_edits_test.dart`, `dive_cell_filter_options_test.dart`, `test/features/dive_log/presentation/widgets/refine/groups/refine_conditions_group_test.dart`, `test/features/dive_log/presentation/widgets/active_filter_chip_labels_test.dart`, `test/features/dive_log/presentation/widgets/refine/refine_axis_guard_test.dart` (unchanged, must pass)

**Interfaces:**
- Consumes: query key `altitude` (Task 2).
- Produces: `DiveFilterState.minAltitude`, `.maxAltitude` (`double?`, metres); `copyWith(minAltitude:, maxAltitude:, clearMinAltitude:, clearMaxAltitude:)`.

- [ ] **Step 1: Write failing tests:**
  - state: `copyWith(minAltitude: 800)` then `clearMinAltitude: true` round trip; states differing only in `maxAltitude` are unequal; `activeFilterCount` counts a min/max pair once.
  - lowering: `DiveFilterState(minAltitude: 800, maxAltitude: 2000).toQuery()` holds `ConditionNode(['altitude'], gte, 800)` and `(lte, 2000)`.
  - column edits: `isDiveColumnFiltered(DiveFilterState(minAltitude: 800), DiveField.altitude)` true; `resetDiveColumnFilter` clears both bounds.
  - cell options: a dive with no own altitude at a 900 m site offers 900 for `DiveField.altitude`.
  - Refine: with `AppSettings(depthUnit: feet, altitudeUnit: meters)` typing `800` in `refine-altitude-min` stores 800; with `altitudeUnit: feet` typing `2625` stores `closeTo(800.1, 0.01)`; typing `-430` in `refine-altitude-max` stores -430; a draft with `minAltitude: 800` and feet altitude seeds the field `2625`.
  - chips: `minAltitude: 800` (metric) labels `'Altitude over 800m'`; both bounds label `'Altitude 800 to 2000m'`; the min chip's clear leaves `maxAltitude`.
- [ ] **Step 2:** Run those files; expect FAIL.
- [ ] **Step 3: Implement** per Files; ARB keys, `flutter gen-l10n`.
- [ ] **Step 4:** Run those files plus `refine_axis_guard_test.dart`, `dive_column_filters_census_test.dart`, `dive_filter_query_census_test.dart`; expect PASS.
- [ ] **Step 5: Commit** `feat(dive-log): an altitude range in the dive list's filters`.

### Task 4: Site list altitude axis

**Files:**
- Create: `lib/features/dive_sites/presentation/widgets/site_filter_range_section.dart`
- Modify: `lib/features/dive_sites/presentation/providers/site_providers.dart` (`SiteFilterState`: fields, `hasActiveFilters`, `copyWith` with clears, `==`, `hashCode`, `toString`)
- Modify: `lib/features/dive_sites/query/site_filter_query.dart` (after depth)
- Modify: `lib/features/dive_sites/presentation/widgets/site_filter_sheet.dart` (state, controllers, `_clearAll`, `_draft`, `_buildDepthSection` rebuilt on the new widget, a new Altitude section after it)
- Modify: `lib/features/dive_sites/presentation/widgets/site_active_filters_bar.dart` (altitude chip)
- Modify: 12 ARBs: `diveSites_filter_section_altitudeRange` "Altitude Range"; `diveSites_list_activeFilter_altitudeRangeBoth` "Altitude {min}-{max}"; `..._altitudeRangeMin` "Altitude {min}+"; `..._altitudeRangeMax` "Altitude up to {max}"
- Test: `test/features/dive_sites/query/site_filter_query_semantics_test.dart`, `site_filter_query_census_test.dart`, `test/features/dive_sites/presentation/widgets/site_filter_sheet_test.dart`, the existing site active filters bar test (find it with `grep -rl SiteActiveFiltersBar test`)

**Interfaces:**
- Produces: `SiteFilterState.minAltitude` / `.maxAltitude`; `SiteFilterRangeSection({required String title, required String suffix, required TextEditingController min, required TextEditingController max, required ValueChanged<NumberRead> onMin, required ValueChanged<NumberRead> onMax, required String keyPrefix, bool allowNegative = false})`, field keys `'$keyPrefix-min'` / `'$keyPrefix-max'` (`site-filter-depth`, `site-filter-altitude`).

- [ ] **Step 1: Write failing tests:**
  - lowering semantics: `SiteFilterState(minAltitude: 800)` keeps a 1200 m site, drops a sea-level one and one with no altitude.
  - sheet: with `AppSettings(depthUnit: feet)` (metric altitude), typing `800` in `site-filter-altitude-min` and Apply writes `minAltitude == 800`; with `altitudeUnit: feet`, `2625` writes `closeTo(800.1, 0.01)`; `-430` in max writes -430; Clear All empties both altitude fields; the altitude fields show suffix `m` while the depth fields show `ft`.
  - chips: `minAltitude: 800` shows `'Altitude 800m+'`; removing it clears both bounds.
- [ ] **Step 2:** Run; expect FAIL.
- [ ] **Step 3: Implement** per Files; ARB keys, `flutter gen-l10n`.
- [ ] **Step 4:** Run the four files plus `site_filter_sheet_query_test.dart` and `site_filter_sheet_location_test.dart`; expect PASS.
- [ ] **Step 5: Commit** `feat(dive-sites): an altitude range in the site list's filter`.

### Task 5: User docs and final checks

**Files:**
- Modify: `docs/user/dive-logging.md` (after the time-of-day paragraph near line 612: `altitude >= 800m` uses the dive's own altitude, else its site's; Refine > Conditions has an Altitude range; a rule with **Altitude at least 800 m** that adds a **Mountain lake** dive type)
- Modify: `docs/user/dive-sites.md:193` list (add "Altitude range")

- [ ] **Step 1:** Write the docs.
- [ ] **Step 2:** `dart format .`, `flutter analyze` clean; run the l10n guard tests by path (`ls test/l10n`, the ones covering new strings).
- [ ] **Step 3: Commit** `docs(dive-log): filtering by altitude`.
