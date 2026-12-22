# Course Cost Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A course stores what it cost (an amount and its currency), edited and shown on its Details card and in the course table.

**Architecture:** Two nullable columns on `courses` (`cost` REAL, `cost_currency` TEXT), added by a v460 rung and re-asserted in beforeOpen. `Course` carries them through every path that rebuilds a course (edit fields, repository, agent writes, UDDF import). The editor reuses the trip editor's numeric `FieldTextBinding` pattern and the shared `CurrencyPickerField`.

**Tech Stack:** Flutter, Drift, Riverpod, flutter_test.

**Spec:** `docs/design/specs/2026-12-19-course-cost-design.md`

## Global Constraints

- Null `cost_currency` means the diver's default currency (`defaultCurrencyProvider`, `units.settings.defaultCurrency`), as `dives.cost_currency`.
- A blank cost is stored as null, never 0. No negative costs.
- Not counted in Insights > Dive spending; no price-list suggestion; no query-language field.
- Schema rung v460; `minimumCompatibleSchemaVersion` does not move.
- No new code in `database.dart` or `before_open.dart` beyond the rung list entry (both at the 800-line guard); the backstop joins `_assertCourseLinks` in `before_open_course_links.dart`.
- Sync needs no code: the serializer copies whole `courses` rows, and the shared conflict catalogue already labels `cost` and `costCurrency` (from trips and dives).
- Changed from the spec: the editor puts Cost and Currency side by side on one line, as the gear editor's price does, to match the card's Material text fields.
- Changed from the spec: the course PDF stays as it is. It is the instructor-signed training log, so a price does not belong on it.

## Review Focus

- A diver clears the cost: it is stored as null and the view row disappears (Task 3 test `clearing the cost stores none`).
- A diver types `450,50` in a comma-decimal locale: it reads as 450.5 (Task 3 test `reads a comma decimal`).
- A diver types `-20` or `abc`: the field shows its error and the card cannot save (Task 3 test `unreadable or negative text marks the card`).
- A cost with no currency shows in the diver's default currency, in the view and in the table (Task 4 tests).
- An edit that changes another field (location, an agent write, completing the course) keeps the cost (Task 2 and Task 5 tests).

---

### Task 1: Schema columns and rung v460

**Files:**
- Modify: `lib/core/database/tables/buddy_tables.dart` (`Courses`)
- Create: `lib/core/database/migrations/helpers/course_cost_migrations.dart` (part of `app_database_migrations.dart`)
- Modify: `lib/core/database/migrations/app_database_migrations.dart` (add the `part`)
- Modify: `lib/core/database/migrations/ladder/rungs_v454_onward.dart` (v460 rung)
- Modify: `lib/core/database/database.dart` (`currentSchemaVersion = 460`, `460` in `migrationVersions` with its comment)
- Modify: `lib/core/database/migrations/before_open_course_links.dart` (call the backstop)
- Regenerate: `lib/core/database/database.g.dart` (build_runner, unfiltered, background), `lib/features/agent_access/data/resources/sql_column_notes.generated.dart` (`dart run tool/generate_sql_column_notes.dart`)
- Test: `test/core/database/migration_v460_course_cost_test.dart`

**Interfaces:**
- Produces: Drift `Course` row fields `double? cost`, `String? costCurrency`; `CoursesCompanion.cost`, `.costCurrency`; `_assertCourseCostColumns()` on `AppDatabase`.

- [ ] **Step 1: Write the failing test** modelled on `migration_v454_credential_card_numbers_test.dart`: a raw `courses` table at v459 with one row (all NOT NULL columns filled) and, optionally, the two columns already present.
  - `v460 is in the ladder`: `currentSchemaVersion >= 460`, `migrationVersions` contains 460.
  - `the new columns kept the floor`: `minimumCompatibleSchemaVersion != 460`.
  - `upgrading from v459 adds null columns and keeps the row`: `cost` and `cost_currency` are null, `id` kept.
  - `a database already carrying the columns keeps its values`: `cost == 450.5`, `cost_currency == 'EUR'`.
- [ ] **Step 2: Run it, expect FAIL** (`flutter test test/core/database/migration_v460_course_cost_test.dart`: 460 not in the ladder).
- [ ] **Step 3: Implement.** Columns after `location`: `RealColumn get cost => real().nullable()();` and `TextColumn get costCurrency => text().nullable()();`, with doc comments: "v460: what the diver paid for the course (issue #5912), in [costCurrency]; null when not recorded. Not counted in Dive spending." and "v460: ISO 4217 code of [cost]; null means the diver's default currency." Helper: `_addColumnIfMissing('courses', 'cost', 'REAL')` and `('courses', 'cost_currency', 'TEXT')`. Rung: `if (from < 460) await _assertCourseCostColumns(); if (from < 460) await reportProgress();`. Then build_runner and the notes generator.
- [ ] **Step 4: Run the test, expect PASS.**
- [ ] **Step 5: Commit** `feat(courses): store a course's cost and currency (v460)`.

### Task 2: Entity and repository

**Files:**
- Modify: `lib/features/courses/domain/entities/course.dart`
- Modify: `lib/features/courses/data/repositories/course_repository.dart` (`createCourse`, `updateCourse` companions; `_mapRowToCourse`, `_mapQueryRowToCourse`)
- Test: `test/features/courses/domain/entities/course_test.dart`, new `test/features/courses/data/repositories/course_repository_cost_test.dart`

**Interfaces:**
- Produces: `Course.cost` (`double?`), `Course.costCurrency` (`String?`), both optional constructor params; `copyWith({double? cost, String? costCurrency})`; both in `props` and carried by `clearCompletionDate`.

- [ ] **Step 1: Write failing tests.**
  - `course_test.dart`: `copyWith keeps the cost`: `course.copyWith(name: 'X')` keeps `cost: 450.5, costCurrency: 'EUR'`; `clearCompletionDate keeps the cost`; two courses differing only in cost are not equal.
  - `course_repository_cost_test.dart` (in-memory `AppDatabase` via the existing repository test setup): `create and read back the cost` (450.5 / 'EUR'); `update clears the cost` (update with `cost: null` reads back null); `a course with no cost reads null` (both fields); the list query path (`getAllCourses` or the search query using `_mapQueryRowToCourse`) returns the cost, including a whole-number REAL stored as `450` reading as `450.0`.
- [ ] **Step 2: Run, expect FAIL** (no such parameter).
- [ ] **Step 3: Implement.** The query-row mapper reads `(row.data['cost'] as num?)?.toDouble()`.
- [ ] **Step 4: Run both files, expect PASS.**
- [ ] **Step 5: Commit** `feat(courses): carry the cost on the course entity`.

### Task 3: Edit fields and the Details card editor

**Files:**
- Modify: `lib/features/courses/presentation/editing/course_edit_fields.dart` (`_with` gains `Object? cost = _keep, Object? costCurrency = _keep`; two new fields)
- Create: `lib/features/courses/presentation/editing/course_cost_row.dart`
- Modify: `lib/features/courses/presentation/editing/course_card_editors.dart` (`CourseDetailsCardEditor` adds `CourseCostRow` after the location `TextField`, with `SizedBox(height: 16)` before it)
- Test: `test/features/courses/presentation/editing/course_edit_fields_test.dart`, `test/features/courses/presentation/editing/course_card_editors_test.dart`

**Interfaces:**
- Consumes: Task 2's `Course.cost`, `Course.costCurrency`.
- Produces: `courseCostField` (`EditField<Course, double?>`, id `'cost'`, card details); `courseCostCurrencyField` (`EditField<Course, String?>`, id `'costCurrency'`, card details); `CourseCostRow({required EditSession<Course> session})`.

- [ ] **Step 1: Write failing tests.**
  - Fields: `clearing the cost stores none` (write null gives `cost == null`, other values kept); `writing the cost keeps the currency`; `a currency write keeps the cost`.
  - Editor widget tests (existing harness in `course_card_editors_test.dart`): typing `450.5` sets `session.valueOf(courseCostField) == 450.5`; `reads a comma decimal` (under a comma-decimal locale as the harness sets it elsewhere, `450,5` reads 450.5); clearing the text sets null; `unreadable or negative text marks the card` (`-20` and `abc` show the error text and the card is marked invalid, as `RecordFieldMarks` reports); the currency field shows the default currency when `costCurrency` is null and shows `EUR` when set; picking a currency sets `courseCostCurrencyField`.
- [ ] **Step 2: Run, expect FAIL.**
- [ ] **Step 3: Implement `CourseCostRow`.** A `Row`: `Expanded(flex: 2)` `TextField` (key `course-edit-cost`, label `l10n.courses_field_cost`, `prefixIcon: Icon(Icons.payments_outlined)`, `TextInputType.numberWithOptions(decimal: true)`, `numberInputFormatters()`, `errorText: invalidNumberText(context, text, allowNegative: false)`) bound with `FieldTextBinding<Course, double?>`: format `v == null ? '' : formatDecimalForInput(v)`, parse through `readNumber(text, allowNegative: false)` as `_PlanNumberField` in `trip_overview_card_editors.dart` does, `onUnreadableChanged: reportUnreadable` via `RevealAnswering` + `RecordFieldMarks`. Then `SizedBox(width: 16)` and `Expanded` `CurrencyPickerField` (key `course-edit-cost-currency`, `value: currency ?? ref.watch(defaultCurrencyProvider)`, label `l10n.courses_field_costCurrency`, `onChanged` sets `courseCostCurrencyField`).
- [ ] **Step 4: Run both files, expect PASS.**
- [ ] **Step 5: Commit** `feat(courses): edit a course's cost on its Details card`.

### Task 4: Details card view and the table column

**Files:**
- Modify: `lib/features/courses/presentation/pages/course_detail_page_sections.dart` (`_buildDetailsCard`: a Cost row after Location, `Icons.payments_outlined`)
- Modify: `lib/features/courses/domain/constants/course_field.dart` (`CourseField.cost` after `location`)
- Test: `test/features/courses/domain/constants/course_field_test.dart`, `test/features/courses/presentation/pages/course_detail_page_new_test.dart` (or the page test that renders a stored course)

**Interfaces:**
- Consumes: Task 2's fields.
- Produces: `CourseField.cost`: category `'core'`, sortable, right aligned, width 90 / min 60, icon `Icons.payments_outlined`, `extractValue` returns `MoneyAmount(cost, costCurrency ?? '')` or null, `formatValue` formats with `formatMoney(amount, normalizeCurrencyCode(currency, fallback: units.settings.defaultCurrency))`.

- [ ] **Step 1: Write failing tests.**
  - `course_field_test.dart`: extract with cost 450.5/'EUR' gives `MoneyAmount(450.5, 'EUR')`; with no cost gives null and formats `--`; a null currency formats in the settings' default currency (`formatMoney(450.5, 'USD')` with a USD default); `CourseField.cost.sortable` and `isRightAligned` are true.
  - Page test: a course with cost 450.5/'EUR' shows the label `l10n.courses_label_cost` and `formatMoney(450.5, 'EUR')`; a course with no cost shows no Cost label.
- [ ] **Step 2: Run, expect FAIL.**
- [ ] **Step 3: Implement.** The view row uses `formatMoney(course.cost!, course.costCurrency ?? ref/default currency)`. The section widget reads the default currency the way its other unit-aware rows reach settings (`formatter.settings.defaultCurrency`).
- [ ] **Step 4: Run, expect PASS.**
- [ ] **Step 5: Commit** `feat(courses): show a course's cost on its page and in the table`.

### Task 5: Agent access

**Files:**
- Modify: `lib/features/agent_access/data/documents/training_documents.dart` (`courseDocument`: `'cost'`, `'cost_currency'` after `'location'`)
- Modify: `lib/features/agent_access/data/writes/families/course_writes.dart` (codecs; create at line ~241; `_applied`)
- Test: `test/features/agent_access/data/writes/course_writes_test.dart`

**Interfaces:**
- Consumes: Task 2's fields; `currencyCodec` from `service_ledger_rules.dart`.
- Produces: write fields `'cost': FieldCodec.number(min: 0, max: 1000000, nullable: true)` and `'cost_currency': currencyCodec`, as `dive_writes.dart` has them.

- [ ] **Step 1: Write failing tests:** create with `cost: 450.5, cost_currency: 'eur'` stores 450.5 / 'EUR'; an update that sends only `location` keeps the cost; an update with `cost: null` clears it; `cost: -1` is refused; the course document lists `cost` and `cost_currency`.
- [ ] **Step 2: Run, expect FAIL.**
- [ ] **Step 3: Implement.** `_applied` uses `kept('cost', ...)` with a `num` to `double` conversion.
- [ ] **Step 4: Run, expect PASS.**
- [ ] **Step 5: Commit** `feat(agent-access): read and write a course's cost`.

### Task 6: UDDF export and import

**Files:**
- Modify: `lib/core/services/export/uddf/uddf_export_builders.dart` (course block: `cost` and, when set, `currency` after `location`, as the service record writes them)
- Modify: `lib/core/services/export/uddf/uddf_import_parsers.dart` (`parseCourse`: `course['cost'] = double.tryParse(...)`, `course['costCurrency'] = getElementText(courseElement, 'currency')`, no USD default)
- Modify: `lib/features/dive_import/data/services/uddf_entity_importer.dart` (course import passes `cost: asDoubleOrNull(courseData['cost'])`, `costCurrency`)
- Test: new `test/core/services/export/uddf/uddf_course_cost_round_trip_test.dart`, modelled on `uddf_course_links_round_trip_test.dart`

- [ ] **Step 1: Write failing tests:** a course with 450.5/'EUR' round-trips both values; a course with a cost and no currency round-trips with `costCurrency == null`; a course with no cost writes no `cost` element and imports null.
- [ ] **Step 2: Run, expect FAIL.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run, expect PASS.**
- [ ] **Step 5: Commit** `feat(courses): carry a course's cost through UDDF`.

### Task 7: Strings, user docs, final checks

Strings are added in the task that first uses them; this task finishes them.

**Files:**
- Modify: `lib/l10n/arb/app_en.arb` and the 12 other `app_*.arb` (translated): `courses_label_cost` ("Cost"), `courses_field_cost` ("Cost"), `courses_field_costCurrency` ("Currency"), `enum_courseField_cost` ("Cost"), `enum_courseField_cost_short` ("Cost"); regenerate with `flutter gen-l10n`.
- Modify: `docs/user/certifications-and-courses.md` (one line: a course can record its cost and currency; it does not count in Dive spending).

- [ ] **Step 1:** `dart format .`, `flutter analyze` (no issues), and run every test file changed or created above, by path.
- [ ] **Step 2: Commit** `docs(courses): describe a course's cost`.
