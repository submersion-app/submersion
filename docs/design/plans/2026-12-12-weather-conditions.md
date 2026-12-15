# Weather Conditions Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans
> (inline, chosen by Eric) to implement this plan task-by-task. Steps use
> checkbox (`- [ ]`) syntax for tracking.

**Goal:** A multi-select weather Conditions field (fog, haze, storm,
thunderstorm) on dives: stored, edited, shown, filtered, exported, filled by
Open-Meteo and by the Diving Log import.

**Architecture:** One nullable JSON-array text column `dives.weather_conditions`
read and written only through one codec. The WMO-code derivation lives in the
same domain file and is applied inside the two repository fetch writers, so
every fetch path inherits it. A set-membership option on `QueryField` makes
the column filterable through the existing query language.

**Tech Stack:** Flutter, Drift (SQLite `json_each`), Riverpod, ARB l10n.

**Spec:** `docs/design/specs/2026-12-12-weather-conditions-design.md`

**Template:** commit `c77a65cbacd` (#5419, `dives.exposure_protection` at
v437) touched almost every layer this plan does; read its diff for the shape
of each census entry.

## Global Constraints

- Values, exactly: `fog`, `haze`, `storm`, `thunderstorm`, in that enum order.
- Stored form: null for none, else a JSON array of names in enum order.
  Readers ignore unknown names and treat null, `''` and malformed JSON as none.
- WMO derivation: 45 or 48 gives fog; 95 to 99 gives thunderstorm; nothing
  else gives anything.
- No data backfill and no sync republish. The floor does not move.
- Tables go in `lib/core/database/tables/`, rungs in `migrations/`; never in
  `database.dart` beyond `currentSchemaVersion` and the version list. New
  `_assert...` helper in its own part file (`dive_migrations.dart` and
  `before_open.dart` are at the 800-line guard).
- Every user-facing string in all 12 ARB files. No literal colours, spacing or
  radii (`docs/developer/ui-conventions.md`). No em-dashes anywhere.
- Run only the test files written or changed, by path; never a folder.
- `dart format .` and `flutter analyze` before each commit.

## Review Focus

1. A Diving Log value with mixed recognised and unknown parts ("Regen,
   windig"): structured fields filled AND the whole text kept in the
   description (Task 9 test `mixed value keeps the text`).
2. A replace fetch on a dive whose conditions were hand-edited (code
   dropped): the diver's Fog survives (Task 3 test
   `replace keeps hand-set conditions when no code is stored`).
3. A set stored in another order or with an unknown name from a newer peer
   (`["storm","mist","fog"]`): reads as {fog, storm}, writes back in enum
   order (Task 1 test `decode drops unknown names`).
4. `weatherConditions != fog` must not match dives with no conditions, like
   every other `!=` (Task 6 test `neq skips dives with no set`).
5. Phone width: four chips in the editor wrap and stay tappable (Task 4
   widget test at 360 px wide).

---

### Task 1: Enum, codec and WMO derivation

**Files:**
- Modify: `lib/core/constants/app_enums.dart` (after `Precipitation`)
- Create: `lib/features/dive_log/domain/weather_conditions.dart`
- Test: `test/features/dive_log/domain/weather_conditions_test.dart`

**Interfaces:**
- Produces: `enum WeatherCondition { fog('Fog'), haze('Haze'), storm('Storm'), thunderstorm('Thunderstorm') }` with `displayName`;
  `String? encodeWeatherConditions(Set<WeatherCondition> set)`;
  `Set<WeatherCondition> decodeWeatherConditions(String? stored)`;
  `Set<WeatherCondition> weatherConditionsForCode(int? wmoCode)`;
  `Set<WeatherCondition> parseWeatherConditionNames(Iterable<String> names)` (shared by CSV, UDDF, query).

- [ ] **Step 1: Failing tests:** `encode empty is null`; `encode orders by enum`
  (`{storm, fog}` gives `'["fog","storm"]'`); `decode null, blank and malformed are empty`;
  `decode drops unknown names` (`'["storm","mist","fog"]'` gives `{fog, storm}`);
  `round trip every subset` (all 16); `code 45 and 48 give fog`, `95..99 give thunderstorm`,
  `0, 3, 61, null give none`.
- [ ] **Step 2:** Run `flutter test test/features/dive_log/domain/weather_conditions_test.dart`, expect FAIL.
- [ ] **Step 3:** Implement. Encode with `jsonEncode` over `WeatherCondition.values.where(set.contains)`.
- [ ] **Step 4:** Run, expect PASS.
- [ ] **Step 5:** Commit `feat(dive-log): weather condition values and codec`.

### Task 2: Column, rung, entity, repository and census lists

**Files:**
- Modify: `lib/core/database/tables/dive_tables.dart` (after `precipitation`: `TextColumn get weatherConditions => text().nullable()();` with a `// v438` comment)
- Modify: `lib/core/database/database.dart` (`currentSchemaVersion = 438`, list entry 438 with comment)
- Modify: `lib/core/database/migrations/ladder/rungs_v340_onward.dart` (rung 438)
- Modify: `lib/core/database/migrations/before_open_child_columns.dart` (backstop)
- Create: `lib/core/database/migrations/helpers/dive_weather_conditions_migrations.dart` (part file with `_assertDiveWeatherConditionsColumn`) and its `part` line in `app_database_migrations.dart`
- Modify: `lib/features/dive_log/domain/entities/dive.dart` (`final Set<WeatherCondition> weatherConditions;` default `const {}`, ctor, `copyWith`, `props`)
- Modify: `lib/features/dive_log/data/repositories/dive_repository_impl.dart` (both row mappers decode; `createDive` and `updateDive` encode)
- Modify census lists as in `c77a65cbacd`: `dive_consolidation_field_fill.dart` (fill group with cloud cover), `dive_mirror_fields.dart`, `dive_merge_builder.dart` (union of both dives' sets), `planned_dive_fill_fields.dart`, `settings/presentation/conflicts/catalogue/dive_log_fields.dart` and `conflict_enum_labels.dart`
- Regenerate: unfiltered `dart run build_runner build --delete-conflicting-outputs` (background), then `dart run tool/generate_sql_column_notes.dart`
- Test: `test/core/database/migration_v438_dive_weather_conditions_test.dart`, `test/features/dive_log/data/repositories/dive_weather_conditions_test.dart`, plus the census tests the change reds (`dive_consolidation_field_fill_test.dart` hand-built row, `dive_merge_builder_test.dart`)

**Interfaces:**
- Consumes: Task 1 codec.
- Produces: `Dive.weatherConditions`, `copyWith(weatherConditions: ...)`; DB column `weather_conditions`.

- [ ] **Step 1: Failing tests:** migration test copies the v437 one (column exists after upgrade from 437, existing rows null); repository test `create and read back {fog, storm}`, `update to empty writes null`, `merge unions sets`.
- [ ] **Step 2:** Run those files, expect FAIL.
- [ ] **Step 3:** Implement the files above. Merge: union, in enum order.
- [ ] **Step 4:** Run the new and reddened census test files, expect PASS; `flutter analyze`.
- [ ] **Step 5:** Commit `feat(dive-log): store weather conditions on dives`.

### Task 3: Fetch paths

**Files:**
- Modify: `dive_repository_impl.dart`: `ReplacedWeather` gains `String? weatherConditions` (stored form); `replacedWeatherOf` and `_storedReplacedWeather` fill it; `fillDiveConditions` and `replaceDiveConditions` derive
- Modify: `lib/features/dive_log/presentation/pages/dive_site_weather.dart`: `hasReplaceableWeather` and `_weatherEdited` include conditions; `_hasGap` does NOT
- Modify: `lib/features/dive_log/presentation/widgets/dive_detail/editing/dive_environment_fields.dart`: `applyFetchedWeather` swaps code-implied conditions
- Test: extend `dive_weather_conditions_test.dart` (repository) and the existing `dive_environment_fields` / site-weather tests

**Rules (from the spec):**
- Fill: only when `code.present` (the fill writes the code), new set = stored ∪ `weatherConditionsForCode(weatherCode)`; a conditions change alone never makes `filledAny` true.
- Replace: new set = (stored − `weatherConditionsForCode(row.weatherCode)`) ∪ `weatherConditionsForCode(weatherCode)`. With `row.weatherCode == null`, the subtraction removes nothing.
- Editor `applyFetchedWeather`: same swap against the session's current code before it is overwritten.

- [ ] **Step 1: Failing tests:** `fill adds fog with code 45`; `fill adds nothing when the code column was already set`; `fill with only a condition to add reports unchanged`; `replace swaps fog for thunderstorm` (stored code 45 + {fog, haze}, new code 95 gives {haze, thunderstorm}); `replace keeps hand-set conditions when no code is stored`; `replace is refused when conditions changed meanwhile` (guard); `hand-set conditions count as edited weather`; `a dive with no conditions has no gap`; editor `applyFetchedWeather swaps code-implied conditions`.
- [ ] **Step 2:** Run, expect FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run, expect PASS.
- [ ] **Step 5:** Commit `feat(weather): fill fog and thunderstorm from the forecast code`.

### Task 4: Editor, detail and description

**Files:**
- Modify: `dive_environment_fields.dart`: `diveWeatherConditionsField = EditField<Dive, Set<WeatherCondition>>` (id `weatherConditions`, `equals` by set equality); `weatherSkyEdited` also fires for it (the sky-edit rule drops the code)
- Modify: `dive_environment_card_editor.dart`: a Conditions row under Precipitation, a `Wrap` of four `FilterChip`s
- Modify: `environment_enum_display.dart`: `WeatherCondition.localizedName(l10n)`
- Modify: `dive_detail_environment_section.dart` (Conditions row, localized names joined by ", ", hidden when empty), `dive_detail_section_gates.dart`
- Modify: `lib/features/weather/presentation/widgets/weather_description_builder.dart`: param `Set<WeatherCondition> conditions = const {}`; appended after cloud cover only when no WMO label was used
- Modify: 12 ARB files: `enum_weatherCondition_fog|haze|storm|thunderstorm`, `diveLog_edit_label_weatherConditions`, `diveLog_detail_label_weatherConditions`
- Test: `dive_environment_card_test.dart`, `dive_environment_read_card_test.dart`, `weather_description_builder_test.dart`

- [ ] **Step 1: Failing tests:** `tapping Fog and Storm saves {fog, storm}`; `toggling a condition drops the fetched code`; `chips wrap at 360 px and each is tappable`; `detail shows "Fog, Storm"`; `detail hides the row when empty`; builder `adds conditions without a code`, `omits conditions when a WMO label is used`.
- [ ] **Step 2:** Run, expect FAIL.
- [ ] **Step 3:** Implement; regenerate l10n (`flutter gen-l10n`).
- [ ] **Step 4:** Run, expect PASS.
- [ ] **Step 5:** Commit `feat(dive-log): edit and show weather conditions`.

### Task 5: Bulk edit and rule action

**Files:**
- Modify: `lib/features/dive_log/domain/bulk_edit/bulk_edit_field_set.dart`: `BulkField.weatherConditions`, input `String? weatherConditions` (stored form), companion write
- Modify: `bulk_dive_edit_page.dart`, `bulk_dive_edit_page_form.dart` (chip set), `bulk_dive_edit_page_save.dart`
- Modify: `lib/features/rules/domain/rule_value_kind.dart` (`enumSet`), `rule_field_value.dart` (kind, enum values, value key), `rules/presentation/rule_labels.dart`, and the rule value editor so `enumSet` edits through the same chip set
- Test: `bulk_edit_field_set_test.dart`, new `bulk_dive_edit_weather_conditions_test.dart`, `rule_field_value_test.dart`, `rule_labels_test.dart`

- [ ] **Step 1: Failing tests:** `bulk sets {haze} on three dives`; `bulk clears to none`; `rule action sets the list`; `enumSet kind lists the four names`.
- [ ] **Step 2–4:** Run (FAIL), implement, run (PASS).
- [ ] **Step 5:** Commit `feat(dive-log): bulk edit and rules set weather conditions`.

### Task 6: Query field, column and cell filter

**Files:**
- Modify: `lib/core/query/registry/query_field.dart`: `final String? setMemberSql;` documented as "for an enumName field whose row holds a set: SQL selecting the members, against `{r}`"
- Modify: `lib/core/query/compiler/query_compiler.dart`: when `setMemberSql` is set, `eq` gives `EXISTS (SELECT 1 FROM (<setMemberSql>) m WHERE m.value = ?)`, `neq` gives `(<sql> IS NOT NULL AND NOT EXISTS (...))`, `in` gives `EXISTS (... WHERE m.value IN (...))`
- Create: `lib/features/dive_log/query/dive_weather_conditions_field.dart`: `QueryField(key: 'weatherConditions', type: FieldType.enumName, sql: '{r}.weather_conditions', emptySql: "({r}.weather_conditions IS NULL OR {r}.weather_conditions = '[]')", setMemberSql: 'SELECT value FROM json_each({r}.weather_conditions)', enumValues: names, labelKey: 'query_dives_weatherConditions')`; register in `dive_query_entity.dart`
- Modify: `lib/core/constants/dive_field.dart` (+ `_labels`, `_column_sizing`, `_extractor`), `dive_column_filters.dart` (new `DiveColumnFilterKind.enumSet`, entry for `DiveField.weatherConditions`), `dive_cell_filter_options.dart` (with/without each member, like `multiRelation`), `query/presentation/app_query_labels.dart`, `query_label_lookup.dart`, ARB `query_dives_weatherConditions`, `enum_diveField_weatherConditions` and `_short`
- Test: new `test/features/dive_log/query/dive_weather_conditions_column_test.dart`; `query_labels_test.dart`; `dive_field_formatter_test.dart`

- [ ] **Step 1: Failing tests:** against a seeded db with dives A {fog}, B {fog, storm}, C {storm}, D none (null): `eq fog finds A and B`; `neq skips dives with no set` (`!= fog` finds C only, not D); `in (haze, storm) finds B and C`; `:none finds D`; `cell menu on B offers with and without fog and storm`.
- [ ] **Step 2–4:** Run (FAIL), implement, run (PASS).
- [ ] **Step 5:** Commit `feat(dive-log): filter dives by weather conditions`.

### Task 7: Insights card

**Files:**
- Modify: `lib/features/insights/data/repositories/insights_repository_conditions.dart` (select `weather_conditions`), `insights/domain/conditions/conditions_row.dart` (decoded set), `conditions_stats.dart` (a `CategoryStat<WeatherCondition>` counting each member), `insights/presentation/widgets/conditions/surface_weather_group.dart` (card after precipitation, hidden when empty, colours from theme per ui-conventions)
- Modify: ARB `insights_conditions_weatherConditions_title`, `_subtitle` (says a dive counts under each of its conditions)
- Test: existing conditions stats test file plus `surface_weather_group` widget test

- [ ] **Step 1: Failing tests:** `a dive with fog and storm counts once under each`; `card hidden with no conditions in range`.
- [ ] **Step 2–4:** Run (FAIL), implement, run (PASS).
- [ ] **Step 5:** Commit `feat(insights): weather conditions card`.

### Task 8: Exports, imports and agent access

**Files:**
- CSV: `lib/core/services/export/csv/dive_csv_columns.dart`, `csv_dives_writer.dart`, `codec/submersion_csv_signatures.dart`, `universal_import/data/parsers/submersion_csv/submersion_dives_csv_parser.dart` (names joined with `;`)
- UDDF: `uddf_export_builders.dart` (one `<weathercondition>` per value next to `cloudcover`), `uddf_shared_dive_writer.dart`, `uddf_full_import_service.dart`, `dive_import/data/services/uddf_entity_importer.dart`
- Excel `excel_export_service.dart`, PDF `pdf_template_detailed.dart`
- Table editor: `table_editor/entities/dive_table_editor_columns.dart`, `dive_table_editor_entity.dart`
- Agent: `agent_access/data/documents/dive_document.dart`, `data/writes/families/dive_weather_fields.dart` (+ coverage list per `agent_write_coverage_test`)
- Test: new `test/core/services/export/uddf/uddf_weather_conditions_round_trip_test.dart`, CSV round-trip test, `column_round_trip_test.dart`, `dive_table_editor_entity_test.dart`, agent coverage test

- [ ] **Step 1: Failing tests:** `UDDF round trip keeps {haze, thunderstorm}`; `CSV round trip keeps {fog, storm}`; `CSV ignores an unknown name`; table editor round trip.
- [ ] **Step 2–4:** Run (FAIL), implement, run (PASS).
- [ ] **Step 5:** Commit `feat(dive-log): export and import weather conditions`.

### Task 9: Diving Log weather mapping

**Files:**
- Create: `lib/features/universal_import/data/services/divinglog_weather_values.dart`: `DivingLogWeather divingLogWeather(String? raw)` returning a record `({CloudCover? cloudCover, Precipitation? precipitation, Set<WeatherCondition> conditions, String? leftoverText})`
- Modify: `divinglog_dive_fields.dart` line 47 to use it (`cloudCover`, `precipitation` as names, `weatherConditions` as encoded string, `weatherDescription` only when `leftoverText != null`); make sure the import's dive map key `weatherConditions` reaches the entity (follow `cloudCover` through the universal import mapper)
- Test: new `test/features/universal_import/data/services/divinglog_weather_values_test.dart`; update `divinglog_sqlite_details_test.dart` line 51 (`'Regen'` now gives precipitation rain, no description)

Word table: the spec's starting table, matched after `trim().toLowerCase()`; split on `[,/;+]`.

- [ ] **Step 1: Failing tests:** `Nebel gives fog only`; `Gewitter gives thunderstorm`; `Sunny gives clear`; `bewölkt, Regen gives mostlyCloudy and rain`; `sunny, cloudy keeps the first cloud cover`; `mixed value keeps the text` (`Regen, windig` gives rain and leftover `Regen, windig`); `unknown word gives text only`; `blank gives nothing`.
- [ ] **Step 2–4:** Run (FAIL), implement, run (PASS).
- [ ] **Step 5:** Commit `feat(universal-import): map Diving Log weather words`.

### Task 10: Final checks

- [ ] `dart format .`, `flutter analyze` clean.
- [ ] `test/architecture/` guards are run by the pre-push hook; do not run the folder by hand.
- [ ] After screenshots (dive editor chips, dive detail row, Insights card), light and dark, phone and desktop.
