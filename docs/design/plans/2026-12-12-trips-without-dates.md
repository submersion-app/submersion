# Trips without dates Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline in this session. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A trip can have no dates (both or neither), listed in its own "Not dated yet" section, with every date reader making a deliberate choice for it.

**Architecture:** `trips.start_date`/`end_date` become nullable (schema v442, table rebuild through the existing `_dropNotNullByRebuild` helper) and `Trip.startDate`/`endDate` become `DateTime?`, so the compiler finds every Dart reader. Raw SQL readers are swept by grep. A convergent repair dates any undated trip that has dives; checklist items keep their template offset so they get due dates once the trip is dated.

**Tech Stack:** Flutter, Drift (SQLite), Riverpod, flutter_test, ARB l10n (12 locales).

**Spec:** `docs/design/specs/2026-12-12-trips-without-dates.md`

## Global Constraints

- Schema version 442 (`currentSchemaVersion` 441 to 442). Planned as 440; main then took 439 (#5653), 440 (#5543) and 441 (#5578), and #5647 claims 438. Append 442 to `migrationVersions`.
- `minimumCompatibleSchemaVersion` 433 to 442, with a doc paragraph in the existing style.
- Both or neither: a trip has both dates or none, never one.
- No placeholder dates anywhere, in storage or in memory.
- Trip dates stay in their current frame (local midnight epoch ms, as `tripFromRow` decodes them); dives stay wall-clock-as-UTC.
- New strings in all 12 ARB files, inserted next to a neighbouring key of the same feature group; regenerate with `flutter gen-l10n`.
- UI values from `docs/developer/ui-conventions.md`; no literal colours or spacing.
- No em-dash characters in code, comments, docs, commits.
- Run only the test files written or changed, by path; never a folder.

## Review Focus

1. A synced row from an older peer or a corrupt DB with exactly one date: must read as undated, not throw. Test in Task 2.
2. An undated trip and a dive on a day a dated trip also covers: `findTripForDate` returns the dated trip, never the undated one. Test in Task 2.
3. Clearing dates on a trip that has dives, from the editor: refused; from sync: the repair re-dates it from its dives. Tests in Tasks 7 and 8.
4. A diver with many undated trips and hundreds of dated ones in table view (no section headers): undated rows first, "Not set" in the date cell, no upcoming stripe. Test in Task 5.
5. A Submersion UDDF backup with an undated trip and no dives on it, restored: stays undated, not dated on import day. Test in Task 10.

---

### Task 1: Schema v442 and sync floor

**Files:**
- Modify: `lib/core/database/tables/trip_tables.dart` (`Trips.startDate`, `Trips.endDate` to `integer().nullable()()`; `TripChecklistItems` gains `IntColumn get dueOffsetDays => integer().nullable()();` with a doc line: days before the trip start, from the template, kept so an item applied to an undated trip gets its due date once dated)
- Create: `lib/core/database/migrations/helpers/undated_trip_migrations.dart` (part file, extension on the database like its neighbours)
- Modify: `lib/core/database/migrations/ladder/rungs_v340_onward.dart` (rung 442 after 441), `lib/core/database/database.dart` (version, floor, `migrationVersions`, part directive), `lib/core/database/migrations/before_open_table_backstops.dart` only if it asserts the trips shape
- Test: `test/core/database/migrations/undated_trips_migration_test.dart`

**Interfaces:**
- Produces: `Future<void> _assertTripDatesNullable()` = `_dropNotNullByRebuild('trips', const {'start_date': 'INTEGER', 'end_date': 'INTEGER'})`; `Future<void> _assertChecklistItemDueOffsetColumn()` (idempotent ADD COLUMN `due_offset_days INTEGER`).

- [ ] **Step 1: Write failing tests**: open a v437-shaped DB fixture (follow the nearest existing rung test for how fixtures are built), insert a trip and a checklist item, migrate; assert `PRAGMA table_info(trips)` reports `notnull = 0` for both date columns, the trip row's values are unchanged, an `INSERT` with NULL dates succeeds, the trips indexes and triggers listed in `sqlite_master` before the rung are all still present, a child row referencing the trip survives, and `trip_checklist_items` has `due_offset_days`. Run the rung twice: no error (idempotent).
- [ ] **Step 2: Run** `flutter test test/core/database/migrations/undated_trips_migration_test.dart`; expect FAIL.
- [ ] **Step 3: Implement** the helper, the rung (`if (from < 442) await _assertTripDatesNullable(); await _assertChecklistItemDueOffsetColumn(); await reportProgress();` with a comment naming #5287 and the claimed numbers), the table changes, the version and floor. `_dropNotNullByRebuild` is library-private to the database library; the new part file can call it.
- [ ] **Step 4: Regenerate** `dart run build_runner build --delete-conflicting-outputs` (unfiltered, in the background with a timeout); fix `tripFromRow`/`tripFromData` compile only as far as needed to build (Task 2 owns their behaviour).
- [ ] **Step 5: Run** the test; expect PASS. Also run any existing schema-version pin test that fails on the version bump (find with grep for `437` under `test/core/database`).
- [ ] **Step 6: Commit** `feat(trips): make trip dates nullable in schema v442`.

### Task 2: Nullable trip dates in the domain and repository

**Files:**
- Modify: `lib/features/trips/domain/entities/trip.dart`, `lib/features/trips/data/repositories/trip_row_mapper.dart`, `lib/features/trips/data/repositories/trip_repository.dart`, `lib/features/trips/data/repositories/trip_reads.dart`, `lib/features/trips/presentation/editing/trip_edit_fields.dart` (`TripDates` typedef)
- Test: `test/features/trips/domain/entities/trip_undated_test.dart`, `test/features/trips/data/repositories/trip_undated_repository_test.dart`

**Interfaces:**
- Produces: `DateTime? Trip.startDate`, `DateTime? Trip.endDate`; `bool get hasDates`; `int? get durationDays`; `Trip.copyWith({..., Object? startDate = _undefined, Object? endDate = _undefined})` (sentinel pattern already in the file, so `copyWith(startDate: null, endDate: null)` clears); `typedef TripDates = ({DateTime start, DateTime end})` unchanged, field type becomes `EditField<Trip, TripDates?>`.

- [ ] **Step 1: Write failing tests**: `Trip(... startDate: null, endDate: null).hasDates == false`, `durationDays == null`, `isInProgress == false`, `isUpcoming == false`, `endsBefore(today) == false`; constructor with one date throws `AssertionError`; `copyWith(startDate: null, endDate: null)` clears; `tripFromData({..., 'start_date': 5, 'end_date': null})` yields an undated trip (one date read as none); repository round trip of an undated trip; `findTripForDate` on a day covered by a dated trip, with an undated trip also present, returns the dated one; with only an undated trip, returns null; `createTrip` and `updateTrip` with one date throw `ArgumentError`.
- [ ] **Step 2: Run** both files; expect FAIL.
- [ ] **Step 3: Implement**. Date getters return the neutral values above when `!hasDates`. Mappers read both or neither. Repository writes guard both-or-neither. Keep `TripDates` non-null inside; the field's value is `TripDates?`.
- [ ] **Step 4: Run** both files; expect PASS.
- [ ] **Step 5: `flutter analyze`** now lists every Dart reader. Do not fix them here beyond the files above; Tasks 3 to 7 own them. Commit only once the tree analyzes clean, so commit Task 2 together with Task 3 if needed.

### Task 3: Dart readers outside the trips feature

Every site `flutter analyze` flags outside `lib/features/trips/`, with the spec table's behaviour:

| File | Change |
| --- | --- |
| `lib/features/dashboard/presentation/panels/next_trip_panel.dart`, `.../providers/gauge_providers.dart` | Skip undated trips |
| `lib/features/notifications/data/services/notification_scheduler.dart` | No reminders for undated; cancel existing ones for a trip now undated |
| `lib/features/safety/presentation/providers/flight_window_providers.dart` | Untouched if it only uses `findTripForDate`; else skip undated |
| `lib/features/equipment/presentation/providers/equipment_providers.dart` | Treat undated as no date |
| `lib/features/dive_sites/data/repositories/site_area_anchor_repository.dart` | Skip undated |
| `lib/features/dive_log/presentation/widgets/dive_detail/editing/dive_details_trip_rows.dart` and the dive trip picker (`trip_picker.dart`, `trip_picker_sheet.dart`) | Undated trips not offered |
| `lib/features/dive_log/data/repositories/dive_repository_impl.dart` (5450, 5900) | Map nullable through |
| `lib/core/services/export/csv/csv_export_service.dart` | Empty date cells |
| `lib/core/services/export/pdf/pdf_export_service.dart` | "Dates not set" (l10n key from Task 5, or the PDF's own string table if it has one) |
| `lib/features/agent_access/**` trip records, documents, writes, rules, day and checklist writes | Dates null in output; trip create without dates allowed; day writes on an undated trip refused with message `Trip has no dates; set its dates before adding days.` |
| `lib/features/agent_access/data/resources/sql_column_notes.generated.dart` | Regenerate with its generator; note says trips may be undated |
| `lib/features/import_wizard/domain/services/review_trip_names.dart`, `lib/features/universal_import/data/services/divinglog_reference_mapper.dart` | Keep dated behaviour; only adapt types |
| `lib/features/checklists/**` | Types only here; behaviour in Task 9 |

- [ ] **Step 1: Write failing tests** for the behaviour rows (not the type-only rows): next-trip panel provider ignores an undated trip; notification scheduler schedules none for an undated trip; trip picker list excludes undated; CSV row for an undated trip has empty start and end cells; agent trip document returns `start_date: null`; agent day write on an undated trip returns the refusal message. Put each in the existing test file for that unit where one exists (grep `test/` for the class name), else a new `*_undated_test.dart` beside it.
- [ ] **Step 2: Run** those files; expect FAIL.
- [ ] **Step 3: Implement** each row.
- [ ] **Step 4: Run** those files; expect PASS. `flutter analyze` clean outside `lib/features/trips/presentation`.
- [ ] **Step 5: Commit** `feat(trips): handle undated trips outside the trips feature`.

### Task 4: Raw SQL readers

**Files:** each of `agent_access/data/records/families/trip_records.dart`, `agent_access/data/documents/trip_documents.dart`, `trips/query/trip_query_entity.dart`, `global_search/data/global_search_sources.dart`, `connections/data/connections_reader.dart`, `connections/data/connections_node_sql.dart`, `courses/data/dive_course_links.dart`, `divers/data/repositories/profile_hides_repository.dart`, `documents/data/repositories/document_owner_options_repository.dart`, `weather/data/services/weather_service.dart`, `marine_life/data/repositories/species_facts_repository.dart`, `trips/data/repositories/side_trip_repository.dart`, and any other hit of `grep -rn "start_date\|end_date" lib --include=*.dart` that reads `trips` (ignore `.g.dart`, migrations, and other tables' own `start_date` columns such as courses).

- [ ] **Step 1: Write failing tests** for the query language and global search: `trip_query_entity` date filter `start after 2020-01-01` excludes an undated trip, and sort by start puts undated last in both directions; global search lists an undated trip by name with no date text.
- [ ] **Step 2: Run**; expect FAIL.
- [ ] **Step 3: Implement**: every `ORDER BY start_date` becomes `ORDER BY start_date IS NULL, start_date` (same for DESC: `start_date IS NULL, start_date DESC`); every row-to-string that formats a trip date tolerates NULL; range comparisons stay (NULL never matches).
- [ ] **Step 4: Run**; expect PASS.
- [ ] **Step 5: Commit** `feat(trips): order and show undated trips in SQL readers`.

### Task 5: Trip list section and strings

**Files:**
- Modify: `lib/features/trips/presentation/widgets/trip_list_content.dart` (sectioning near line 839), `lib/features/trips/presentation/helpers/trip_list_rows.dart` (side-trip sort), `compact_trip_list_tile.dart`, `dense_trip_list_tile.dart`, the table view's date column, `upcoming_trip_stripe.dart`, `upcoming_trip_banner.dart`
- Modify: all 12 `lib/l10n/arb/app_*.arb`
- Test: `test/features/trips/presentation/widgets/trip_list_undated_test.dart`, `test/features/trips/presentation/helpers/trip_list_rows_test.dart` (extend)

**Interfaces:**
- Produces l10n keys (English): `trips_list_undatedSection` "Not dated yet"; `trips_datesNotSet` "Dates not set"; `trips_table_datesNotSetCell` "Not set"; `trips_edit_clearDates` "Clear dates"; `trips_edit_clearDatesRefused` "This trip has dives, so it keeps its dates. Move or remove its dives first."; `trips_edit_datesLabel` "Dates"; `trips_dives_undatedEmpty` "Set the trip's dates to add dives"; `trips_dives_undatedEmptyAction` "Set dates"; `trips_itinerary_undatedEmpty` "Set the trip's dates to plan its days". Translate into each locale.
- Produces `List<List<TripListRow>> undatedGroups` ordering: name case-insensitive, then `createdAt`.

- [ ] **Step 1: Write failing tests**: with one undated, one upcoming, one past trip the list shows headers in order "Not dated yet", "Upcoming", "Past", and the undated row shows "Dates not set"; with only undated trips, only that header; side-trip sort with an undated child puts it after dated children; table view lists undated rows first with "Not set" and no upcoming stripe; 30 undated plus 300 dated trips build without overflow at phone width (375) and desktop width (1280).
- [ ] **Step 2: Run**; expect FAIL.
- [ ] **Step 3: Implement**; add ARB keys in all locales; `flutter gen-l10n`.
- [ ] **Step 4: Run**; expect PASS.
- [ ] **Step 5: Commit** `feat(trips): list undated trips in their own section`.

### Task 6: Trip detail for an undated trip

**Files:** `trip_detail_page.dart` header, `trip_dives_tab.dart`, `trip_itinerary_tab.dart`, `trip_day_map_page.dart` entry points, weather widgets under `widgets/day`, `trip_overview_tab.dart` (fill forecast, scrubber margin, return-flight countdown), `trip_summary_widget.dart`, `trip_date_stretch_message.dart`, `trip_fill_forecast_providers.dart`, `scrubber_margin_providers.dart`, `side_trips` containment helpers.
- Test: `test/features/trips/presentation/pages/trip_detail_undated_test.dart`

- [ ] **Step 1: Write failing tests**: header shows "Dates not set"; Dives tab shows `trips_dives_undatedEmpty` and a "Set dates" button that opens the header card editor, and no candidate-dive list; Itinerary tab shows `trips_itinerary_undatedEmpty`; no weather row, no countdown; costs and site wishes cards still render; fill forecast hides its date-derived line.
- [ ] **Step 2: Run**; expect FAIL.
- [ ] **Step 3: Implement**.
- [ ] **Step 4: Run**; expect PASS.
- [ ] **Step 5: Commit** `feat(trips): show an undated trip's detail without dates`.

### Task 7: Header card editor

**Files:** `lib/features/trips/presentation/editing/trip_header_card_editor.dart`, `trip_new_sitting.dart` (unchanged default, check types), `trip_sitting_host.dart` (`askDivesInDates` skipped when saved undated), `tripStartPicked`/`tripTypePicked` helpers.
- Test: `test/features/trips/presentation/editing/trip_header_undated_test.dart`

**Interfaces:**
- Consumes: `tripDatesField` as `EditField<Trip, TripDates?>`; a dive count for the trip (use the existing provider the Dives tab reads).

- [ ] **Step 1: Write failing tests**: dated trip with no dives shows "Clear dates"; tapping it sets the field to null, Start/End tiles become one "Dates: Not set" tile, return flight row hidden; tapping that tile and picking a day sets start to that day and end to start (as a new trip seeds), both tiles return; dated trip with dives: tapping "Clear dates" shows `trips_edit_clearDatesRefused` and the field keeps its value; changing trip type on an undated trip keeps it undated; saving an undated new trip does not show the dives-in-dates dialog.
- [ ] **Step 2: Run**; expect FAIL.
- [ ] **Step 3: Implement**.
- [ ] **Step 4: Run**; expect PASS.
- [ ] **Step 5: Commit** `feat(trips): clear and set a trip's dates in the editor`.

### Task 8: Dives win repair

**Files:**
- Create: `lib/core/database/undated_trip_dive_repair.dart`
- Modify: `lib/core/services/sync/sync_service.dart` (`_repairLegacyPeerRows`, beside `repairLastServiceDates`), each write path that sets `dives.trip_id` (find with `grep -rn "tripId: Value\|trip_id" lib --include=*.dart` in dive and trip repositories, bulk edit, agent dive writes)
- Test: `test/core/database/undated_trip_dive_repair_test.dart`

**Interfaces:**
- Produces: `Future<int> repairUndatedTripsWithDives(DatabaseConnectionUser db, {Iterable<String>? tripIds})` returning rows rewritten. Doc comment in the style of `repairLastServiceDates`: convergent, sync stamp not moved, every device computes the same dates.

- [ ] **Step 1: Write failing tests**: undated trip with dives at wall-clock 2027-03-03 22:00 and 2027-03-07 06:00 (wall-clock-as-UTC) gets `start_date` = local midnight 2027-03-03 and `end_date` = local midnight 2027-03-07, `hlc` and `updated_at` unchanged, return 1; dated trip untouched; undated trip without dives untouched; second run returns 0; `tripIds` limits the scan. Run under `TZ=Australia/Sydney` as well as the default (CI runs Sydney).
- [ ] **Step 2: Run**; expect FAIL.
- [ ] **Step 3: Implement** in Dart (select undated trips joined to MIN/MAX `dive_date_time`, compute local midnight from the UTC components, update), then call it from the sync repair hook (notify `trips` table on > 0) and after each dive write that sets a trip id.
- [ ] **Step 4: Run**; expect PASS.
- [ ] **Step 5: Commit** `feat(trips): date an undated trip from its dives`.

### Task 9: Checklist offsets

**Files:** `lib/features/checklists/domain/services/checklist_rows.dart` (`tripStart` becomes `DateTime?`; item gets `dueOffsetDays: offset`; `dueDate` null when `tripStart` null), the `TripChecklistItem` domain entity and its mapper, `trip_checklist_repository.dart` (apply at line ~580, and a new `Future<int> fillDueDatesFromOffsets(String tripId, DateTime tripStart)`), `trip_checklists_sitting.dart:513`, the trip save path that sets dates (call fill when a trip goes from undated to dated), sync serializer for the new column if checklist items are serialized field by field.
- Test: extend `test/features/checklists/domain/services/checklist_rows_test.dart`; `test/features/checklists/data/repositories/trip_checklist_due_offset_test.dart`

- [ ] **Step 1: Write failing tests**: applying a template item with offset 60 to an undated trip stores `dueOffsetDays 60`, `dueDate null`; to a trip starting 2027-03-03 stores `dueDate` 2027-01-02 and `dueOffsetDays 60`; `fillDueDatesFromOffsets` fills only items with an offset and no due date, leaves hand-set due dates alone, returns the count; setting an undated trip's dates in the editor fills them; the column round-trips through sync JSON.
- [ ] **Step 2: Run**; expect FAIL.
- [ ] **Step 3: Implement**.
- [ ] **Step 4: Run**; expect PASS.
- [ ] **Step 5: Commit** `feat(checklists): keep template offsets for undated trips`.

### Task 10: UDDF round trip

**Files:** `lib/core/services/export/uddf/uddf_full_export_service.dart` (omit `dateoftrip` when undated), `uddf_export_builders.dart` (`tripextended` includes undated trips and writes `<datesnotset>true</datesnotset>`), `uddf_import_parsers.dart` (`parseTripExtended` sets `trip['datesNotSet'] = true`), `uddf_full_import_service.dart` (`_applyTripDateRanges` skips marked trips), `lib/features/dive_import/data/services/uddf_entity_importer.dart` (~1078: marked trip stays undated; unmarked keeps the `?? now` fallback), `review_trip_names.dart` (marked trip shows "Dates not set").
- Test: `test/core/services/export/uddf/uddf_undated_trip_round_trip_test.dart`

- [ ] **Step 1: Write failing tests**: export an undated trip with no dives, import it: trip has no dates; same trip with a dive assigned in the file still imports undated and then the Task 8 repair (if run by the import) dates it from the dive; a Subsurface-style `divetrip` with no dates and no marker still takes dates from its dives as today.
- [ ] **Step 2: Run**; expect FAIL.
- [ ] **Step 3: Implement**.
- [ ] **Step 4: Run**; expect PASS.
- [ ] **Step 5: Commit** `feat(trips): keep an undated trip undated through UDDF`.

### Task 11: Final sweep

- [ ] **Step 1:** `grep -rn "start_date\|end_date" lib --include=*.dart | grep -v "\.g\.dart"` and `grep -rn "\.startDate!\|\.endDate!" lib`: every trips hit has a deliberate undated branch; no `!` on a trip date outside a `hasDates` guard.
- [ ] **Step 2:** `dart format .`, `flutter analyze` clean.
- [ ] **Step 3:** run the test files from Tasks 1 to 10 by path.
- [ ] **Step 4:** commit any sweep fixes `fix(trips): cover remaining undated trip readers`.
