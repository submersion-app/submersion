# A dive's gas class from its bottom gas: implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task (inline, never subagents). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** One definition of a dive's gas class (Air, Nitrox, Trimix), read from its bottom-gas cylinders, drives Insights, the query language, the Refine chips and the Excel export, and old chip-made saved searches are rewritten to it.

**Architecture:** A Dart enum `DiveGasClass` with a pure classifier, and its SQL twin `diveGasClassSql`, pinned to each other by a parity test. Every consumer reads one of the two. Saved queries are rewritten by a data rung (v429) calling one pure tree rewrite. (As built after the final review: the rung publishes each rewrite as an edit by clearing its `hlc` for `backfillMissingHlc`, and the change-log value repair and inbound sync row transform this plan describes in Task 6 were removed; see the spec's saved-search section.)

**Tech Stack:** Flutter, Drift (SQLite), Riverpod, the entity query language in `lib/core/query/`.

**Spec:** `docs/design/specs/2026-12-07-bottom-gas-dive-class-design.md` (issue #5510)

## Global Constraints

- Nitrox: O2 above 22 (`> 22`) with helium 0. Trimix: helium above 0. Otherwise Air.
- Bottom-gas roles: every `TankRole` except `stage`, `deco`, `bailout`, `pony`, `oxygenSupply`, `suitInflation`. NULL, empty or unknown stored role reads as `backGas`.
- CCR (`dive_mode = 'ccr'`): roles as `ccrCylinderRole` gives them (untagged at O2 >= 99 is `oxygenSupply`, other untagged is `diluent`; `twinSet` stays `twinSet`, which on CCR is open-circuit gas). On CCR only `diluent` is bottom gas.
- Fallback when no bottom-gas cylinder: the other breathing cylinders except an oxygen supply. None left: NULL.
- Schema version 429 (open PRs #5419 and #5366/#5506 claim 427 and 428). Never add tables or rungs to `database.dart`; rung helpers go in a new part file under `lib/core/database/migrations/helpers/`.
- Every user-facing string in all 12 ARB locales (ar de en es fr he hu it ja nl pt zh), then `flutter gen-l10n` and `python3.14 scripts/codegen/gen_query_label_lookup.py`.
- No em dashes anywhere. No file over 800 lines (`dive_query_entity.dart` is at 774).
- Run only the test files you wrote or changed, by path.

## Review Focus

1. A cylinder whose stored role is a newer app's name counts as back gas: pinned in Task 2's SQL test (`'futureRole'`).
2. An air-diluent CCR dive with an untagged 100% O2 cylinder is Air, not Nitrox: Tasks 1 and 2.
3. A dive whose only cylinder is a suit inflation bottle has no class (`gas:none` finds it; the chart leaves it out): Task 2.
4. A chip shape nested in a larger saved query (`favorite = true and tanks[o2 >= 22]`, inside `not`) is replaced in place, while `tanks[o2 >= 22 and role = backGas]` and `tanks[o2 >= 30]` are untouched: Task 6.
5. A combined Insights view (a Refine Gas chip on, plus the Gas mix chart) shows only that class's bar: Task 5.

---

### Task 1: `DiveGasClass` and `TankRole.isBottomGas`

**Files:**
- Create: `lib/features/dive_log/domain/entities/dive_gas_class.dart`
- Modify: `lib/core/constants/app_enums.dart` (TankRole, after `isBreathingGas`)
- Test: `test/features/dive_log/domain/entities/dive_gas_class_test.dart`

**Interfaces:**
- Produces: `enum DiveGasClass { air, nitrox, trimix }` with
  `static DiveGasClass? of(Iterable<DiveTank> tanks, {required DiveMode diveMode})`;
  `bool get isBottomGas` on `TankRole` (open-circuit sense: false for stage, deco, bailout, pony, oxygenSupply, suitInflation).

- [ ] **Step 1: Write the failing tests.** One `test` per case, each building `DiveTank`s with `role` and `gasMix: GasMix(o2:, he:)`:
  - OC air back gas + EAN50 deco: `DiveGasClass.air`.
  - OC 21/35 back gas + EAN50 deco + O2 deco: `trimix`.
  - OC EAN32 back gas: `nitrox`; 22.0 back gas: `air`; 22.1: `nitrox`.
  - OC sidemountLeft air + sidemountRight EAN32: `nitrox`.
  - OC only a stage EAN32: `nitrox` (fallback).
  - OC only an oxygenSupply 100: `null`.
  - OC only suitInflation: `null`; empty list: `null`.
  - CCR backGas 21 (diluent) + backGas 100 (O2): `air`.
  - CCR diluent 10/50 + oxygenSupply 100 + bailout EAN50: `trimix`.
  - CCR twinSet EAN32 + backGas 100: `nitrox` (no diluent: fallback to the twin set, O2 supply left out).
  - `TankRole.isBottomGas` true for backGas, twinSet, sidemountLeft, sidemountRight, hydrotank, diluent; false for the six others.

- [ ] **Step 2: Run** `flutter test test/features/dive_log/domain/entities/dive_gas_class_test.dart`. Expected: FAIL, `DiveGasClass` undefined.

- [ ] **Step 3: Implement.** On CCR map each tank through `ccrCylinderRole`, and count only `diluent` as bottom gas; on any other mode use `isBottomGas`. Fallback set: breathing tanks (`role.isBreathingGas`) whose effective role is not `oxygenSupply`. Rank: any `he > 0` is trimix, else any `o2 > 22` nitrox, else air. Doc comment names the SQL twin.

- [ ] **Step 4: Run** the test. Expected: PASS.

- [ ] **Step 5: Commit** `feat(dive-log): classify a dive's gas by its bottom gas`.

### Task 2: `diveGasClassSql`, pinned to the Dart twin

**Files:**
- Create: `lib/features/dive_log/data/sql/dive_gas_class_sql.dart`
- Test: `test/features/dive_log/data/sql/dive_gas_class_sql_test.dart`

**Interfaces:**
- Consumes: Task 1.
- Produces: `String diveGasClassSql(String dive)`, an SQL expression over the `dives` row aliased `dive` that yields `'air'`, `'nitrox'`, `'trimix'` or NULL (the `DiveGasClass.name`s); `const List<String> kDiveGasClassTables = ['dive_tanks']`.

- [ ] **Step 1: Write the failing test.** Against `setUpTestDatabase()`, insert one dive per Task 1 case (rows written with `DivesCompanion`/`DiveTanksCompanion`, `tank_role` as the stored name), plus a tank with role `'futureRole'` and EAN32 (expect `nitrox`) and one with role `''` and EAN32 (expect `nitrox`). For each dive assert `SELECT ${diveGasClassSql('d')} FROM dives d WHERE d.id = ?` equals the expected name, and equals `DiveGasClass.of(<the same tanks as entities>, diveMode: ...)?.name`.

- [ ] **Step 2: Run** it. Expected: FAIL, `diveGasClassSql` undefined.

- [ ] **Step 3: Implement** a correlated subquery over `dive_tanks` (alias it uniquely, e.g. `gc_t`). Build the role lists from `TankRole` values the way `multi_cylinder_sac_sql.dart`'s `_rolesSql` does, never as literals. "Reads as back gas" is `tank_role IS NULL OR tank_role NOT IN (<every TankRole name but backGas>)`. Bottom gas: on CCR, `tank_role = 'diluent' OR (<reads as back gas> AND o2_percent < 99)`; otherwise `tank_role IS NULL OR tank_role NOT IN (<the six non-bottom roles>)`. Use the bottom-gas rows when the dive has any, else breathing rows that are not an oxygen supply (`tank_role = 'oxygenSupply'`, or on CCR read as back gas at O2 >= 99). `CASE WHEN COUNT(*) = 0 THEN NULL WHEN MAX(he_percent) > 0 THEN 'trimix' WHEN MAX(o2_percent) > 22 THEN 'nitrox' ELSE 'air' END`.

- [ ] **Step 4: Run** it. Expected: PASS.

- [ ] **Step 5: Commit** `feat(dive-log): the SQL twin of a dive's gas class`.

### Task 3: The `gas` query field and the gas words

**Files:**
- Modify: `lib/features/dive_log/query/dive_query_entity.dart` (a `gas` enum field beside `tankConfig`)
- Modify: `lib/features/dive_log/query/dive_word_meanings.dart` (the gas `TextSearchExpansion` and its doc comment)
- Modify: `lib/features/query/presentation/app_query_labels.dart` (`'query_dives_gas'` values)
- Modify: all 12 `lib/l10n/arb/app_*.arb` (`query_dives_gas`), regenerated `lib/l10n/arb/app_localizations*.dart`, regenerated `lib/features/query/presentation/query_label_lookup.dart`
- Test: `test/features/dive_log/query/dive_query_gas_class_test.dart`; extend `test/features/query/presentation/query_labels_test.dart`

**Interfaces:**
- Consumes: Task 2.
- Produces: query field key `gas`, `FieldType.enumName`, `enumValues: ['air','nitrox','trimix']`, `sql: diveGasClassSql('{r}')`, `emptySql: '${diveGasClassSql('{r}')} IS NULL'`, `labelKey: 'query_dives_gas'`, `tables: kDiveGasClassTables`.

- [ ] **Step 1: Write the failing tests.** Seed: air+EAN50 deco, EAN32, 21/35+EAN50, a suit-inflation-only dive. Compile through the dive query entity as `dive_query_tank_role_test.dart` does and assert ids: `gas = nitrox` gives the EAN32 dive only; the bare word `nitrox` gives the same set; `gas = air` and word `air` give the air+deco dive; `gas = trimix` and word `trimix` give the trimix dive; `gas:none` gives the suit-only dive. In `query_labels_test.dart`, the `gas` field's value `nitrox` labels as `insights_focus_gas_nitrox` ("Nitrox") and the field as "Gas mix".

- [ ] **Step 2: Run** both files. Expected: FAIL.

- [ ] **Step 3: Implement.** Field as in Interfaces. The word expansion becomes `"${diveGasClassSql('{r}')} IN ({values})"`. Label values: `query_dives_gas` = en "Gas mix", de "Gasgemisch", es "Mezcla de gas", fr "Mélange gazeux", it "Miscela gas", nl "Gasmix", pt "Mistura de gás", hu "Gázkeverék", he "תערובת גזים", ar "خليط الغاز", ja "混合ガス", zh "气体混合". `app_query_labels.dart`: `case 'query_dives_gas':` maps `air`/`nitrox`/`trimix` to `insights_focus_gas_*`, else the stored value. Then `flutter gen-l10n` and `python3.14 scripts/codegen/gen_query_label_lookup.py`.

- [ ] **Step 4: Run** both files, plus `test/features/agent_access/data/resources/query_language_resource_test.dart` (it lists dive fields). Expected: PASS.

- [ ] **Step 5: Commit** `feat(dive-log): a gas mix field in queries and logbook rules`.

### Task 4: The Refine Gas chips set the class

**Files:**
- Modify: `lib/features/dive_log/domain/models/dive_filter_state.dart` (replace `minO2Percent`/`maxO2Percent` with `DiveGasClass? gasClass`, `clearGasClass`)
- Modify: `lib/features/dive_log/query/dive_filter_query.dart` (lower to `gas = <class>`)
- Modify: `lib/features/dive_log/presentation/widgets/refine/groups/refine_gas_equipment_group.dart` (`fields`, `activeCount`, chips)
- Modify: `lib/features/dive_log/presentation/widgets/active_filter_chip_labels.dart`
- Modify: 12 ARBs: `diveLog_filter_sectionGasMix` drops " (O₂%)" / " (O2%)"
- Test: the existing files that use the O2 fields: `dive_filter_query_test.dart`, `dive_filter_state_test.dart`, `dive_filter_save_census_test.dart`, `dive_query_suit_inflation_test.dart`, `dive_list_active_filter_chips_test.dart`, `refine_gas_equipment_group_test.dart`, `test/features/insights/data/dive_filter_sql_test.dart`

**Interfaces:**
- Consumes: Tasks 1 and 3.
- Produces: `DiveFilterState.gasClass` (`DiveGasClass?`), lowered as `ConditionNode(FieldPath(['gas']), QueryOp.eq, EnumValue(gasClass.name))`.

- [ ] **Step 1: Update the tests first.** Replace each O2-range expectation with the class: `DiveFilterState(gasClass: DiveGasClass.nitrox).toQuery()` prints `gas = nitrox`; tapping the Nitrox chip sets `gasClass` to nitrox and All clears it; the active chip reads "Nitrox" and its clear removes `gasClass`; equality and `hasActiveFilters` include `gasClass`.

- [ ] **Step 2: Run** those files. Expected: FAIL (compile errors on `gasClass`).

- [ ] **Step 3: Implement.** Chips: All, Air, Nitrox, Trimix over `DiveGasClass?`, labels unchanged. Active chip label is the class's `insights_focus_gas_*` string. Then `flutter gen-l10n`.

- [ ] **Step 4: Run** the same files. Expected: PASS.

- [ ] **Step 5: Commit** `feat(dive-log): the Refine gas chips pick a dive's gas class`.

### Task 5: Insights and the Home panel read the class

**Files:**
- Modify: `lib/features/insights/data/repositories/insights_repository_chart_dives.dart` (`_gasTypeSql`, `getGasMixDiveIds`)
- Modify: `lib/features/insights/data/repositories/insights_repository.dart` (`getGasMixDistribution` and its doc)
- Modify: `lib/features/insights/data/repositories/insights_repository_focus.dart` (`gas_class`)
- Modify: comments in `lib/features/insights/presentation/pages/insights_gas_page.dart`, `lib/features/dashboard/presentation/panels/distribution_panels.dart`, `lib/features/dashboard/presentation/providers/home_panel_providers.dart`
- Modify: 12 ARBs: `info_term_gasMixCounting_label`, `info_term_gasMixCounting_body`, `info_insights_gasMix_summary`
- Test: `test/features/insights/data/repositories/insights_repository_gas_class_test.dart`; re-run `insights_repository_chart_dives_test.dart`, `insights_repository_suit_inflation_test.dart`, `insights_repository_hydrotank_test.dart`, `insights_repository_gauge_test.dart`, the focus repository test

**Interfaces:**
- Consumes: Task 2 (and Task 4's `gasClass` for the combined-view test).
- Produces: unchanged signatures; labels stay `'Air'`, `'Nitrox'`, `'Trimix'`.

- [ ] **Step 1: Write the failing test.** Seed the screenshot log (4 air, 2 air+EAN50 deco, 3 EAN32, 1 sidemount EAN32 pair, 2 trimix 21/35+EAN50+O2). Assert `getGasMixDistribution()` is Air 6, Nitrox 4, Trimix 2 and sums to 12; `getGasMixDiveIds(gasType: 'Nitrox')` equals the ids `gas = nitrox` compiles to; with `DiveFilterState(gasClass: DiveGasClass.nitrox)` the distribution is Nitrox 4 alone; the focus row's `gasClass` for an air+deco dive is `'air'`.

- [ ] **Step 2: Run** it. Expected: FAIL (Nitrox 8).

- [ ] **Step 3: Implement.** `_gasTypeSql` becomes a function of the dive alias mapping `diveGasClassSql('d')` to the capitalised labels; the distribution and drill-down drop the `dive_tanks` join, `COUNT(*)` per class with `gas_type IS NOT NULL`. Focus selects `${diveGasClassSql('d')} AS gas_class`. Strings: en label "Bottom gas"; en body "Each dive counts once, by the gas in its bottom-gas cylinders: back gas, twin set, sidemount, or the diluent on a CCR dive. Stage, deco and bailout cylinders do not change it, so an air dive with an EAN50 deco bottle counts as Air."; en summary "How many dives used each gas mix as their bottom gas." Translate the three into the other 11 locales; `flutter gen-l10n`.

- [ ] **Step 4: Run** the new test and the re-run list. Expected: PASS (fix expectations that encoded double counting, citing #5510).

- [ ] **Step 5: Commit** `feat(insights): count each dive once, by its bottom gas`.

### Task 6: Rewrite saved searches made with the old chips

> Superseded in part by the final review: no change-log value repair and no `withSavedQueryGasClass`; the rung clears `hlc` and moves `updated_at`, and `saved_queries` joins the HLC backfill targets.

**Files:**
- Create: `lib/core/database/saved_query_gas_class_repair.dart`
- Create: `lib/core/database/migrations/helpers/saved_query_migrations.dart` (part of `app_database_migrations.dart`)
- Modify: `lib/core/database/migrations/app_database_migrations.dart` (the `part`), `lib/core/database/migrations/ladder/rungs_v340_onward.dart` (v429), `lib/core/database/database.dart` (`currentSchemaVersion = 429` only)
- Modify: `lib/core/database/change_log/change_log_rewrites.dart` (`'saved_queries.query_json': 429` in both maps)
- Create: `lib/core/services/sync/sync_saved_query_gas_class.dart`; Modify: `lib/core/services/sync/sync_data_serializer.dart` (beside `withDiveRatingInScale`) and `lib/core/services/sync/sync_service.dart` (conflict remote side)
- Test: `test/core/database/saved_query_gas_class_repair_test.dart`, `test/core/database/migration_v429_saved_query_gas_class_test.dart`, `test/core/services/sync/legacy_saved_query_gas_class_sync_test.dart`

**Interfaces:**
- Produces: `QueryNode rewriteLegacyGasChipRanges(QueryNode node)`; `Object? rewriteLegacyGasChipQueryJson(Object? value)` (a String of query JSON in, the rewritten String out; anything unreadable, or unchanged, returned as is, so it fits `ChangeLogValueRepair`); `Future<int> repairLegacyGasChipSavedQueries(DatabaseConnectionUser db)`; `Map<String, dynamic> withSavedQueryGasClass(String entityType, Map<String, dynamic> data)` (entity `'savedQueries'`, key `'queryJson'`).

- [ ] **Step 1: Write the failing tests.**
  - Tree rewrite: `tanks[o2 >= 20 and o2 <= 22]` (also with the bounds in either order) gives `gas = air`; `tanks[o2 >= 22]` gives `gas = nitrox`; `tanks[o2 <= 21]` gives `gas = trimix`; a one-child `AndNode` wrapper inside the scope is matched too; nested in `AndNode`, `OrNode`, `NotNode` is replaced in place; `tanks[o2 >= 30]`, `tanks[o2 >= 22 and role = backGas]` and `tanks[he > 0]` are returned identical.
  - JSON: a chip query's JSON comes back as `gas = nitrox` JSON; malformed JSON and a non-String come back identical.
  - Rung (model `migration_v358_dive_rating_scale_test.dart`): a v428 database with a chip-made saved query and an unrelated one migrates to v429 with the first rewritten, the second byte-identical, and both rows' `hlc` and `updated_at` unchanged.
  - Change log: `changeLogValueRewritten(..., 'saved_queries', 'query_json', 428)` repairs rather than refuses.
  - Sync (model `legacy_dive_rating_sync_test.dart`): a payload and a base file carrying a chip-made saved query land rewritten; the stored conflict's remote side is shown rewritten.

- [ ] **Step 2: Run** the three files. Expected: FAIL.

- [ ] **Step 3: Implement.** Match a `ScopedNode` on `['tanks']` whose child (after unwrapping a one-child `AndNode`) is exactly the chip's `ConditionNode`s on `['o2']` with ops `gte`/`lte` and values 20/22, 22, or 21, unit ignored. Replace with `ConditionNode(FieldPath(['gas']), QueryOp.eq, EnumValue('<class>'))`. The rung helper is guarded on the `saved_queries.query_json` column (`_columnExists`) and updates only rows whose JSON changed, without touching `hlc` or `updated_at`. Ladder comment: "v429 (issue #5510)", data only, floor does not move, numbered 429 because open work claims 427 and 428.

- [ ] **Step 4: Run** the three files, plus `test/core/database/change_log` tests that read `changeLogRewrittenColumns`. Expected: PASS.

- [ ] **Step 5: Commit** `feat(dive-log): rewrite saved searches made with the old gas chips`.

### Task 7: The Excel export counts by class

**Files:**
- Modify: `lib/core/services/export/excel/excel_export_service.dart` (the summary's gas counts)
- Test: the existing Excel export test that covers the summary (find with `grep -rln "Nitrox (EANx) Dives" test`), or a new case in it

- [ ] **Step 1: Write the failing test.** An OC dive with air back gas and EAN50 deco counts under Air Dives; a CCR dive stays under CCR Dives.
- [ ] **Step 2: Run** it. Expected: FAIL.
- [ ] **Step 3: Implement.** Open-circuit dives: `DiveGasClass.of(dive.tanks, diveMode: dive.diveMode) ?? DiveGasClass.air`; CCR and SCR keep their rows.
- [ ] **Step 4: Run** it. Expected: PASS.
- [ ] **Step 5: Commit** `feat(export): count Excel summary gases by bottom gas`.

### Finish

- [ ] `dart format .`, `flutter analyze`. Expected: no issues.
