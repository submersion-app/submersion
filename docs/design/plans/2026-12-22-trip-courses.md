# Courses on trips: implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, in one session. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Put a training course on a trip, say which days it runs, and see it on both pages and on the itinerary (issue #5913).

**Architecture:** A synced link table, `trip_courses`, holds one row per trip and course with its chosen days as text dates. What a page shows is worked out by a pure merge of those links with the course's logged dives. Both pages edit the links through a `SittingList`, so changes wait for the page's Save.

**Tech stack:** Flutter, Drift, Riverpod, go_router; Dart `flutter gen-l10n` strings in 11 languages.

**Spec:** [2026-12-22-trip-courses-design.md](../specs/2026-12-22-trip-courses-design.md)

**Pattern to follow:** `trip_site_wishes`. Where a step says "as the wishes", copy the shape of the code at that name, not its comments.

## Global constraints

- Schema rung **468** (main holds 465; open PRs claim 466 and 467). Re-check main and every open PR before the first push and renumber if taken. The compatibility floor does not move.
- `days` is a sorted JSON array of `YYYY-MM-DD` text without repeats; null means none chosen. Text that cannot be read counts as none.
- Only the active diver's courses are shown or written. Another diver's links are never changed by a Save.
- An undived plan never puts a course on a trip.
- No change to `CourseMultiPickerSheet`.
- New strings go into all 11 ARB files, then `flutter gen-l10n`.
- Files stay under 800 lines. Colours, type and spacing follow `docs/developer/ui-conventions.md`.
- Run only the test files a task adds or changes, by path. Never a folder or the whole suite.
- No em-dashes, and no tool attribution in any commit.

## Review focus

1. **The course or trip was deleted on another device while the page was open.** Save succeeds and skips that link; it does not fail on the foreign key. (Task 3)
2. **A trip shared between two divers who each have a course on it.** One diver's Save leaves the other's link and days alone. (Task 3)
3. **A device in another time zone, or a trip across a clock change.** March 16 stays March 16. (Task 2)
4. **Two itinerary rows for one date** (two devices planned it offline). Both cards show the course, and unticking it on one takes it off the date. (Task 7)
5. **The dates are cleared, or moved, in the same sitting as the course's days.** Hidden days are kept, and show again when the dates come back. (Task 6)

---

### Task 1: The table

**Files:**
- Create: `lib/core/database/tables/trip_course_tables.dart`, `lib/core/database/migrations/helpers/trip_course_migrations.dart`
- Modify: `lib/core/database/database.dart` (import, export, table list, `migrationVersions`, `currentSchemaVersion`), `lib/core/database/migrations/app_database_migrations.dart` (part), `lib/core/database/migrations/ladder/rungs_v454_onward.dart`, `lib/core/database/migrations/before_open_table_backstops.dart`, `lib/core/database/change_log/change_log_policy.dart` (`tracked`, parent `trips` by `trip_id`), `lib/features/divers/data/repositories/diver_delete_steps.dart`
- Regenerate: `build_runner`, `dart run tool/generate_sql_column_notes.dart`
- Test: `test/core/database/migration_v468_trip_courses_test.dart`

**Interfaces:**
- Produces: `class TripCourses extends Table` with `@DataClassName('TripCourseRow')`; columns `id`, `tripId`, `courseId`, `days` (nullable text), `createdAt`, `updatedAt`, `hlc`; unique `{tripId, courseId}`; `Future<void> _assertTripCoursesTable()`.

- [ ] **Step 1: Write the failing test**, as `migration_v409_trip_site_wishes_test.dart`:
  - `v468 is in the migration ladder`: `migrationVersions` contains 468, `minimumCompatibleSchemaVersion` is not 468.
  - `a fresh database has the table and its columns`: `{id, trip_id, course_id, days, created_at, updated_at, hlc}`; foreign keys `{trips: CASCADE, courses: CASCADE}`.
  - `a course is on a trip once`: a second row for the pair throws.
  - `an older database gains the table`: open at 462 with the table dropped, reopen, table exists.
- [ ] **Step 2: Run it.** `flutter test test/core/database/migration_v468_trip_courses_test.dart`. Expected: fails to compile or finds no table.
- [ ] **Step 3: Add the table, rung, backstop, change log entries and the diver delete step.** The delete step's `where`: `'$_ofDiverTrips OR course_id IN (SELECT id FROM courses WHERE diver_id = ?1)'`, placed before the courses and trips steps.
- [ ] **Step 4: Run build_runner (unfiltered) and the column notes generator, then the test.** Expected: PASS.
- [ ] **Step 5: Commit.** `feat(trips): add the trip_courses table`

### Task 2: Days, and the courses of a trip (pure)

**Files:**
- Create: `lib/features/trips/domain/entities/trip_course_link.dart`, `lib/features/trips/domain/entities/trip_course.dart`, `lib/features/trips/domain/services/trip_course_days.dart`, `lib/features/trips/domain/services/trip_course_merge.dart`
- Test: `test/features/trips/domain/services/trip_course_days_test.dart`, `test/features/trips/domain/services/trip_course_merge_test.dart`

**Interfaces (produces):**

```dart
class TripCourseLink extends Equatable {
  final String id, tripId, courseId;
  final List<DateTime> days; // local calendar days, sorted, no repeats
  final DateTime createdAt, updatedAt;
  TripCourseLink copyWith({List<DateTime>? days, DateTime? updatedAt});
}

/// A dive of a course on a trip: which trip it is on, and its day.
typedef CourseDiveDay = ({String courseId, String tripId, DateTime day});

class TripCourse extends Equatable {
  final Course course;
  final TripCourseLink? link;        // this trip's own link
  final Set<DateTime> chosenDays;    // own link's, or a side trip's
  final Set<DateTime> diveDays;
  final String? sideTripId;          // set when only a side trip has it
  bool get fromDivesOnly;            // no link anywhere
  Set<DateTime> get days;            // chosenDays and diveDays together
}

typedef DaySpan = ({DateTime start, DateTime end});

String? encodeCourseDays(Iterable<DateTime> days);
List<DateTime> decodeCourseDays(String? text);
List<DateTime> shownCourseDays(Iterable<DateTime> days, DaySpan? span);
List<({int from, int to})> courseDayRanges(Iterable<DateTime> days, DaySpan span);
List<TripCourse> mergeTripCourses({
  required String tripId,
  required List<Course> courses,          // the active diver's
  required List<TripCourseLink> links,    // this trip's and its side trips'
  required List<CourseDiveDay> dives,
});
List<TripCourse> coursesOnDay(List<TripCourse> courses, DateTime day);
```

- [ ] **Step 1: Write the failing tests.**
  - `encodeCourseDays([Mar 16, Mar 15, Mar 16])` is `'["2027-03-15","2027-03-16"]'`; of none is null.
  - Round trip over `DateTime(2027, 3, 14)` to `(2027, 3, 16)`, which spans the US clock change; every decoded value has hour 0 and the same y/m/d.
  - `decodeCourseDays` of null, `''`, `'nonsense'`, `'{}'`, `'["2027-02-31"]'` and `'[5]'` is empty; a bad entry beside a good one drops only the bad one.
  - `courseDayRanges` for days 2, 3, 4, 6 is `[(2,4),(6,6)]`; days outside the span are left out; numbers count from `span.start`.
  - Merge: linked only; dives only (`fromDivesOnly`, `link == null`); both (days joined); a side trip's link (`sideTripId` set, `link` null); an own link beside a side trip's (own wins, days joined, `sideTripId` null); a link to a course not in `courses` is left out.
  - Order: first day, then no days, then name without case.
- [ ] **Step 2: Run both files.** Expected: fail to compile.
- [ ] **Step 3: Implement.** Days are normalised with `tripDay`. Parse with a strict `YYYY-MM-DD` match and reject a date that `DateTime` rolls over.
- [ ] **Step 4: Run both files**, again with `TZ=Australia/Sydney` and `TZ=UTC`. Expected: PASS.
- [ ] **Step 5: Commit.** `feat(trips): work out which courses a trip has, and their days`

### Task 3: The repository

**Files:**
- Create: `lib/features/trips/data/repositories/trip_course_repository.dart`
- Modify: `lib/features/trips/data/repositories/trip_repository.dart` (`_deleteTripInner`), `lib/features/courses/data/repositories/course_repository.dart` (`_deleteCourseInner`)
- Test: `test/features/trips/data/repositories/trip_course_repository_test.dart`

**Interfaces (produces):**

```dart
const tripCourseEntity = 'tripCourses';
class TripCourseRepository {
  Stream<void> watchChanges();                    // trip_courses only
  Stream<void> watchDiveCourseChanges();          // dives, dive_courses, trips
  Future<TripCourseLink?> getById(String id);
  Future<List<TripCourseLink>> getByTripId(String tripId, {required String diverId});
  Future<List<TripCourseLink>> getWithSideTrips(String tripId, {required String diverId});
  Future<List<TripCourseLink>> getByCourseId(String courseId);
  Future<List<CourseDiveDay>> diveDaysForTrip(String tripId, {required String diverId});
  Future<List<CourseDiveDay>> diveDaysForCourse(String courseId);
  Future<bool> applyChanges(List<TripCourseLink> loaded, List<TripCourseLink> current);
  Future<void> deleteByTripId(String tripId);
  Future<void> deleteByCourseId(String courseId);
}
```

- [ ] **Step 1: Write the failing tests**, with the harness of `trip_site_wish_repository_test.dart`:
  - Adds links keeping their ids, marks them pending; changes days; removes with a tombstone; an unchanged list writes nothing and answers false.
  - A pair stored meanwhile is not added again, and nothing is staged.
  - `a course deleted meanwhile is skipped`: `applyChanges` with a new link to a missing course answers false and does not throw; the same for a missing trip.
  - `another diver's link is not read or touched`: two divers, one trip, one Save.
  - `getWithSideTrips` includes a side trip's link and follows `sideTripIdsSql`.
  - `diveDaysForTrip`: a linked dive, a side trip's dive, a dive with only `dives.course_id` set, two courses on one dive; an undived plan is left out.
  - Deleting the trip or the course removes and tombstones its links.
- [ ] **Step 2: Run it.** Expected: fails to compile.
- [ ] **Step 3: Implement.** `applyChanges` follows the wishes, over any mix of trips and courses, and inserts with `INSERT ... SELECT ... WHERE EXISTS` on both parents or an equivalent check in the same transaction. The dive queries use `tripDivesScopeSql`, `NOT diveUndivedSql(...)`, the junction, and the column only where a dive has no junction row. A dive's day is `tripDay` of its effective entry time.
- [ ] **Step 4: Run it.** Expected: PASS.
- [ ] **Step 5: Commit.** `feat(trips): store the courses of a trip`

### Task 4: Sync, conflicts and agents

**Files:**
- Modify: `lib/core/data/repositories/sync_repository.dart`, `lib/core/services/sync/sync_data_serializer.dart` (every place `tripSiteWishes` appears), `lib/core/services/sync/sync_service.dart` (merge order after `courses` and `trips`, `entityHasUpdatedAt`, parent refs), `lib/features/settings/presentation/conflicts/catalogue/site_trip_fields.dart`
- Create: `lib/features/agent_access/data/writes/families/trip_course_writes.dart`
- Modify: `write_catalog.dart`, `record_repositories.dart` (`tripCourses`), `trip_records.dart`, `trip_documents.dart` under `lib/features/agent_access/data/`
- Modify: `tool/demo_data/src/seeders/training_seeder.dart` or `trip_seeder.dart`, whichever runs once both exist
- Test: create `test/core/services/sync/trip_course_sync_test.dart`, `test/features/agent_access/data/writes/trip_course_writes_test.dart`; modify `test/core/services/sync/sync_parent_refs_completeness_test.dart`, `test/architecture/agent_write_coverage_covered.dart`, `test/features/agent_access/data/records/trip_records_test.dart`

**Interfaces:**
- Consumes: Task 3's repository, Task 2's codec.
- Produces: sync entity `tripCourses`; agent entity `trip_courses` with `trip_id`, `course_id` (create only) and `days` (list of `YYYY-MM-DD`).

- [ ] **Step 1: Write the failing tests.** Sync: every case of `trip_site_wish_sync_test.dart`, with `days` in place of the tick. Agent: link, set days, clear days, unlink; linking a linked pair answers the stored id; a day that is not a date is refused. Records: another diver's link on a shared trip is never read.
- [ ] **Step 2: Run them.** Expected: FAIL, unknown entity.
- [ ] **Step 3: Implement.** The lowest id survives with the days and clocks of the copy changed last. The read entity's scope goes through the course's owner, not the trip. Add the three coverage entries for `applyChanges`, `deleteByTripId` and `deleteByCourseId`.
- [ ] **Step 4: Run them**, with `conflict_field_catalogue_coverage_test.dart`, `record_catalog_guard_test.dart`, `media_clock_guard_test.dart` and `test/tool/demo_data/coverage_test.dart`, since a new table must be listed in each. Expected: PASS.
- [ ] **Step 5: Commit.** `feat(sync): sync the courses of a trip, and let agents set them`

### Task 5: Providers

**Files:**
- Create: `lib/features/trips/presentation/providers/trip_course_providers.dart`
- Test: `test/features/trips/presentation/providers/trip_course_providers_test.dart`

**Interfaces (produces):**

```dart
typedef CourseTrip = ({Trip trip, TripCourseLink? link, Set<DateTime> days});
final tripCourseRepositoryProvider = Provider<TripCourseRepository>(...);
final tripCoursesProvider = FutureProvider.family<List<TripCourse>, String>(...);      // trip id
final tripDaySpanProvider = FutureProvider.family<DaySpan?, String>(...);              // trip id
final courseTripsProvider = FutureProvider.family<List<CourseTrip>, String>(...);      // course id
```

- [ ] **Step 1: Write the failing tests.** A new link, a course renamed, a dive assigned to a course and a dive moved off the trip each refresh `tripCoursesProvider`. `courseTripsProvider` lists linked and dived trips once each, newest start first with undated trips on top, names the side trip rather than its larger trip, and leaves out a trip the diver cannot see.
- [ ] **Step 2: Run it.** Expected: fails to compile.
- [ ] **Step 3: Implement** with `invalidateSelfWhen` on both repository streams; `tripDaySpanProvider` wraps `tripStoryDaySpan`.
- [ ] **Step 4: Run it.** Expected: PASS.
- [ ] **Step 5: Commit.** `feat(trips): read a trip's courses and a course's trips`

### Task 6: The trip page's Courses card

**Files:**
- Create: `lib/features/trips/presentation/editing/trip_courses_sitting.dart`, `lib/features/trips/presentation/helpers/trip_course_day_text.dart`, `lib/features/trips/presentation/widgets/courses/trip_courses_builder.dart`, `.../courses/trip_courses_card.dart`, `.../courses/trip_courses_editor.dart`
- Modify: `trip_card_ids.dart` (value `courses`, before `notes`; also in `tripStoryTripPageCards`), `trip_edit_cards.dart` (card, and `tripOptionalCards`), `trip_sitting_host.dart` (load), `trip_detail_page_editing.dart` (`_offered`), `trip_prepare_overview.dart`, `trip_story_trip_page.dart`, the 11 ARB files
- Test: `test/features/trips/presentation/editing/trip_courses_sitting_test.dart`, `test/features/trips/presentation/widgets/courses/trip_courses_card_test.dart`, `.../courses/trip_courses_editor_test.dart`

**Interfaces (produces):**

```dart
SittingList<Trip, TripCourseLink> tripCourseLinks({
  required TripCourseRepository repository,
  required Future<String?> Function() viewer,
});
List<TripCourseLink> withCoursesSet(List<TripCourseLink> links, List<String> courseIds,
    {required String tripId, required String Function() newId, required DateTime now});
List<TripCourseLink> withCourseDay(List<TripCourseLink> links, String courseId, DateTime day, {required bool on});
List<TripCourseLink> withDayCourses(List<TripCourseLink> links, DateTime day, List<String> courseIds,
    {required String tripId, required String Function() newId, required DateTime now});
String? tripCourseDayText(AppLocalizations l10n, TripCourse course, DaySpan? span, {required bool dated});

/// Rebuilds with the trip's courses and day span: the sitting's while
/// unlocked, the stored ones otherwise.
class TripCoursesBuilder extends ConsumerWidget {
  final String tripId;
  final Widget Function(BuildContext, List<TripCourse> courses, DaySpan? span) builder;
}
```

New strings (English):

| Key | Text |
| --- | --- |
| `trips_courses_add` | Add course |
| `trips_courses_days` | {count, plural, =1{Day {days}} other{Days {days}}} |
| `trips_courses_dayRange` | {from} to {to} |
| `trips_courses_noDays` | No days chosen |
| `trips_courses_daysOutside` | Its days are outside the trip's dates |
| `trips_courses_fromDives` | From your dives |
| `trips_courses_sideTrip` | On {tripName} |
| `trips_courses_loggedDay` | You logged a dive for this course on this day |
| `trips_courses_errorLoading` | Could not load the courses |

The card titles reuse `nav_courses` and `nav_trips`.

- [ ] **Step 1: Write the failing sitting tests.** `withCoursesSet` keeps the days of courses that stay and adds new ones with none. `withDayCourses` adds a missing course with that day, and on an unticked course removes the day and keeps the link. `withCourseDay` keeps days outside the trip's dates. Clearing the trip's dates in the sitting and putting them back leaves the days as they were.
- [ ] **Step 2: Write the failing widget tests**, at widths 360 and 1100:
  - `tripCourseDayText`: "Days 2 to 4, 6", "Day 3", "No days chosen", "Its days are outside the trip's dates", null when undated.
  - Card: agency and days on each row; "From your dives"; "On {trip}" for a side trip's; a tap opens `/courses/<id>`; nothing drawn with no courses; 12 courses and a 60-character name do not overflow.
  - Editor: a chip per day of the trip; tapping one sets it in the sitting; a day with dives is on and disabled; Remove absent on a from-dives and a side trip's row; a 30-day trip wraps; Add course opens the checklist with this trip's own links ticked; an undated trip shows no chips.
  - Prepare overview and story page both show the card before Notes; the strip offers Courses only when there are none.
- [ ] **Step 3: Run them.** Expected: fail to compile.
- [ ] **Step 4: Implement**, add the strings to all 11 ARB files, run `flutter gen-l10n`.
- [ ] **Step 5: Run the three files**, and `trip_overview_tab_test.dart`. Expected: PASS.
- [ ] **Step 6: Commit.** `feat(trips): a Courses card on the trip page`

### Task 7: Courses on the days

**Files:**
- Create: `lib/features/trips/presentation/widgets/courses/day_course_chips.dart`
- Modify: `itinerary_day_card.dart`, `trip_itinerary_tab.dart`, `itinerary_day_edit_sheet.dart`, `trip_story_day_plan.dart`, `trip_story_day_page.dart`
- Test: `test/features/trips/presentation/widgets/courses/day_courses_test.dart`; modify `itinerary/itinerary_day_card_test.dart`

**Interfaces:**
- Consumes: `TripCoursesBuilder`, `coursesOnDay`, `withDayCourses`.
- Produces: `DayCourseChips({required List<TripCourse> courses})`; `ItineraryDayCard.courses` (default empty) and `ItineraryDayCard.holdCourses` (`ValueChanged<List<String>>?`); the sheet's `courses` and `holdCourses`, both optional; `TripStoryDayPlan.courses` (default empty), counted by `hasContent`.

- [ ] **Step 1: Write the failing tests.**
  - The card and the day page show a chip on a course's days and none on others; a tap opens the course.
  - The sheet lists the day's linked courses as ticked, and a course only there from dives as plain text under the field, not in the selection.
  - Ticking a course new to the trip and saving the sheet puts it on the trip and the day; unticking removes the day only; closing the sheet without saving changes nothing.
  - A course on days 2 to 4 edited on day 3 keeps days 2 and 4.
  - `two rows for one date both show the course`, and unticking on one clears both.
  - A side trip's course shows its chip but is not offered as ticked.
  - A day with only a course no longer reads "No dives this day".
- [ ] **Step 2: Run them.** Expected: FAIL.
- [ ] **Step 3: Implement.** The sheet keeps its own working ids and hands them over on Save, beside the day.
- [ ] **Step 4: Run both files.** Expected: PASS.
- [ ] **Step 5: Commit.** `feat(trips): show and choose courses on itinerary days`

### Task 8: The course page's Trips card

**Files:**
- Create: `lib/features/courses/presentation/editing/course_trips_sitting.dart`, `lib/features/courses/presentation/widgets/course_trips_card.dart`, `lib/features/courses/presentation/widgets/course_trips_editor.dart`
- Modify: `course_card_ids.dart` (value `trips`, before `notes`), `course_edit_cards.dart` (card, `courseOptionalCards`), `course_detail_page.dart`, `course_detail_page_editing.dart` (load, `_isEmptyInSitting`), `trip_picker_sheet.dart` (`String? packedLabel`, default the present text), the 11 ARB files
- Test: `test/features/courses/presentation/widgets/course_trips_card_test.dart`

**Interfaces:**
- Consumes: `courseTripsProvider`, `applyChanges`, `tripCourseDayText`, `tripDaySpanProvider`.
- Produces: `SittingList<Course, TripCourseLink> courseTripLinks(TripCourseRepository repository)`, key `course.trips`.

New strings: `courses_trips_add` "Add trip"; `courses_trips_alreadyAdded` "Already added".

- [ ] **Step 1: Write the failing tests.** Rows show name, dates or "Dates not set", and days; a tap opens `/trips/<id>`; a from-dives row has no Remove; Add trip opens the picker with linked trips marked "Already added", and undated trips are offered; removing and saving deletes the link; a trip added has no days; days chosen on the trip survive a Save from here; no card and no strip entry on a new course; the strip offers Trips when there are none; 25 trips scroll without overflow at 360 wide.
- [ ] **Step 2: Run it.** Expected: fails to compile.
- [ ] **Step 3: Implement**, add the strings, run `flutter gen-l10n`.
- [ ] **Step 4: Run it**, with `trip_picker_sheet_test.dart`. Expected: PASS.
- [ ] **Step 5: Commit.** `feat(courses): a Trips card on the course page`

### Task 9: Docs and the whole branch

**Files:**
- Modify: `docs/user/certifications-and-courses.md`, the user page that covers trips, `docs/user/agent-access.md` if it lists entities

- [ ] **Step 1: Document** adding a course to a trip, choosing its days, and that logged dives link the two by themselves. Run `python3.14 scripts/checks/check_docs_links.py`. Expected: all ok.
- [ ] **Step 2: Check the branch.** `dart format .` changes nothing, `flutter analyze` reports no issues, and every test file this plan added or changed passes, with the date and day tests also under `TZ=Australia/Sydney`.
- [ ] **Step 3: Re-check the schema number** against `origin/main` and every open PR's diff; renumber if 468 is taken.
- [ ] **Step 4: Commit.** `docs(user): courses on trips`
