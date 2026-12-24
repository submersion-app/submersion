# Dive Packages and Courses on Trip Costs Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, in one session. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A trip's dive package line says how many dives it covers, the diver picks which dives used it, covered dives show their share as their cost, and a course line can set its course's cost (issue #5959).

**Architecture:** A new synced link table, `trip_cost_dives`, with one row per dive whose id is derived from the dive. `TripCost` carries its dives, so they save with the trip page's existing cost sitting. Which links count, and what a share is, live in one SQL fragment and three getters that every total, the dive page, Insights and agent access use.

**Tech Stack:** Flutter, Riverpod, Drift/SQLite, the app's HLC sync.

**Spec:** [2026-12-22-trip-dive-packages-design.md](../specs/2026-12-22-trip-dive-packages-design.md)

## Global Constraints

- Schema rung **v477**, renumbered from 467 when main passed it (main is at 468; open PRs claim 469 to 476). Re-check main and open PRs before the first push. `minimumCompatibleSchemaVersion` does not move. Nothing is backfilled.
- Tables go in `lib/core/database/tables/`, the rung in `ladder/rungs_v454_onward.dart`, the helper in its own part file. No logic in `database.dart`; `before_open.dart` is at the 800-line guard.
- A link change never re-stamps the dive or the cost line.
- Totals add line prices, never shares. Amounts never add across currencies. Planned lines are never spent money.
- A typed cost on a dive or course is never written by this feature.
- Every string goes in all 12 locale files; run `flutter gen-l10n`. UI text says "center" in English.
- Files stay under 800 lines. No em-dashes, no emojis.
- Run only the test files a task writes or changes. Each task ends with `dart format .`, `flutter analyze` and a commit.

## Review Focus

- A fractional quantity: `2.3` of a 10-dive package covers 23 dives, not 22 (floating point), and `0.5` of a 1-dive package covers none (Task 2).
- A dive ticked on package B in the same sitting that had it on package A ends up on B only, whichever line is written first (Task 2).
- A dive moved to another trip after it was assigned: its typed cost counts again at once, and its link survives an unrelated save of the line (Task 2).
- A shared trip: another profile's dives and lines are never listed, counted or shown (Tasks 2 and 4).
- A course paid as a deposit and a balance in two currencies shows two amounts, never one sum (Task 9).

## File Map

| File | Responsibility |
| --- | --- |
| `lib/core/database/tables/trip_cost_tables.dart` | `TripCosts.divesEach`, `.courseId`; `TripCostDives` |
| `lib/core/database/trip_cost_dive_identity.dart` | `tripCostDiveId(diveId)` |
| `lib/core/database/migrations/helpers/trip_cost_dive_migrations.dart` | idempotent DDL for v477 |
| `lib/features/trips/data/trip_cost_dive_sql.dart` | which links count, in SQL |
| `lib/features/trips/data/trip_cost_dive_links.dart` | read, set and release links |
| `lib/features/trips/domain/entities/trip_cost.dart` | new fields, coverage and share getters |
| `lib/features/trips/domain/entities/trip_cost_dive.dart` | a dive as the Costs tab reads it |
| `lib/features/trips/domain/services/trip_cost_dive_choice.dart` | assignable and suggested dives |
| `lib/features/trips/domain/services/trip_cost_summary.dart` | totals and rows |
| `lib/features/trips/presentation/widgets/costs/trip_cost_dives_sheet.dart` | choosing the dives |
| `lib/features/trips/presentation/widgets/costs/trip_cost_dives_field.dart` | "Dives in each", summary, Dives row |
| `lib/features/courses/domain/services/course_trip_cost.dart` | a course's cost from trip lines |

---

### Task 1: Schema v477 and sync

**Files:**
- Modify: `trip_cost_tables.dart`, `database.dart` (table list, version, `migrationVersions`), `app_database_migrations.dart` (part), `rungs_v454_onward.dart`, `before_open_table_backstops.dart` (directly after `_assertDiveCenterPricesSchema()`), `change_log_policy.dart`, `sync_repository.dart`, `sync_service.dart`, `sync_data_serializer.dart`, `sync_migrations.dart`
- Create: `trip_cost_dive_identity.dart`, `trip_cost_dive_migrations.dart`
- Modify (settings): `presentation/conflicts/catalogue/site_trip_fields.dart`
- Test: `test/core/database/migration_v477_trip_cost_dives_test.dart`, `test/core/services/sync/trip_cost_dives_sync_test.dart`; entries in `sync_parent_refs_completeness_test.dart`, `sync_data_serializer_batch_coverage_test.dart`, `sync_serializer_upsert_test.dart`, `sync_serializer_fetch_record_test.dart`, `record_catalog_guard_test.dart` (`_linkTables`)

**Interfaces:**
- Produces: Drift row `TripCostDiveRow`, table getter `tripCostDives`; columns `tripCosts.divesEach` (`dives_each` INTEGER null), `tripCosts.courseId` (`course_id` TEXT null, FK `courses` set null); `String tripCostDiveId(String diveId)`; sync entity type `'tripCostDives'`.

`TripCostDives`: `id` (PK), `tripCostId` (FK `trip_costs` cascade), `diveId` (FK `dives` cascade), `createdAt` int, `hlc` text null. Index `idx_trip_cost_dives_trip_cost` on `trip_cost_id`; index `idx_trip_costs_course` on `trip_costs.course_id`.

- [ ] **Step 1: Write the migration test**, modelled on `migration_v462_media_diver_dismissals_test.dart`: `v477 is in the ladder`; `this rung did not move the sync floor`; `a fresh database has the table` (columns `id, trip_cost_id, dive_id, created_at, hlc`); `upgrading from v462 adds the columns and the table and keeps existing lines` (a line stored before has `dives_each` and `course_id` null and its amount unchanged); `beforeOpen adds them to a current database missing them`.
- [ ] **Step 2: Write the sync test**, modelled on `sync_course_requirements_test.dart`:

```dart
test('the id comes from the dive alone', () {
  expect(tripCostDiveId('a'), tripCostDiveId('a'));
  expect(tripCostDiveId('a'), isNot(tripCostDiveId('b')));
});
```

  plus `a link round-trips`; `a pending link exports without its line or its dive`; `a peer's older link does not replace a newer local one`; `two devices that put one dive on different lines settle on the newer`.
- [ ] **Step 3: Run both; expect compile failure.**
- [ ] **Step 4: Implement.** `tripCostDiveId` is `Uuid().v5(Namespace.url.value, 'submersion:trip-cost-dive:$diveId')`, with a comment that the string must never change once shipped. Register `tripCostDives` beside every `courseRequirementDives` entry (all 20 places in the serializer and `sync_service.dart`), including `parentGatedChildEntities`, `hlcTargets`, the merge order (after `tripCosts`, `courses` and `dives`), and parent refs: `tripCostId` to `tripCosts` and `diveId` to `dives`, both not nullable. Add `(field: 'courseId', parent: 'courses', nullable: true)` to `tripCosts` and check `courses` merges before it. Change log: tracked, root `trips` through `trip_costs`. Conflict labels for `divesEach` and `courseId`.
- [ ] **Step 5:** `dart run build_runner build --delete-conflicting-outputs`, then `dart run tool/generate_sql_column_notes.dart`.
- [ ] **Step 6: Run the seven test files; expect PASS. Commit** `feat(trips): store which dives a cost line covers`.

### Task 2: Cost lines that know their dives

**Files:**
- Modify: `trip_cost.dart`, `trip_cost_repository.dart`, `diver_delete_steps.dart`, `course_repository.dart` (`_deleteCourseInner`)
- Create: `trip_cost_dive_sql.dart`, `trip_cost_dive_links.dart`
- Test: `test/features/trips/domain/entities/trip_cost_test.dart`, `trip_cost_repository_test.dart`, `trip_cost_dive_links_test.dart`, `diver_delete_owned_tables_test.dart`, `diver_delete_tombstones_test.dart`, `test/features/courses/data/repositories/course_repository_trip_cost_test.dart`

**Interfaces:**
- Produces on `TripCost`: `int? divesEach`, `String? courseId`, `List<String> diveIds` (counted dives, oldest first; default `const []`), and

```dart
int get divesCovered;    // whole dives; 0 when the kind covers none
int get divesLeft;       // never below 0
double? get diveShare;   // null when divesCovered < 1
bool get setsDiveCost;   // paid and divesCovered > 0
```

- Produces in SQL: `String tripCostDivesCoveredSql(String cost)`, `String countedTripCostDiveSql({required String cost, required String dive})`, `String paidLineCoversDiveSql(String dive)`.
- Produces: `TripCostDiveLinks(AppDatabase, SyncRepository)` with `Future<Map<String, List<String>>> diveIdsFor(List<String> costIds)`, `Future<void> setDives(String costId, List<String> diveIds, {required int now})`, `Future<void> releaseAll(List<String> costIds)`.
- Produces on `TripCostRepository`: `getForTrip` and `getById` fill `diveIds`; `Future<TripCost?> getForDive(String diveId)`; `Future<List<TripCost>> getForCourse(String courseId)`; `watchChanges()` also follows `tripCostDives`, `dives` and `trips`.

`divesCovered` is `(quantity * per + 1e-6).floor()`, `per` being 1 for `singleDive`, `divesEach ?? 0` for `divePackage`, else the result is 0; the SQL casts the same expression. `diveShare` is `total / max(divesCovered, diveIds.length)`. A link counts when `dive.diver_id = cost.diver_id`, the dive is neither planned nor a draft, `tripDivesScopeSql`-style scope holds for `cost.trip_id`, and the line covers at least 1.

- [ ] **Step 1: Write the entity tests:**

```dart
expect(line(quantity: 4, divesEach: 2, unitAmount: 121.8).divesCovered, 8);
expect(line(quantity: 4, divesEach: 2, unitAmount: 121.8).diveShare, closeTo(60.9, 1e-9));
expect(line(quantity: 2.3, divesEach: 10).divesCovered, 23);
expect(line(quantity: 0.5, divesEach: 1).divesCovered, 0);
expect(line(quantity: 1, divesEach: null).diveShare, isNull);
expect(line(kind: PriceKind.singleDive, quantity: 3).divesCovered, 3);
expect(line(kind: PriceKind.boatFee, divesEach: 5).divesCovered, 0);
// Nine dives on a package of eight never add up to more than its price.
expect(over.diveShare! * 9, closeTo(over.total, 1e-9));
expect(over.divesLeft, 0);
```

- [ ] **Step 2: Write the repository tests** against a real database with trips `t1` and side trip `side`, and dives of `d1` and `d2`: `a line reads back its dives, oldest first`; `a dive on a side trip counts for the parent's line`; `a parent's dive does not count for a side trip's line`; `another profile's, a planned and a draft dive do not count`; `a dive moved to another trip stops counting, survives an unrelated update and counts again when moved back`; `a dive put on B leaves A, whichever is written first`; `an update that covers no dives releases them with deletion records`; `deleting a line, a trip or a diver logs a deletion for each link`; `assigning marks the link pending and neither the dive nor the line` (assert `dives.hlc` and `sync_records` unchanged); `removing and adding back a dive clears its deletion record`; `deleting a course clears course_id and marks the line pending`.
- [ ] **Step 3: Run; expect FAIL. Step 4: Implement.** `create` and `update` write the row and links in one transaction; `update` marks the line pending only when its own columns changed. `setDives` compares against the counted links only, so a link that does not count right now is left alone.
- [ ] **Step 5: Run; expect PASS. Commit** `feat(trips): assign dives to a cost line`.

### Task 3: Combined and consolidated dives

**Files:**
- Create: `lib/features/dive_log/data/services/dive_fold_trip_costs.dart`
- Modify: `dive_merge_snapshot.dart`, `dive_merge_service.dart`, `dive_consolidation_service.dart` (beside each `DiveFoldCredits` call)
- Test: `test/features/dive_log/data/services/dive_fold_trip_costs_test.dart`

**Interfaces:**
- Consumes: `tripCostDiveId`, `TripCostDiveRow`.
- Produces: `DiveFoldTripCosts(AppDatabase, SyncRepository)` with `readLinks(List<String> diveIds)`, `move({required List<String> fromDiveIds, required String toDiveId, required int now})`, `restore({required List<TripCostDiveRow> links, required String keptDiveId, required bool keptDiveSurvives, required List<TripCostDiveRow> keptLinksBefore, required int now})`; `DiveMergeSnapshot.tripCostLinks`.

- [ ] **Step 1: Tests**, through the real merge and consolidation services: `the surviving dive keeps its own package`; `it takes the first folded dive's package when it has none`; `undo puts every link back`; `undo leaves a dive the diver has since moved to another line`; `a folded dive's link is tombstoned`.
- [ ] **Step 2: Run, FAIL. Step 3: Implement. Step 4: Run with `dive_fold_records_test.dart` and `dive_fold_undo_since_test.dart`, PASS. Step 5: Commit** `feat(dive-log): keep a dive's package when dives are combined`.

### Task 4: Trip totals

**Files:**
- Create: `trip_cost_dive.dart`, `trip_cost_dive_choice.dart`
- Modify: `trip_cost_summary.dart`, `trip_cost_providers.dart`, `trip_costs_sitting.dart` (`costsWith`), `trip_cost_estimate.dart` (`divesEach: price.kind == PriceKind.divePackage ? price.diveCount : null`)
- Test: `trip_cost_summary_test.dart`, `trip_cost_dive_choice_test.dart`, `trip_cost_providers_test.dart`, `trip_costs_sitting_test.dart`, `trip_cost_estimate_test.dart`

**Interfaces:**
- Produces: `TripCostDive({required String id, required int? number, required DateTime dateTime, required String tripId, String? siteName, String? centerId, String? centerName, double? cost, String? currency})`.
- `TripCostInputs` becomes `({List<TripCylinderEvent> fills, List<TripCostDive> dives, Map<String, String> sideTripNames, List<TripCost> parentLines, String? parentTripName})`; logged dives are `dives.length`.
- `List<TripCostDive> assignableDives(TripCost line, List<TripCostDive> dives, {required String tabTripId})`: all of them for the tab's own line, a side trip's own for its line; oldest first.
- `List<String> suggestedPackageDives({required TripCost line, required List<TripCostDive> assignable, required List<TripCost> otherLines})`: at the line's centre, no typed cost, on no other line, not already on it, oldest first, at most `line.divesLeft`.
- `buildTripCostSummary` takes `dives`, `parentLines`, `parentTripName` and `tabTripId` in place of `diveCosts` and `loggedDives`. `TripCostLineEntry` gains `int moreAtCenter`. New `TripCostCoveredDiveEntry(diveId, diveNumber, TripCost line, String tripName)`. `TripCostSummary` gains `int packageDivesLeft` (Paid lines only).

- [ ] **Step 1: Tests:** the spec's example (4 x 121.80 with 5 dives, one of which has 60.90 typed) totals 487.20 paid, not 548.10, and leaves 3; `the same on a Planned line counts the typed cost`; `a dive on no line keeps its own cost row`; `on a side trip's tab a dive on a Paid parent line is a covered row in no total`; `packageDivesLeft adds Paid lines and ignores Planned`; `per dive still divides by every logged dive`; suggestions skip typed, taken, other-centre dives and stop at the count; a line with no centre suggests none; `costsWith` takes the line's dives off every other line; the providers list only the active profile's logged dives.
- [ ] **Step 2: Run, FAIL. Step 3: Implement** (totals come from the lines handed in, so an unsaved sitting previews correctly). **Step 4: PASS. Step 5: Commit** `feat(trips): count a package and its dives once`.

### Task 5: Insights

**Files:**
- Modify: `dive_spending.dart`, `dive_spending_repository.dart`, `site_map_money.dart`
- Test: `dive_spending_repository_test.dart`, `site_map_money_test.dart`, `insights_repository_map_measures_test.dart`

**Interfaces:**
- Consumes: `paidLineCoversDiveSql`, `countedTripCostDiveSql`, `tripCostDivesCoveredSql`.
- Produces on `SpendingSource`: `int divesCovered` (default 0) and `List<String> diveIds` (default `const []`), set for paid lines.

- [ ] **Step 1: Tests:** `a dive on a paid package is not a second source`; `on a planned one its typed cost still is`; a 487.20 line covering 8 with 5 dives at site A, on a trip whose 10 logged dives are 5 at A and 5 at B, lands `5 x 60.90 + 182.70 / 2 = 395.85` on A and `91.35` on B, 487.20 in all; `a line with no dives assigned spreads as before`; `a filtered-out dive's share lands nowhere and inflates no other`; `watchChanges` ticks on a link write.
- [ ] **Step 2: Run, FAIL. Step 3: Implement:** share is `amount / max(divesCovered, diveIds.length)`; the remainder `amount - share * diveIds.length` takes today's even split. **Step 4: PASS. Step 5: Commit** `feat(insights): put package money on the dives that used it`.

### Task 6: The cost line sheet and choosing dives

**Files:**
- Create: `trip_cost_dives_field.dart`, `trip_cost_dives_sheet.dart`
- Modify: `trip_cost_line_sheet.dart`, all `lib/l10n/arb/app_*.arb`
- Test: `trip_cost_line_sheet_test.dart`, `trip_cost_dives_sheet_test.dart`

**Interfaces:**
- Consumes: Task 4's functions.
- `showTripCostLineSheet` gains `List<TripCostDive> dives`, `List<TripCost> otherLines`, `String tabTripId`.
- `Future<List<String>?> showTripCostDivesSheet(BuildContext context, {required TripCost line, required String lineTitle, required List<TripCostDive> dives, required List<TripCost> otherLines, required String Function(TripCost) titleOf})`; null on dismiss, ids oldest first on confirm.
- Keys: `cost-dives-each`, `cost-dives-row`, `cost-course`, `cost-dive-<id>`, `cost-dives-confirm`, `cost-dives-tick-center`.

English strings (`trips_costs_` prefix): `divesEachLabel` "Dives in each"; `divesEachInvalid` "Enter a whole number of 1 or more"; `divesEachFromPrice` "Use {count} from the price list"; `divesInAll` "{count, plural, =1{1 dive} other{{count} dives}} in all, {amount} a dive"; `divesRow` "Dives"; `divesUsed` "{used} of {covered} used, {left} left ({amount})"; `divesOver` "{used, plural, =1{1 dive} other{{used} dives}} on a package of {covered}"; `divesReleased` "Saving this releases {count, plural, =1{its dive} other{its {count} dives}}"; `chooseDives` "Dives on this package"; `chooseCount` "{ticked} of {covered}"; `allUsed` "All dives are used. Untick one to swap it."; `tooMany` "Untick {count} to fit the package"; `tickCenter` "Tick dives at this center"; `ownCostSetAside` "Has its own cost ({amount}), not counted while on a package"; `onOtherLine` "On {name}"; `noLoggedDives` "This trip has no logged dives yet"; `courseLabel` "Course (optional)"; `noCourse` "None"; `useDives` "Use these dives".

- [ ] **Step 1: Line sheet tests:** the count field shows only for Dive package; `2` with quantity `4` and price `121.80` reads "8 dives in all, $60.90 a dive"; `0`, `1.5` and `abc` show the error and keep the sheet open; blank saves with no count; the price-list fill is offered and not applied by itself; a type change with dives assigned shows the release note, and saving returns `diveIds` empty; the Dives row is hidden until a dive is covered; a Course line lists the diver's courses, fills a blank name and never overwrites a typed one; leaving Course clears `courseId`; Single dive shows the Dives row without the field.
- [ ] **Step 2: Dives sheet tests:** the first opening ticks the suggested dives, a later one ticks exactly what is assigned; dismissing returns null; at the count unticked rows are disabled and `allUsed` shows; an over-assigned line opens with its ticks and can be confirmed; a typed cost and another line's name show on their rows; 60 dives scroll; one with no dives shows the note; no overflow at 360 px wide with a 60-character site name.
- [ ] **Step 3: Run, FAIL. Step 4: Implement**, translate into every locale, `flutter gen-l10n`. **Step 5: PASS. Step 6: Commit** `feat(trips): choose the dives a package covers`.

### Task 7: The Costs tab

**Files:** Modify `trip_costs_tab.dart` (move `_LineRow`, `_TotalRow` and `_Amount` to a new `trip_cost_rows.dart`), arbs. Test: `trip_costs_tab_test.dart`.

Strings: `divesUsedShort` "{used} of {covered} dives used, {left} left"; `moreAtCenter` "{count, plural, =1{1 more dive} other{{count} more dives}} at this center"; `packageDivesLeft` "{count, plural, =1{1 package dive} other{{count} package dives}} left"; `diveOnParentLine` "On {line}, {trip}".

- [ ] **Step 1: Tests:** a covering line shows its use and the nudge; an over-assigned one shows `divesOver`; a line with no count looks as it does today; choosing dives on a locked page unlocks it and holds one change; Save writes the links and Cancel writes nothing; the covered row on a side trip's tab shows no amount and opens the dive; the totals area shows what is left.
- [ ] **Step 2: Run, FAIL. Step 3: Implement. Step 4: PASS. Step 5: Commit** `feat(trips): show used and remaining package dives`.

### Task 8: The dive page

**Files:**
- Modify: `trip_cost_providers.dart`, `dive_detail_details_section.dart`, `dive_cost_rows.dart`, `dive_cost_suggestion.dart`, arbs
- Test: `dive_cost_suggestion_test.dart`, `dive_cost_rows_test.dart`, `dive_detail_details_cost_test.dart`

**Interfaces:**
- Produces: `diveTripCostProvider = FutureProvider.family<({TripCost line, String tripName})?, String>` (dive id).
- `suggestedDivePrice` takes `required bool mayBelongToPackage` in place of `tripHasPaidPackageFromCenter`; new pure `bool mayBelongToPackage({required String diveId, required String? centerId, required List<TripCost> tripLines})`.

Strings: `diveLog_detail_costFrom` "From {name}"; `diveLog_detail_label_plannedCost` "Planned cost"; `diveLog_edit_costSetByPackage` "{name} sets this dive's cost ({amount}). What you type here isn't counted."

- [ ] **Step 1: Tests:** a Paid line shows the share and its name and hides the typed cost; tapping opens `/trips/<id>`; a Planned line shows "Planned cost" beside the typed cost; no line behaves as today; edit mode keeps the field and adds the note; the offer is withheld while the package has dives left or no count, offered to a ninth dive once 8 of 8 are used, and never on a dive that is on a line.
- [ ] **Step 2: Run, FAIL. Step 3: Implement. Step 4: PASS. Step 5: Commit** `feat(dive-log): show a package dive's share as its cost`.

### Task 9: Courses

**Files:**
- Create: `course_trip_cost.dart`, `lib/features/courses/presentation/providers/course_trip_cost_providers.dart`
- Modify: `course_detail_page_sections.dart`, `course_card_editors.dart` (note under `CourseCostRow`), the two `CourseFieldAdapter.withCatalog` tables (`course_list_content.dart`, `course_list_page.dart`), arbs
- Test: `course_trip_cost_test.dart`, `course_detail_trip_cost_test.dart`, `course_table_trip_cost_test.dart`

**Interfaces:**
- Produces: `class CourseTripCosts { List<({String currency, double amount})> paid; List<({String currency, double amount})> planned; List<({String id, String name})> trips; }`, currencies in code order; `CourseTripCosts courseTripCosts(List<TripCost> lines, Map<String, String> tripNames, String defaultCurrency)`; `Course courseShowingTripCost(Course course, CourseTripCosts? costs)` for display rows only; `courseTripCostsProvider` (family by course id) and `allCourseTripCostsProvider` (one query, by course id).

Strings: `courses_label_plannedCost` "Planned cost"; `courses_costFromTrip` "From {name}"; `courses_costSetByTrip` "Trip costs set this course's cost. What you type here isn't counted."

- [ ] **Step 1: Tests:** a 100 deposit and a 250 balance show 350; EUR 100 and USD 250 show both, never 350; a typed 300 is hidden while a Paid line stands and returns when it goes; a Planned line leaves the typed cost and adds "Planned cost"; tapping opens the trip; the table shows and sorts by the same figure; saving the course from the table or page writes the typed cost, not the trip's.
- [ ] **Step 2: Run, FAIL. Step 3: Implement. Step 4: PASS. Step 5: Commit** `feat(courses): take a course's cost from its trip lines`.

### Task 10: Agent access

**Files:**
- Modify: `trip_cost_writes.dart`, `trip_documents.dart`, `dive_document.dart`, `training_documents.dart` and the readers that build them, `agent_write_coverage_covered.dart` if new repository writers are public
- Test: `center_price_cost_writes_test.dart`, `center_price_trip_cost_records_test.dart`

**Interfaces:** `trip_costs` gains `dives_each` (integer, min 1, nullable), `course_id` (reference `courses`, nullable) and the relation `dive_ids` (`RelationSpec(refEntity: 'dives')`, as `course_writes.dart` declares it); its document adds `dives_each`, `course_id`, `dives_covered`, `dive_ids`, `dive_share`. The dive document adds `package_cost` and the course document `trip_costs`, null or empty when there is none.

- [ ] **Step 1: Tests:** create with 2 dives; a relation add and remove; refusals for a dive that is another profile's, off the trip, planned, or over the count, and for lowering `quantity` or `dives_each` below what is assigned; `course_id` refused unless the kind is `course` and the course is the diver's; `cost` on a dive stays the typed value.
- [ ] **Step 2: Run, FAIL. Step 3: Implement. Step 4: PASS** with `test/architecture/agent_write_coverage_test.dart` by path. **Step 5: Commit** `feat(agent-access): read and write a cost line's dives and course`.

### Task 11: Demo data

**Files:** Modify `tool/demo_data/src/seeders/costs_seeder.dart`; `demo_date_columns.dart` only if `test/tool/demo_data/coverage_test.dart` asks. Test: that coverage test and the costs seeder's own.

- [ ] **Step 1:** Assert the seeded package lines have `divesEach` 10 and dives of their trip at their centre, and that one course has a Paid line.
- [ ] **Step 2: FAIL. Step 3: Implement** (`divesEach: package.diveCount`, `diveIds` from the trip's dives up to the count; seeders run after dives and courses exist). **Step 4: PASS. Step 5: Commit** `feat(demo): seed a package with its dives`.

### Task 12: Screenshots and the final check

- [ ] **Step 1:** Before Task 6, capture the before shots with a throwaway, uncommitted `test/_pr_shots/` widget golden (real fonts, light theme; never a dev app launch, which would sync the maintainer's log): Costs tab, cost line sheet, dive Details card, course Details card, at 390 and 1280 wide.
- [ ] **Step 2:** After Task 11, capture the same with the feature, plus the new dives sheet; delete the folder.
- [ ] **Step 3:** `dart format .`, `flutter analyze` (whole repo) and every test file this plan names, split across parallel runs.
