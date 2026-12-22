# Swell Range Input Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline in one session. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Let a diver log waves as None / Small / Medium / High (saved as the metres the band covers) or as a precise height, everywhere swell is read.

**Architecture:** Copy the visibility range design (#3226): two nullable range columns beside `swell_height`, a one-shape write rule in the repository, fixed sea-state bands in a small domain module, a Range | Precise row in the Conditions card and bulk edit, and range-aware readers (display, Insights, query field, CSV/Excel, UDDF, merge, sync).

**Tech Stack:** Flutter, Drift, Riverpod, flutter_test.

**Spec:** `docs/design/specs/2026-12-07-swell-range-input-design.md`

## Global Constraints

- Band edges in metres, low inclusive, high exclusive: None `[null, 0.1)`, Small `[0.1, 0.5)`, Medium `[0.5, 1.25)`, High `[1.25, null)`.
- A typed number is banded **as shown**: round to one decimal in the diver's depth unit, compare with the edges converted to that unit and rounded the same way.
- Schema v425 adds `dives.swell_min_meters` and `dives.swell_max_meters` (REAL, nullable). No backfill.
- One shape per dive: a non-null `swell_height` writes both range columns as `Value(null)`.
- Field label stays "Swell height". New device default input mode for swell is Range.
- Strings go in all 12 ARB files; run `flutter gen-l10n` after editing.
- Tables in `lib/core/database/tables/`, rungs in `migrations/`, never in `database.dart`; the beforeOpen backstop goes in `before_open_child_columns.dart` (`before_open.dart` is at the 800-line guard).
- No em-dashes anywhere. No file over 800 lines.
- Run only the test files you changed, by path.

## Review Focus

1. A feet diver typing a value that sits on an edge after conversion (4.1 ft, 1.6 ft): the word must match the chip caption. Pinned in Task 1.
2. A rule action or agent write that sets a number on a range dive: the range must clear. Pinned in Task 2 (repository write paths).
3. An older peer's sync payload with neither range column, and a row carrying both shapes: reads as precise. Pinned in Task 2.
4. An imported range that crosses an edge (CSV, UDDF): shown as the range alone, Insights "Spans bands", never matches a chip. Pinned in Tasks 4, 7, 9.
5. Re-saving a dive for its notes must not rewrite its swell (the row only writes when touched). Pinned in Task 5.

---

### Task 1: Domain: shared metre range and swell bands

**Files:**
- Create: `lib/core/domain/ranges/metre_range.dart` (the body of today's `VisibilityRange`, renamed `MetreRange`)
- Modify: `lib/core/domain/visibility/visibility_range.dart` (becomes `typedef VisibilityRange = MetreRange;` plus an export)
- Create: `lib/core/domain/swell/swell_band.dart`
- Test: `test/core/domain/swell/swell_band_test.dart`; `test/core/domain/visibility/visibility_range_test.dart` must still pass unchanged

**Interfaces:**
- Produces: `class MetreRange` (same API as `VisibilityRange`: `minM`, `maxM`, `fromColumns`, `tryParse`, `copyWith`, `compareTo`, `==`).
- Produces: `enum SwellBand { none, small, medium, high }` with `MetreRange get range`.
- Produces: `SwellBand swellBandForShown(double meters, DepthUnit unit)`.
- Produces: `SwellBand? swellBandForRange(MetreRange range)` (wholly containing band, or null) and `SwellBand? swellBandMatching(MetreRange range)` (exact equality).

- [ ] **Step 1: Write failing tests** `swell_band_test.dart`:
  - `SwellBand.medium.range == const MetreRange(minM: 0.5, maxM: 1.25)`; `none.range == MetreRange(maxM: 0.1)`; `high.range == MetreRange(minM: 1.25)`.
  - metres: `swellBandForShown(0, meters) == none`, `0.05 -> small` (shown 0.1), `0.04 -> none`, `0.5 -> medium`, `0.44 -> small`, `1.25 -> high`, `1.2 -> medium`.
  - feet: `swellBandForShown(1.2497, feet) == high` (4.1 ft), `swellBandForShown(0.488, feet) == medium` (1.6 ft), `swellBandForShown(0.03, feet) == none`.
  - `swellBandForRange(MetreRange(minM: 0.6, maxM: 1.0)) == medium`; `(minM: 0.3, maxM: 0.8) == null`; `(minM: 2) == high`.
  - `swellBandMatching(SwellBand.small.range) == small`; `swellBandMatching(MetreRange(minM: 0.6, maxM: 1.0)) == null`.
- [ ] **Step 2: Run** `flutter test test/core/domain/swell/swell_band_test.dart`; expect compile failure.
- [ ] **Step 3: Implement.** Move the class, keep `VisibilityRange` as a typedef so no caller changes. Banding: `shown(x) = (x * 10).round() / 10` applied to `DepthUnit.meters.convert(meters, unit)` and to each converted edge; first band whose shown edge `<=` shown value, from High down.
- [ ] **Step 4: Run** both test files; expect PASS.
- [ ] **Step 5: Commit** `feat(dive-log): swell bands and a shared metre range`.

### Task 2: Schema v425, entity and the one-shape write

**Files:**
- Modify: `lib/core/database/tables/dive_tables.dart` (two columns after `swellHeight`, doc comments as visibility's)
- Modify: `lib/core/database/migrations/helpers/dive_migrations.dart` (`_assertSwellRangeColumns`)
- Modify: `lib/core/database/migrations/ladder/rungs_v340_onward.dart` (v425 rung), `before_open_child_columns.dart` (backstop), `lib/core/database/database.dart` (`currentSchemaVersion = 425` only)
- Modify: `lib/features/dive_log/domain/entities/dive.dart` (`swellMinMeters`, `swellMaxMeters`, `clearSwellMinMeters`, `clearSwellMaxMeters`, `MetreRange? get swellRange`, props)
- Modify: `lib/features/dive_log/data/repositories/dive_repository_impl.dart` (every companion that sets `swellHeight`, and both row mappers)
- Test: `test/core/database/migration_v425_swell_range_test.dart` (copy `migration_v278_visibility_range_test.dart`), `test/features/dive_log/data/repositories/dive_repository_swell_range_test.dart`

**Interfaces:**
- Produces: `Dive.swellMinMeters`, `Dive.swellMaxMeters`, `Dive.swellRange`.

- [ ] **Step 1: Failing tests.** Migration: a v421 database gains both columns; running the assert twice is harmless. Repository: create a dive with a range, read back the range; update it with `swellHeight: 0.8` and both range fields still set on the entity, read back `swellHeight == 0.8` and both range columns null; insert with both shapes set, the range columns are null; a dive written with neither keeps nothing; `Dive.swellRange` is null when both are null.
- [ ] **Step 2: Run** both files; expect FAIL.
- [ ] **Step 3: Implement.** Column, rung (`if (from < 425) await _assertSwellRangeColumns(); if (from < 425) await reportProgress();`), backstop, entity, repository `Value(dive.swellHeight == null ? dive.swellMinMeters : null)` pattern on every write path. Run `dart run build_runner build --delete-conflicting-outputs` in the background.
- [ ] **Step 4: Run** both files; expect PASS.
- [ ] **Step 5: Commit** `feat(dive-log): store a swell range (schema v425)`.

### Task 3: Merge, mirror, fill, conflicts, sync, agent access

**Files:**
- Modify: `dive_merge_builder.dart`, `dive_mirror_fields.dart`, `dive_consolidation_field_fill.dart`, `dive_fill_if_empty_repository.dart`, `planned_dive_fill_fields.dart`, `settings/presentation/conflicts/catalogue/dive_log_fields.dart`, `insights/presentation/providers/dive_deco_status_providers.dart` (denylist), `agent_access/data/documents/dive_document.dart`, `agent_access/data/writes/families/dive_writes.dart`; regenerate `sql_column_notes.generated.dart` with its tool.
- Test: the existing test file of each modified unit (find with `grep -rl visibilityMinMeters test/`), plus a sync hydration test beside visibility's.

- [ ] **Step 1: Failing tests,** one per unit, each the visibility-range test of that unit with swell names: merge takes the first precise, else the first range, never mixes; mirror and conflict catalogue list the two columns with `swellHeight` as one field; fill-if-empty fills a range only when all three are empty; a pre-v425 sync payload hydrates both as null; the agent document shows the range and the write family accepts one.
- [ ] **Step 2: Run** them; expect FAIL.
- [ ] **Step 3: Implement** each by mirroring its visibility handling.
- [ ] **Step 4: Run;** expect PASS.
- [ ] **Step 5: Commit** `feat(dive-log): carry the swell range through merge, sync and agent access`.

### Task 4: Display

**Files:**
- Create: `lib/features/dive_log/presentation/formatters/swell_display.dart`
- Modify: ARB files (`enum_swellBand_none/small/medium/high`: "None", "Small", "Medium", "High"), `dive_detail_environment_section.dart`, `dive_detail_section_gates.dart`, `lib/core/constants/dive_field_formatter.dart`, `dive_field_extractor.dart`, `pdf_template_detailed.dart`, `table_editor/entities/dive_table_editor_columns.dart` and `dive_table_editor_entity.dart`
- Test: `test/features/dive_log/presentation/formatters/swell_display_test.dart`, plus the existing tests of the detail section, field formatter and table editor columns

**Interfaces:**
- Produces: `String swellBandName(SwellBand band, AppLocalizations l10n)`, `String formatSwellRange(MetreRange range, AppLocalizations l10n, UnitFormatter units)` (reuses `visibility_range_between/under/atLeast`, one decimal), `String? formatDiveSwell({required Dive dive, required AppLocalizations l10n, required UnitFormatter units})`.

- [ ] **Step 1: Failing tests:** `0.8 m · Medium`; range `0.5-1.25 m · Medium`; `under 0.1 m · None`; `1.25 m+ · High`; feet `1.6-4.1 ft · Medium`; crossing range `0.3-0.8 m` with no word; null for no swell; precise wins when both are set. Detail section shows the range and its gate counts a range dive. Field formatter compact cell for a range; table editor cell shows a range read-only.
- [ ] **Step 2: Run;** FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run;** PASS.
- [ ] **Step 5: Commit** `feat(dive-log): show a swell range with its band`.

### Task 5: Conditions card Range | Precise row

**Files:**
- Create: `lib/features/dive_log/presentation/widgets/swell_input/swell_entry.dart` (`SwellInputMode { range, precise }`, `StoredSwell { meters, range }` with `of(Dive)`, `isEmpty`, `naturalMode`, `modeToRemember`)
- Create: `lib/features/dive_log/presentation/widgets/swell_input/swell_input.dart` (`SwellInput`, built like `VisibilityInput` with `SwellBand` chips and the existing `diveLog_edit_visibility_modeRange/Precise` labels)
- Create: `lib/features/dive_log/presentation/providers/swell_input_mode_provider.dart` (key `dive_edit_swell_input_mode`, default `SwellInputMode.range`)
- Create: `lib/features/dive_log/presentation/widgets/dive_detail/editing/dive_swell_row.dart` (`DiveSwellRow`, built like `DiveVisibilityRow`)
- Modify: `dive_environment_fields.dart` (`diveSwellField = EditField<Dive, StoredSwell>` replaces `diveSwellHeightField`), `dive_environment_card_editor.dart`, every other reference to `diveSwellHeightField` (`dive_sitting_follow_up.dart` if present)
- Test: `test/features/dive_log/presentation/widgets/swell_input/swell_entry_test.dart`, `.../editing/dive_swell_row_test.dart`, update `dive_environment_card_test.dart` and `dive_environment_fields_test.dart`

- [ ] **Step 1: Failing tests:** chip pick sets `StoredSwell(range: SwellBand.medium.range)`; re-tap clears; mode switch alone changes nothing in the sitting; precise dive opens Precise, range dive opens Range, empty dive opens the remembered mode and Range on first use; typing `2.6` in feet stores about 0.79 m and the caption reads Medium; the shown number left untouched keeps the stored metres; emptying the number on a dive saved with a range restores the range; an untouched row leaves the dive unchanged on save.
- [ ] **Step 2: Run;** FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run;** PASS.
- [ ] **Step 5: Commit** `feat(dive-log): pick a swell band in the Conditions card`.

### Task 6: Bulk edit

**Files:**
- Modify: `bulk_dive_edit_page.dart`, `bulk_dive_edit_page_form.dart`, `bulk_dive_edit_page_save.dart`, `domain/bulk_edit/bulk_edit_field_set.dart`
- Test: `test/features/dive_log/presentation/pages/bulk_dive_edit_swell_test.dart`

- [ ] **Step 1: Failing tests:** with the Swell Height gate on, picking Small and saving writes Small's range to both dives and clears their numbers; Precise `0.7` writes the number and clears ranges; an empty value with the gate on clears all three.
- [ ] **Step 2: Run;** FAIL. **Step 3:** use `SwellInput` in the gated row, mirroring the bulk visibility control. **Step 4:** PASS. **Step 5: Commit** `feat(dive-log): bulk edit a swell band`.

### Task 7: Insights

**Files:**
- Modify: `insights_repository_conditions.dart` (select the two columns), `conditions_row.dart` (`swellMinMeters`, `swellMaxMeters`), `conditions_stats.dart` (`swellHeight` becomes `CategoryStat<SwellInsightBand>`), `condition_bands.dart` (remove `swellHeightBandEdges`), `water_movement_group.dart` (category card, band names, "Spans bands" only when non-empty), ARB (`insights_conditions_swell_spansBands`: "Spans bands")
- Create: `enum SwellInsightBand { none, small, medium, high, spansBands }` in `lib/features/insights/domain/conditions/swell_insight_band.dart`
- Test: `conditions_stats_test.dart` and `conditions_groups_test.dart` (existing)

- [ ] **Step 1: Failing tests:** precise 0.05 m counts Small, 1.2497 m in feet counts High; a Medium range counts Medium; a crossing range counts Spans bands; a dive with nothing is unrecorded; the card shows None/Small/Medium/High and hides Spans bands when empty.
- [ ] **Step 2: Run;** FAIL. **Step 3: Implement** with `swellBandForShown` / `swellBandForRange`. **Step 4:** PASS. **Step 5: Commit** `feat(insights): swell distribution by band`.

### Task 8: Query field and column filter

**Files:**
- Modify: `lib/features/dive_log/query/dive_query_entity.dart` (`_num('swell', '{r}.swell_height', dimension: FieldDimension.depth, displayDecimals: 1, sanity: (min: 0, max: 30), rangeSql: (low: '{r}.swell_min_meters', high: '{r}.swell_max_meters'), emptySql: all three IS NULL)`), `dive_column_filters.dart` (move `DiveField.swellHeight` from `kUnfilterableDiveColumns` to the map as `DiveColumnFilter('swell', DiveColumnFilterKind.<kind visibility uses>)`), field labels/strings the registry needs in ARB
- Test: the existing query entity and column filter tests, plus a rule-condition test beside visibility's

- [ ] **Step 1: Failing tests:** `swell >= 0.5` matches precise 0.8 and Medium's range, not Small's or a `[0.3, 0.8)` range; `swell <= 0.5` matches Small's range, not High's open range; `swell is empty` matches only a dive with nothing; the swell column header offers a filter; a rule condition `swell >= 0.5` matches a Medium dive.
- [ ] **Step 2: Run;** FAIL. **Step 3: Implement.** **Step 4:** PASS. **Step 5: Commit** `feat(dive-log): filter and search by swell`.

### Task 9: CSV and Excel

**Files:**
- Modify: `dive_csv_columns.dart` (`swellHeight = 'Swell Height (m)'`, `swellMin = 'Swell Min (m)'`, `swellMax = 'Swell Max (m)'`, placed after the current columns), `csv_dives_writer.dart`, `excel_export_service.dart`, `submersion_dives_csv_parser.dart`, `csv_import_parser.dart`, `universal_import/data/csv/extractors/dive_extractor.dart`, `built_in_presets.dart`
- Test: the existing CSV writer, Excel, Submersion CSV parser and preset tests

- [ ] **Step 1: Failing tests:** a precise dive writes Height and blank Min/Max; a range dive writes Min/Max and blank Height; feet units convert headers and values; parsing reads each back; a row with both keeps the height; an inverted range is dropped by `tryParse`.
- [ ] **Step 2: Run;** FAIL. **Step 3: Implement** by mirroring the visibility columns. **Step 4:** PASS. **Step 5: Commit** `feat(export): swell height and range in CSV and Excel`.

### Task 10: UDDF

**Files:**
- Create: `lib/core/services/export/uddf/uddf_swell_range.dart` (`UddfSwellRange`, section `swellranges`, as `UddfVisibilityRange`)
- Modify: the two UDDF writers (no `<swellheight>` for a range dive; write the block), `uddf_full_import_service.dart`, `uddf_entity_importer.dart`
- Test: `test/core/services/export/uddf/uddf_swell_range_test.dart` and the existing UDDF round-trip test

- [ ] **Step 1: Failing tests:** export of a range dive has no `swellheight` and one `swellranges` entry; import restores it; a precise dive round-trips as before; an unreadable entry is skipped.
- [ ] **Step 2: Run;** FAIL. **Step 3: Implement.** **Step 4:** PASS. **Step 5: Commit** `feat(export): swell range in UDDF backup`.
