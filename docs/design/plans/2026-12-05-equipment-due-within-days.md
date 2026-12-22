# Equipment service due within N days: implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline in this session. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A "Due within..." status chip on the equipment filter sheet that lists
overdue gear plus gear with a dated service clock due within N diver-chosen
days, with Explore's "due in the next N days" giving the same answer.

**Architecture:** The local service cache gains each item's soonest clock date;
a new number query field `serviceDueInDays` turns it into whole days from now
at query time; the filter state and Explore both lower to
`OR(serviceDue = overdue, serviceDueInDays <= N)` through one shared helper.

**Tech Stack:** Flutter, Riverpod, Drift (SQLite), the app's query language.

**Spec:** `docs/design/specs/2026-12-05-equipment-due-within-days-design.md`

## Global Constraints

- Schema version 416 (main holds 415; open work #5326 claims 412). The
  compatibility floor does not move.
- "Within N days" is whole 24-hour periods from now, truncated toward zero,
  matching `ServiceClockStatus.daysUntilDue` (`Duration.inDays`).
- Window range 1 to 3650 in the sheet; Explore keeps 0 to 3650. Presets 7, 14,
  30, 90. First selection defaults to 30.
- Every new string goes in all 12 ARB files (`lib/l10n/arb/`), then
  `flutter gen-l10n`. No em-dashes anywhere.
- Run only the test files named in a task, by path. Never a folder.
- `dart format .` and `flutter analyze` before each commit.

## Review Focus

1. An item whose worst clock is dive- or hour-based with a dated clock inside
   the window is listed (Task 2 pins it).
2. A cache row written before the upgrade (null `soonest_due_date`) is filled
   on the next evaluation even though severity and due date are unchanged
   (Task 2 pins it).
3. A clock due exactly N days out is listed; one due N days and 1 hour out is
   listed (truncation); N + 1 days is not (Task 3 pins it).
4. Saving the filter and reopening it the next day still means "from now", not
   a frozen date: the saved tree holds a number, never a `DateValue` (Task 4
   pins it).
5. Typing 0, 4000 or letters into the days field restores the window from
   before the edit and shows an inline error (Task 5 pins it); the last
   valid value is not kept, since 4000 typed key by key passes through 400.

---

### Task 1: Cache column `soonest_due_date` (schema v416)

**Files:**
- Modify: `lib/core/database/tables/equipment_service_status_tables.dart`
- Create: `lib/core/database/migrations/helpers/service_status_soonest_migrations.dart` (a `part of '../app_database_migrations.dart'`)
- Modify: `lib/core/database/migrations/app_database_migrations.dart` (add the `part`)
- Modify: `lib/core/database/migrations/ladder/rungs_v340_onward.dart` (v416 rung after v415)
- Modify: `lib/core/database/migrations/before_open_table_backstops.dart` (call next to `_assertEquipmentServiceStatusTable`)
- Modify: `lib/core/database/database.dart` (`currentSchemaVersion = 416`, add 416 to `migrationVersions` with a comment)
- Modify: `lib/features/agent_access/data/resources/sql_column_notes.generated.dart` via `dart run tool/generate_sql_column_notes.dart`
- Test: `test/core/database/migration_v416_service_soonest_due_test.dart`

**Interfaces:**
- Produces: column getter `IntColumn get soonestDueDate => integer().nullable()();`
  with doc "The earliest date trigger across all of the item's clocks, epoch
  ms, when any has one." SQL name `soonest_due_date`.
- Produces: `Future<void> _assertServiceStatusSoonestColumn()` on
  `AppDatabase`: `_addColumnIfMissing('equipment_service_status',
  'soonest_due_date', 'INTEGER')`, skipped when the table does not exist.

- [ ] **Step 1: Write the failing test** (pattern: `test/core/database/migration_v415_map_overlays_test.dart`)

Tests: `'v416 is in the ladder and keeps the floor'` (currentSchemaVersion >= 416,
migrationVersions contains 416, minimumCompatibleSchemaVersion is not 416);
`'upgrading from v415 adds a null soonest_due_date'` (fixture with `equipment`
and `equipment_service_status` without the column and one row; after open,
`SELECT soonest_due_date` returns null and the row's severity survives);
`'a database already carrying the column keeps its value'`.

- [ ] **Step 2: Run** `flutter test test/core/database/migration_v416_service_soonest_due_test.dart`; expect FAIL (416 not in ladder).
- [ ] **Step 3: Implement** the column, helper, rung, backstop and version bump; run `dart run build_runner build --delete-conflicting-outputs` in the background (never `--build-filter`), then the column notes generator.
- [ ] **Step 4: Run** the test; expect PASS. `flutter analyze`.
- [ ] **Step 5: Commit** `feat(equipment): cache each item's soonest service date`

### Task 2: The cache writes the soonest date

**Files:**
- Modify: `lib/features/equipment/data/repositories/equipment_service_status_repository.dart`
- Modify: `lib/features/equipment/presentation/providers/equipment_service_status_providers.dart`
- Modify: `lib/features/equipment/data/services/service_status_overlay.dart` (its builder of the same entry, line ~52)
- Test: `test/features/equipment/presentation/providers/equipment_service_status_cache_test.dart`

**Interfaces:**
- Produces: `typedef ServiceStatusEntry = ({String severity, int? dueDate, int? soonestDueDate});`
- Produces: `int? soonestDueDateMs(List<ServiceClockStatus> statuses)`, a top-level
  function in `equipment_service_status_providers.dart`: the minimum non-null
  `dueDate` in epoch ms, else null. Both entry builders call it.
- `replaceAll`'s change check compares `soonestDueDate` too; the insert writes it.

- [ ] **Step 1: Write the failing tests** in the cache test file:
  - `'the cache holds the soonest dated clock, not the worst one'`: add item
    `mixed` with a dive clock (`intervalDives: 1`, one dive linked after the
    anchor, so it is overdue on dives) and a date clock (`intervalDays: 30`,
    anchor 20 days ago). Read the cache row: `severity == 'overdue'`,
    `due_date` is null, `soonest_due_date` is the date clock's due instant
    (anchor + 30 days, epoch ms).
  - `'a row from before the upgrade gains its soonest date'`: write the row
    through `replaceAll` with the current severity and dueDate but
    `soonestDueDate: null`, run the cache provider, and expect the row's
    `soonest_due_date` to be set.
- [ ] **Step 2: Run** the file; expect FAIL (field missing).
- [ ] **Step 3: Implement** the typedef field, `soonestDueDateMs`, both builders and the repository compare/insert.
- [ ] **Step 4: Run** the file; expect PASS.
- [ ] **Step 5: Commit** `feat(equipment): write the soonest service date to the cache`

### Task 3: Query field `serviceDueInDays`

**Files:**
- Modify: `lib/features/equipment/query/equipment_query_entity.dart` (after `nextServiceDue`)
- Modify: `lib/features/query/presentation/query_label_lookup.dart` (new case)
- Modify: `lib/features/agent_access/data/resources/query_language_resource.dart` and `lib/features/agent_access/data/tools/query_tool.dart` only if they list the service fields by name (they mention `serviceDue and nextServiceDue`; add the new field to those sentences)
- Modify: all 12 ARB files: `query_equipment_serviceDueInDays` = "Service due in (days)" with an `@` description
- Test: `test/features/equipment/presentation/providers/equipment_service_status_cache_test.dart`

**Interfaces:**
- Produces: field key `serviceDueInDays`, `FieldType.number`, no unit dimension,
  `tables: [serviceStatusTable]`, `labelKey: 'query_equipment_serviceDueInDays'`.
- SQL (exact):
  `(SELECT (s.soonest_due_date - CAST(strftime('%s','now') AS INTEGER) * 1000) / 86400000 FROM $serviceStatusTable s WHERE s.equipment_id = {r}.id)`
  SQLite integer division truncates toward zero, as `Duration.inDays` does.
- `emptySql`: `NOT EXISTS (SELECT 1 FROM $serviceStatusTable s WHERE s.equipment_id = {r}.id AND s.soonest_due_date IS NOT NULL)`.

- [ ] **Step 1: Write the failing tests** (reuse `sqlIds`):
  - `'serviceDueInDays counts whole days to the soonest dated clock'`:
    items with date clocks due in 0 days + 2 hours, 14 days, 14 days + 1 hour,
    15 days, and one with no clock. `serviceDueInDays <= 14` returns the first
    three; `serviceDueInDays is empty` returns the clockless one.
  - `'serviceDueInDays agrees with daysUntilDue'`: for every evaluated clock in
    `equipmentWorstClockProvider`'s items with one date clock, the SQL value
    equals `status.daysUntilDue`.
- [ ] **Step 2: Run** the file; expect FAIL (unknown field).
- [ ] **Step 3: Implement** the field, label lookup case and ARB strings; `flutter gen-l10n`.
- [ ] **Step 4: Run** the file and `test/features/equipment/query/equipment_query_entity_test.dart`; expect PASS.
- [ ] **Step 5: Commit** `feat(equipment): query service due in days`

### Task 4: Filter state and lowering

**Files:**
- Create: `lib/features/equipment/query/service_due_within_query.dart`
- Modify: `lib/features/equipment/domain/models/equipment_filter_state.dart`
- Modify: `lib/features/equipment/query/equipment_filter_query.dart`
- Modify: `lib/features/equipment/presentation/providers/equipment_providers.dart` (`matchesServiceDue`)
- Modify: `lib/features/equipment/presentation/providers/equipment_query_providers.dart` (~line 98: carry the window)
- Modify: `lib/features/equipment/domain/models/service_due_filter_display.dart`
- Modify: all 12 ARB files (strings below)
- Test: `test/features/equipment/domain/models/equipment_filter_state_test.dart`, `test/features/equipment/query/equipment_filter_query_census_test.dart` (must pass unchanged), `test/features/equipment/query/service_due_within_query_test.dart` (new), `test/features/equipment/presentation/providers/equipment_query_providers_test.dart`

**Interfaces:**
- Produces in `service_due_within_query.dart`:
  - `const int kServiceDueWithinMinDays = 1;`, `const int kServiceDueWithinMaxDays = 3650;`,
    `const int kDefaultServiceDueWithinDays = 30;`, `const List<int> kServiceDueWithinPresets = [7, 14, 30, 90];`
  - `QueryNode serviceDueWithinNode(int days)` returning
    `OrNode([ConditionNode(FieldPath(['serviceDue']), QueryOp.eq, EnumValue('overdue')), ConditionNode(FieldPath(['serviceDueInDays']), QueryOp.lte, NumberValue(days))])`
    (use the `NumberValue` constructor the codebase uses for a plain count).
- Produces: `ServiceDueFilter.withinDays` (after `dueSoon`), and on
  `EquipmentFilterState` a field `final int? serviceDueWithinDays;` with:
  - an assert: non-null exactly when `serviceDue == ServiceDueFilter.withinDays`;
  - `copyWith({int? serviceDueWithinDays})`: kept while `serviceDue` stays
    `withinDays`, dropped (null) whenever the result's `serviceDue` is not
    `withinDays` (clearStatus, a status, allStatuses, another severity);
  - equality, `hashCode`, `toString` include it.
- `EquipmentFilterQuery._lower`: `ServiceDueFilter.withinDays => serviceDueWithinNode(serviceDueWithinDays!)`.
- `matchesServiceDue`: `ServiceDueFilter.withinDays => throw UnsupportedError('The windowed service-due view is a query, not a severity')`; doc says the family serves only the fixed severities.
- Display extension, `withinDays` cases take the window from the caller: add an
  optional `int? days` parameter to `localizedName`, `emptyStateFilterText` and
  `emptyStateSubtitle` (required for `withinDays`; callers pass
  `filter.serviceDueWithinDays`).
- ARB keys (English):
  - `equipment_list_filterServiceDueWithin`: "Due Within..." (the sheet chip, matching "Due Soon"'s case)
  - `equipment_list_filterServiceDueWithinDays`: `{count, plural, =1{Due within 1 day} other{Due within {count} days}}`
  - `equipment_list_emptyState_filterText_serviceDueWithin`: `{count, plural, =1{equipment due for service within 1 day} other{equipment due for service within {count} days}}`
  - `equipment_list_emptyState_serviceNoneDueWithin`: `{count, plural, =1{Nothing is overdue or due in the next day.} other{Nothing is overdue or due in the next {count} days.}}`
  - `equipment_filter_serviceDueWithin_title`: "Due within"
  - `equipment_filter_serviceDueWithin_presetDays`: `{count, plural, =1{1 day} other{{count} days}}`
  - `equipment_filter_serviceDueWithin_fieldLabel`: "Days"
  - `equipment_filter_serviceDueWithin_hint`: `{count, plural, =1{Overdue gear, plus anything with a date due in the next day.} other{Overdue gear, plus anything with a date due in the next {count} days.}}`
  - `equipment_filter_serviceDueWithin_error`: "Enter a whole number from 1 to 3650"

- [ ] **Step 1: Write the failing tests:**
  - state test: `'withinDays keeps its window through copyWith of another axis'`,
    `'choosing a status, all statuses or another severity drops the window'`,
    `'equality and hash include the window'`.
  - query test: `'withinDays lowers to overdue or due in at most N days'`
    (`toQuery()` contains `serviceDueWithinNode(14)`), and
    `'the saved query holds a number, not a date'` (walk `toSavedQuery()`:
    no `DateValue` or `DateRangeValue` anywhere, and a `NumberValue` of 14).
  - providers test: `equipmentStatusViewHasItemsProvider` for a withinDays
    filter answers for the windowed view (an item due in 20 days counts for 30,
    not for 7).
- [ ] **Step 2: Run** those files; expect FAIL.
- [ ] **Step 3: Implement** as above; ARB strings in all 12 locales; `flutter gen-l10n`.
- [ ] **Step 4: Run** the four test files plus `test/features/equipment/presentation/providers/service_due_severity_test.dart`; expect PASS.
- [ ] **Step 5: Commit** `feat(equipment): filter state for service due within N days`

### Task 5: Filter sheet, list chip and empty state

**Files:**
- Modify: `lib/features/equipment/presentation/widgets/equipment_filter_sheet.dart`
  (if it would pass 800 lines, put the Due within block in a new
  `lib/features/equipment/presentation/widgets/service_due_within_picker.dart`)
- Modify: `lib/features/equipment/presentation/widgets/equipment_list_content.dart` (~1190 active chip, ~1584 empty state: pass `days`)
- Test: `test/features/equipment/presentation/widgets/equipment_filter_sheet_test.dart`, `test/features/equipment/presentation/widgets/equipment_service_due_empty_state_test.dart`

**Interfaces:**
- Consumes Task 4's constants, `ServiceDueFilter.withinDays`, `serviceDueWithinDays`.
- Widget keys: chip `equipment_filter_status_serviceDueWithin` (via
  `_severityKey`), presets `equipment_filter_serviceDueWithin_preset_<n>`,
  field `equipment_filter_serviceDueWithin_field`.
- Sheet local state `int? _serviceDueWithinDays`, seeded from the filter;
  selecting the chip sets it to the last value used in this sheet, else
  `kDefaultServiceDueWithinDays`. The block (title, preset `ChoiceChip`s, a
  digits-only `TextField` with `TextInputType.number`, the hint line) shows only
  while the chip is selected. A preset sets the field text; a valid typed value
  selects the matching preset if any; an invalid one shows the error text on the
  field and keeps `_serviceDueWithinDays` at the last valid value. Styling from
  `docs/developer/ui-conventions.md` APIs, no literals.

- [ ] **Step 1: Write the failing widget tests:**
  - `'Due within opens at 30 days and applies the chosen preset'`: tap the
    chip, the 30 preset is selected; tap 14, apply; the filter is
    `serviceDue: withinDays, serviceDueWithinDays: 14`.
  - `'a typed window applies, an invalid one keeps the last valid value'`:
    enter 45, apply, window 45; reopen, enter 0 then 4000 then "ab": the error
    text shows, apply keeps 45.
  - `'the block hides when another status is chosen'`.
  - empty state: `'the windowed empty state names the window'` ("No ...
    equipment due for service within 14 days" and the subtitle).
  - active chip: label reads "Due within 14 days", and its clear action
    clears the status axis.
- [ ] **Step 2: Run** both files; expect FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** both files plus `test/features/equipment/presentation/widgets/equipment_filter_sheet_query_test.dart`; expect PASS.
- [ ] **Step 5: Commit** `feat(equipment): Due within chip on the equipment filter sheet`

### Task 6: Explore uses the same condition

**Files:**
- Modify: `lib/features/explore/domain/explore_subject_fields.dart` (path `['serviceDueInDays']`)
- Modify: `lib/features/explore/domain/explore_clause_lowering.dart` (`_days`)
- Modify: `lib/features/explore/domain/nl_engine.dart` (line 85 description, line 118 example text)
- Modify: the Explore chip text for this field if it renders "due before <date>"; find it from `ClauseChip` rendering of `ExploreValueKind.days`
- Test: `test/features/explore/domain/explore_subject_clause_lowering_test.dart`, `test/features/explore/domain/explore_compiler_subjects_test.dart`

**Interfaces:**
- `_days` for a field whose path is `serviceDueInDays` returns
  `nodes: [serviceDueWithinNode(days)]` (Task 4), keeping the current op rules
  (lt N gives N - 1; range 0 to 3650; gt fails). `ExploreValueKind.days` has one
  user today, so `_days` may lower to the helper unconditionally; keep it that
  way unless a second days field exists.
- NL prompt: `serviceDueWithin: days until service is due; overdue gear is always included.`

- [ ] **Step 1: Update the failing tests:** lte 30 lowers to
  `serviceDueWithinNode(30)`; lt 30 to `serviceDueWithinNode(29)`; error cases
  unchanged; the compiler test's equipment clause compiles and validates.
- [ ] **Step 2: Run** both files; expect FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** both files plus `test/features/explore/domain/explore_subject_fields_test.dart`; expect PASS.
- [ ] **Step 5: Commit** `feat(explore): due-in-days reads the same service condition as the filter`

### Task 7: Finish

- [ ] `dart format .`, `flutter analyze` (whole repo), and the touched test files once more by path.
- [ ] After screenshots of the sheet (chip selected, presets, error), the list chip and the empty state, phone and desktop, light and dark.
