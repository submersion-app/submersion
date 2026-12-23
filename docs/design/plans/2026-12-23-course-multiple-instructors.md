# Multiple Course Instructors Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline in one session. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A course records any number of instructors, each a buddy and/or typed name, a number and a role (Instructor, Assistant instructor, Divemaster), across every surface that shows or carries a course's instructor today.

**Architecture:** A new synced child table `course_instructors` (parent-gated, own clock, the `dive_buddies` sync pattern) becomes the source of truth, carried on `Course.instructors`. `CourseRepository` hydrates it on every read and writes it, diffed, in the same transaction as the course row, rewriting the old `courses.instructor_*` columns as a representative copy of the first Instructor entry. A v475 rung moves each existing instructor into the table under a deterministic id.

**Tech Stack:** Flutter, Drift (SQLite), Riverpod, the record-editing kit (`lib/shared/widgets/record_editing/`), ARB localization (12 locales).

**Spec:** `docs/design/specs/2026-12-23-course-multiple-instructors-design.md`

## Global Constraints

- No em-dash or en-dash prose punctuation anywhere (code, comments, ARB, commits).
- Schema version **475**. Before the first push, recheck main's `currentSchemaVersion` and every open PR's `from < 4NN` claims; take the next free number if 475 is gone.
- Deterministic legacy id: UUIDv5 (`Namespace.url.value`) of `submersion:course-instructor-legacy:<courseId>`. **This string never changes once shipped.**
- Role slugs stored in `course_instructors.role`: `instructor`, `assistantInstructor`, `diveMaster`. Unknown slugs read as `instructor`.
- Tables in `lib/core/database/tables/`, rung helpers in `lib/core/database/migrations/helpers/`; `database.dart` only gets the table-list entry and the version bump.
- Files stay under 800 lines; `buddy_merge_repository.dart` (803) gets no new code, only a call into a new helper file.
- Every new ARB key goes into all 12 `lib/l10n/arb/*.arb` files, inserted beside a neighbouring key of the same `courses_` group, then `flutter gen-l10n`.
- Never stage `test/features/courses/presentation/zz_shots_tmp/` (throwaway screenshot test and its `goldens/`, `failures/`). Stage explicit paths only.
- Run only the test files a task writes or changes, by path. Never a folder, never the suite.

## Review Focus

1. **A course written by an older app version** (no rows, legacy columns set) and saved on two upgraded devices must end with one entry, not two: pinned in Task 4 (`legacy course saved twice keeps one entry`).
2. **Removing every Instructor-role entry** (none left, or only an Assistant) must clear the legacy columns, or older devices keep showing a removed person: pinned in Task 4.
3. **A deleted buddy** must leave the typed name showing on the course: pinned in Task 4 (FK set null) and Task 6 (detail shows the snapshot name).
4. **Many entries and long names** (eight entries, a 40-character name) must not overflow the detail card or grow the wide list row past one line: pinned in Task 6.
5. **An unknown role slug** from a newer peer must read as Instructor without throwing: pinned in Task 1.

---

### Task 1: Domain entity, role and ids

**Files:**
- Create: `lib/features/courses/domain/entities/course_instructor.dart`
- Create: `lib/features/courses/domain/course_instructor_ids.dart`
- Modify: `lib/features/courses/domain/entities/course.dart`
- Test: `test/features/courses/domain/entities/course_instructor_test.dart`

**Interfaces:**
- Produces:
  - `enum CourseInstructorRole { instructor, assistantInstructor, diveMaster }` with `static CourseInstructorRole fromSlug(String? slug)` (unknown or null gives `instructor`); the slug is `.name`.
  - `class CourseInstructor extends Equatable` with `id`, `courseId`, `String? buddyId`, `String? name`, `String? number`, `CourseInstructorRole role`, `int sortOrder`, `DateTime createdAt`, `DateTime updatedAt`; `bool get isBlank` (no buddy, and name and number empty after trim); `copyWith(...)` plus `clearBuddyId`, `clearName`, `clearNumber` flags.
  - `String courseInstructorLegacyId(String courseId)`.
  - `CourseInstructor? courseInstructorRepresentative(List<CourseInstructor> entries)`: the first entry, by list order, whose role is `instructor`; null when none.
  - `List<CourseInstructor> courseInstructorsOrLegacy(Course course, List<CourseInstructor> stored)`: `stored` when non-empty; otherwise, when any of `course.instructorId/Name/Number` is non-null, one `instructor` entry with id `courseInstructorLegacyId(course.id)`, sortOrder 0, timestamps from the course; otherwise empty.
  - `Course.instructors` (`List<CourseInstructor>`, default `const []`), in the constructor, `copyWith`, `clearCompletionDate` and `props`.

- [ ] **Step 1: Write the failing tests**

```dart
test('an unknown role slug reads as Instructor', () {
  expect(CourseInstructorRole.fromSlug('examiner'), CourseInstructorRole.instructor);
  expect(CourseInstructorRole.fromSlug(null), CourseInstructorRole.instructor);
  expect(CourseInstructorRole.fromSlug('diveMaster'), CourseInstructorRole.diveMaster);
});
test('the legacy id is stable and per course', () {
  expect(courseInstructorLegacyId('c1'), courseInstructorLegacyId('c1'));
  expect(courseInstructorLegacyId('c1'), isNot(courseInstructorLegacyId('c2')));
  expect(courseInstructorLegacyId('c1'),
      const Uuid().v5(Namespace.url.value, 'submersion:course-instructor-legacy:c1'));
});
test('the representative is the first Instructor, not the first entry', ...);
// [assistant(sort 0), instructor A(sort 1), instructor B(sort 2)] gives A; [assistant] gives null.
test('a course with no rows reads its legacy columns as one Instructor', ...);
// Course(instructorName: 'Anna', instructorNumber: '12') + [] gives one entry,
// id courseInstructorLegacyId(course.id), role instructor, name 'Anna', number '12'.
test('a course with rows ignores its legacy columns', ...);
test('a course with neither has no instructors', ...);
test('isBlank ignores whitespace', ...); // name '  ', number '' and no buddy is blank
test('instructors take part in equality', ...);
```

- [ ] **Step 2: Run to verify they fail**

Run: `flutter test test/features/courses/domain/entities/course_instructor_test.dart`
Expected: FAIL, the new types do not exist.

- [ ] **Step 3: Implement the interfaces above.** The ids file imports `package:uuid/uuid.dart`; it lives in the domain layer so the migration (Task 2) can import it, as migrations already import `features/documents/domain/document_ids.dart`.

- [ ] **Step 4: Run to verify they pass**, and also run `test/features/courses/domain/` files that construct `Course` only if analyze reports a break.

- [ ] **Step 5: Commit** `feat(courses): course instructor entity and roles`

---

### Task 2: Table, rung v475 and backstop

**Files:**
- Modify: `lib/core/database/tables/buddy_tables.dart` (new `CourseInstructors` table after `Courses`, `@DataClassName('CourseInstructorRow')`)
- Modify: `lib/core/database/database.dart` (table list entry beside `CourseRequirements`; `currentSchemaVersion = 475`)
- Create: `lib/core/database/migrations/helpers/course_instructor_migrations.dart` (`part of '../app_database_migrations.dart'`, register the part)
- Modify: `lib/core/database/migrations/ladder/rungs_v454_onward.dart`
- Modify: `lib/core/database/migrations/before_open_course_links.dart` (schema backstop only)
- Test: `test/core/database/course_instructors_migration_test.dart`

**Interfaces:**
- Consumes: `courseInstructorLegacyId` (Task 1).
- Produces: Drift `CourseInstructors` table (columns exactly as the spec's table: `id`, `course_id` FK cascade, `buddy_id` FK set null, `name`, `number`, `role` default `'instructor'`, `sort_order` default 0, `created_at`, `updated_at`, `hlc`), index `idx_course_instructors_course` on `course_id`; extension methods `_assertCourseInstructorSchema()` (idempotent create table and index) and `_seedCourseInstructorsFromLegacy()`.

- [ ] **Step 1: Write the failing migration test.** Build a database at v474 shape (follow the closest existing migration test, e.g. the course cost or media diver dismissal migration tests, for how they open an old-version database), insert three courses: one with name+number+buddy, one with only a name, one with no instructor. Upgrade, then assert:
  - two `course_instructors` rows, ids `courseInstructorLegacyId(courseId)`, role `instructor`, sort 0, `created_at`/`updated_at` equal to the course's own, `hlc` null;
  - the course with no instructor has none;
  - the legacy columns are unchanged;
  - running `_seedCourseInstructorsFromLegacy()` a second time adds nothing (insert-or-ignore).
- [ ] **Step 2: Run it to verify it fails.** `flutter test test/core/database/course_instructors_migration_test.dart`
- [ ] **Step 3: Implement.** Rung comment states issue #5728, the new synced table, the seed, that the floor does not move, and that 475 was taken because open PRs claim up to 474. In the ladder: `if (from < 475) { await _assertCourseInstructorSchema(); await _seedCourseInstructorsFromLegacy(); }` then `reportProgress()`. The seed runs **only** in the rung, never in `beforeOpen` (a repeated seed could bring back a removed entry's deterministic id). The backstop calls only `_assertCourseInstructorSchema()`.
- [ ] **Step 4: Regenerate and verify.** `dart run build_runner build --delete-conflicting-outputs` in the background under `timeout 900`, unfiltered; then `dart run tool/generate_sql_column_notes.dart` (a table doc comment changes `sql_column_notes.generated.dart`); then the test passes.
- [ ] **Step 5: Commit** `feat(courses): course_instructors table and v475 migration`

---

### Task 3: Sync registration and the six guards

**Files:**
- Modify: `lib/core/services/sync/sync_data_serializer.dart`: add `courseInstructors` at every site where `diveBuddies` appears (field, constructor default, `toJson`, `fromJson`, the export table list, `parentGatedChildEntities`, fetch-record case, batch-fetch case, upsert case with `CourseInstructorRow.fromJson(data).toCompanion(false)`, the snake-name map, the export call), with `courses` as parent.
- Modify: `lib/core/services/sync/sync_service.dart` (merge order right after `courses`; `entityHasUpdatedAt: true`; parent refs `(field: 'courseId', parent: 'courses', nullable: false)` and `(field: 'buddyId', parent: 'buddies', nullable: true)`)
- Modify: `lib/core/data/repositories/sync_repository.dart` (clock target `'courseInstructors': (table: 'course_instructors', pk: 'id')`)
- Modify: `lib/core/database/change_log/change_log_policy.dart` (`'course_instructors': ChangeLogClass.tracked`; a `ChangeLogParent` rooted at `courses` via `course_id`)
- Modify: `lib/core/services/sync/conflict_reference.dart` (`buddyId` resolves to `buddies` for this entity, as `instructorId` does)
- Modify: `lib/features/settings/presentation/conflicts/catalogue/people_planning_fields.dart` and `lib/features/settings/presentation/widgets/conflict_reference_labels.dart` (a label and `FieldKind` for every synced column; reuse existing course instructor label keys where the meaning matches)
- Modify guards: `test/core/services/sync/sync_parent_refs_completeness_test.dart` (`syncedTables`), `test/core/services/sync/media_clock_guard_test.dart` (pinned `clockGuardedEntities`, if the entity joins that set), `test/features/agent_access/data/records/record_catalog_guard_test.dart` (`'course_instructors'` in `_foldedTables`)
- Test: `test/core/services/sync/sync_course_instructors_test.dart`; extend `test/core/services/sync/sync_serializer_upsert_test.dart` and `test/core/services/sync/sync_serializer_fetch_record_test.dart` where they list entity cases.

**Interfaces:**
- Consumes: `CourseInstructors` / `CourseInstructorRow` (Task 2).
- Produces: sync entity type `'courseInstructors'` that later tasks pass to `markRecordPending` and `logDeletion`.

- [ ] **Step 1: Write the failing sync test** (model it on `sync_course_requirements_test.dart`): export after inserting a course and two entries contains both under `courseInstructors`; applying a payload with a course and its entries on a fresh database stores them; a remote entry with an older `hlc` than the local one does not overwrite it.
- [ ] **Step 2: Run to verify it fails.**
- [ ] **Step 3: Register at every site listed above.** Finish with `grep -n "diveBuddies" lib/core/services/sync/sync_data_serializer.dart` and confirm each site has a `courseInstructors` twin or a reason it does not apply.
- [ ] **Step 4: Run** the new test, the two extended serializer tests, `sync_parent_refs_completeness_test.dart`, `media_clock_guard_test.dart`, `record_catalog_guard_test.dart`, `test/features/settings/presentation/conflicts/conflict_field_catalogue_coverage_test.dart`, `test/core/database/change_log/change_log_policy_test.dart`. All pass.
- [ ] **Step 5: Commit** `feat(courses): sync course instructors`

---

### Task 4: Repository read and write

**Files:**
- Create: `lib/features/courses/data/course_instructor_store.dart`
- Modify: `lib/features/courses/data/repositories/course_repository.dart`
- Modify: `test/architecture/agent_write_coverage_covered.dart` (new `CourseRepository` write methods map to the `course_instructors` family from Task 9) and `agent_write_coverage_exempt.dart` if the store's own methods need an entry
- Test: `test/features/courses/data/course_instructor_store_test.dart`

**Interfaces:**
- Consumes: Task 1 types; `'courseInstructors'` sync entity (Task 3).
- Produces:
  - `class CourseInstructorStore { CourseInstructorStore(AppDatabase db, SyncRepository sync); Future<Map<String, List<CourseInstructor>>> forCourses(Iterable<String> courseIds); Future<void> write(String courseId, List<CourseInstructor> wanted, {required int now}); Future<void> deleteAllFor(String courseId); }`. `write` diffs against stored rows by id: update changed rows, insert new ones, delete and `logDeletion` removed ones, set `sort_order` to the list index, `markRecordPending('courseInstructors', id)` only for rows inserted or changed. `forCourses` returns entries ordered by `sort_order`, then `created_at`.
  - Every `CourseRepository` read returns courses whose `instructors` is `courseInstructorsOrLegacy(course, stored)`, loaded with one `forCourses` call per read, not per course.
  - `createCourse` / `updateCourse` write `instructor_id/name/number` from `courseInstructorRepresentative(course.instructors)` (all null when none) and then `store.write`, inside the existing transaction. Blank entries are dropped before writing.
  - `deleteCourse` tombstones the course's entries with the other children.
  - Single-entry methods for the agent (Task 9): `Future<String> addInstructor(String courseId, CourseInstructor entry)`, `Future<bool> updateInstructor(String id, CourseInstructor Function(CourseInstructor) change)`, `Future<bool> removeInstructor(String id)`, each a read of the course, an edit of its list, and `updateCourse`.

- [ ] **Step 1: Write the failing tests** against the test database (`setUpTestDatabase`):
  - `saving three entries stores them in order with roles` (round trip through `getCourseById`);
  - `the legacy columns copy the first Instructor` (entries [assistant X, instructor A]: columns read A);
  - `removing every Instructor clears the legacy columns` (only an assistant left: all three columns null);
  - `legacy course saved twice keeps one entry`: a course row with legacy columns and no entries, read and saved through `updateCourse` twice (simulating two devices with the same read) leaves exactly one row, id `courseInstructorLegacyId`;
  - `a removed entry is tombstoned` (deletion log holds `courseInstructors`/id);
  - `an unchanged entry is not marked pending again`;
  - `deleting the buddy keeps the typed name` (delete the buddy row: `buddyId` null, `name` kept);
  - `blank entries are not stored`;
  - `deleting the course tombstones its entries`;
  - `getAllCourses loads instructors for every course` (two courses, entries on each).
- [ ] **Step 2: Run to verify they fail.**
- [ ] **Step 3: Implement.** Keep `course_repository.dart` under 800 lines; the store holds the SQL.
- [ ] **Step 4: Run** the new test plus `test/features/courses/data/services/course_edit_save_service_test.dart` and `test/architecture/agent_write_coverage_test.dart`. All pass.
- [ ] **Step 5: Commit** `feat(courses): store course instructors with the course`

---

### Task 5: Instructors editor card and strings

**Files:**
- Create: `lib/features/courses/presentation/editing/course_instructors_card_editor.dart`
- Create: `lib/features/courses/presentation/course_instructor_role_display.dart` (`String label(AppLocalizations l)` extension on the role)
- Modify: `lib/features/courses/presentation/editing/course_edit_fields.dart` (replace `courseInstructorField` with `courseInstructorsField`; drop the instructor params from `_with`)
- Modify: `lib/features/courses/presentation/editing/course_edit_cards.dart`, `course_card_ids.dart` (display name `courses_section_instructors`), `course_new_sitting.dart`
- Modify: all 12 `lib/l10n/arb/app_*.arb`
- Test: `test/features/courses/presentation/editing/course_edit_fields_test.dart` (update), `test/features/courses/presentation/editing/course_instructors_card_editor_test.dart` (new)

**Interfaces:**
- Consumes: Task 1 types; `instructorPicked` and `InstructorPickerField` from `lib/features/buddies/` (unchanged, still used by certifications).
- Produces:
  - `final courseInstructorsField = EditField<Course, List<CourseInstructor>>` with id `'instructors'`, card id `CourseCardId.instructor.name`; `write` drops blank entries, trims name and number to null when empty, and renumbers `sortOrder` by index; `equals` compares buddyId, trimmed name, trimmed number and role per index.
  - `CourseInstructorsCardEditor({required EditSession<Course> session})`, modelled on `DiveWeightsCardEditor` (rows keyed `ValueKey((entry.id, generation))`, the list set through `session.set(courseInstructorsField, rows)`).
  - Widget keys: `course-instructor-<i>-role`, `course-instructor-<i>-name`, `course-instructor-<i>-number`, `course-instructor-<i>-remove`, `course-instructor-add`.
  - ARB keys (English values): `courses_section_instructors` "Instructors", `courses_field_instructorRole` "Role", `courses_instructorRole_instructor` "Instructor", `courses_instructorRole_assistantInstructor` "Assistant instructor", `courses_instructorRole_diveMaster` "Divemaster", `courses_action_addInstructor` "Add instructor", `courses_action_removeInstructor` "Remove instructor", `courses_card_instructorMore` "Instructor: {name} +{count}" (`count` an int placeholder, no plural forms).

- [ ] **Step 1: Write the failing tests.** Field: blank rows dropped; sortOrder renumbered; equality ignores trailing spaces. Editor (pump with `pumpCoursePage(..., openUnlocked: true)` from `course_detail_page_unlock_harness.dart`, then open the Instructors card by its tooltip):
  - a course with no instructors shows one blank Instructor row; typing a name into it and saving stores one Instructor entry;
  - `course-instructor-add` adds a second row with role Instructor; choosing Assistant instructor in its role menu and saving stores that role;
  - `course-instructor-0-remove` removes the row and saving stores none;
  - picking a buddy in a row fills that row's name and number, as `instructorPicked` does, and leaves other rows alone;
  - the card counts as empty when every row is blank.
- [ ] **Step 2: Run to verify they fail.**
- [ ] **Step 3: Implement**, add the ARB keys to every locale with real translations, `flutter gen-l10n`.
- [ ] **Step 4: Run** both tests, the existing `course_detail_page_unlock_test.dart` and `course_detail_page_new_test.dart` (they read the instructor card), and the l10n guard tests under `test/l10n/` by file. Fix any broken expectation that named the old single-instructor field.
- [ ] **Step 5: Commit** `feat(courses): edit several instructors on a course`

---

### Task 6: Detail card and list row

**Files:**
- Modify: `lib/features/courses/presentation/pages/course_detail_page_sections.dart` (`_showsInstructor`, `_buildInstructorCard`)
- Modify: `lib/features/courses/presentation/widgets/course_card.dart`
- Test: `test/features/courses/presentation/pages/course_detail_instructors_test.dart` (new), `test/features/courses/presentation/widgets/course_card_test.dart` (extend)

**Interfaces:**
- Consumes: `Course.instructors`, role `label` (Task 5), `buddyByIdProvider`.

- [ ] **Step 1: Write the failing tests.**
  - Detail: three entries (Instructor A with number, Instructor B linked to a buddy with no typed name, Assistant C) show rows labelled "Instructor", "Instructor", "Assistant instructor" with values A, the buddy's current name, C, and one "Instructor #" row with a copy button under A; the card title reads "Instructors"; no entries hides the card.
  - Detail: an entry whose buddy is gone (`buddyId` null, `name` 'Anna Lee') shows 'Anna Lee'.
  - Detail: eight entries with a 40-character name at 360 px wide: no overflow (`tester.takeException()` is null).
  - List row at 760 px wide: one entry reads "PADI - <date> - Instructor: Anna Lee"; three entries read "... Instructor: Anna Lee +2"; at 390 px no instructor text; the semantics label names all three; a 40-character first name stays one line.
- [ ] **Step 2: Run to verify they fail.**
- [ ] **Step 3: Implement** using the card's existing label-column row widget; the entry label is the role, the value the name (typed name first, else the linked buddy's current name).
- [ ] **Step 4: Run** both test files and `course_detail_label_column_test.dart`.
- [ ] **Step 5: Commit** `feat(courses): show every instructor on the course page and list`

---

### Task 7: List columns and query

**Files:**
- Modify: `lib/features/courses/domain/constants/course_field.dart`
- Modify: `lib/features/courses/query/course_query_entity.dart`
- Test: `test/features/courses/domain/constants/course_field_test.dart`, `test/features/courses/query/course_query_entity_test.dart`

- [ ] **Step 1: Write the failing tests.**
  - `CourseField.instructorName` of a course with entries A, B is "A, B"; `instructorNumber` joins the numbers present; sorting uses the first entry.
  - Query `instructorName:"Rossi"` matches a course whose second entry is Marco Rossi; `instructorName:none` matches a course with no entries and empty legacy columns; a course with no rows but legacy name "Anna" matches `instructorName:"Anna"`.
  - Relation `instructor` matches a course through any entry's `buddy_id`, and through `courses.instructor_id` for a course with no rows.
- [ ] **Step 2: Run to verify they fail.**
- [ ] **Step 3: Implement.** `instructorName` sql: `COALESCE((SELECT group_concat(ci.name, char(10)) FROM course_instructors ci WHERE ci.course_id = {r}.id), {r}.instructor_name)`, with a matching `emptySql`. Relation `instructor`: `shape: RelationShape.junction`, `isMany: true`, `tables: ['course_instructors']`, joinSql `{to}.id IN (SELECT ci.buddy_id FROM course_instructors ci WHERE ci.course_id = {from}.id) OR {to}.id = {from}.instructor_id`.
- [ ] **Step 4: Run** both test files.
- [ ] **Step 5: Commit** `feat(courses): query and list columns read every instructor`

---

### Task 8: PDF training log and UDDF

**Files:**
- Modify: `lib/core/services/export/pdf/pdf_course_export_service.dart`
- Modify: `lib/core/services/export/uddf/uddf_export_builders.dart`, `lib/core/services/export/uddf/uddf_import_parsers.dart`, `lib/features/dive_import/data/services/uddf_entity_importer.dart`
- Test: `test/core/services/export/pdf/pdf_course_export_instructors_test.dart` (new, follow the closest existing course PDF test), `test/core/services/export/uddf/uddf_course_instructors_round_trip_test.dart` (new)

- [ ] **Step 1: Write the failing tests.**
  - PDF: two entries print two info rows labelled by role, with numbers where present; no entries prints the existing "Unknown Instructor" row.
  - UDDF export of a course with [Instructor A (buddy b1, #1), Assistant C] keeps `instructorname` A, `instructornumber` 1, `link ref="buddy_b1"`, and adds `<instructors><instructor role="instructor"><name>A</name><number>1</number><link ref="buddy_b1"/></instructor><instructor role="assistantInstructor"><name>C</name></instructor></instructors>`.
  - Round trip: export then import restores both entries with roles, names, numbers and the buddy link (mapped through the import's buddy id mapping).
  - Import of a file with only the single `instructorname`/`instructornumber` (an older export) gives one Instructor entry.
- [ ] **Step 2: Run to verify they fail.**
- [ ] **Step 3: Implement.** The parser puts `course['instructors']` as a list of `{role, name, number, buddyRef}` maps when `<instructors>` is present; the importer builds `CourseInstructor`s with fresh v4 ids, otherwise one entry from the single fields.
- [ ] **Step 4: Run** both new tests plus the existing UDDF course tests that analyze flags.
- [ ] **Step 5: Commit** `feat(courses): export and import every course instructor`

---

### Task 9: Agent access

**Files:**
- Modify: `lib/features/agent_access/data/documents/training_documents.dart` (`courseDocument` gains `'instructors'`)
- Modify: `lib/features/agent_access/data/writes/families/course_writes.dart`
- Create: `lib/features/agent_access/data/writes/families/course_instructor_writes.dart`
- Modify: `lib/features/agent_access/data/writes/write_catalog.dart`
- Test: `test/features/agent_access/data/writes/course_writes_test.dart` (extend), `test/features/agent_access/data/writes/course_instructor_writes_test.dart` (new), `test/features/agent_access/data/records/training_records_test.dart` (extend)

**Interfaces:**
- Consumes: `CourseRepository.addInstructor/updateInstructor/removeInstructor` (Task 4).
- Produces: `CourseInstructorWrites extends WritableEntry` with name and table `course_instructors`, `parent => ChildOf(entity: 'courses', field: 'course_id')`, fields `course_id` (reference courses), `buddy_id` (reference buddies, nullable), `name`, `number` (text, max 100, nullable, trim), `role` (the slug-choice codec other families use for enum names, values the three slugs), `sort_order` (int, min 0). Creating with a `buddy_id` and no `name`/`number` copies them through `instructorCopy`, as courses do today.

- [ ] **Step 1: Write the failing tests.**
  - The course document lists `instructors` with `id, buddy_id, name, number, role, sort_order` and still carries `instructor_*` as the representative copy.
  - Creating a course with `instructor_name: 'Anna'` stores one Instructor entry named Anna.
  - Updating a course's `instructor_number` edits its first Instructor entry; on a course with none it creates one.
  - A `course_instructors` create, update of role, and delete each change the course's list and are reverted by reverting the change set.
- [ ] **Step 2: Run to verify they fail.**
- [ ] **Step 3: Implement.** Legacy keys on course create/update are translated into an `instructors` edit before the repository call; they are not written to the row directly.
- [ ] **Step 4: Run** the three test files and `test/architecture/agent_write_coverage_test.dart`.
- [ ] **Step 5: Commit** `feat(courses): agents read and write course instructors`

---

### Task 10: Buddy merge

**Files:**
- Create: `lib/features/buddies/data/repositories/buddy_merge_course_instructors.dart`
- Modify: `lib/features/buddies/data/repositories/buddy_merge_snapshot.dart` (new snapshot fields), `buddy_merge_repository.dart` (one call in merge, one in undo; no other growth)
- Test: `test/features/buddies/data/repositories/buddy_merge_course_instructors_test.dart`

**Interfaces:**
- Produces: `class BuddyMergeCourseInstructors { Future<CourseInstructorMergeSnapshot> repoint({required Set<String> duplicateIds, required String survivorId, required int now}); Future<void> restore(CourseInstructorMergeSnapshot snapshot, {required int now}); }` and `CourseInstructorMergeSnapshot` holding re-pointed entries `(id, buddyId)`, deleted entries (full rows), and courses whose `instructor_id` moved `(courseId, instructorId)`.

- [ ] **Step 1: Write the failing tests.**
  - Merging D into S re-points a course entry from D to S and moves `courses.instructor_id` from D to S, both marked pending.
  - A course with entries for S (sort 0, Instructor) and D (sort 1, Assistant) keeps the S entry with role Instructor and tombstones the D entry.
  - A course listing D first (sort 0, Assistant) and S second keeps D's entry, re-pointed to S, with role Assistant, and drops S's.
  - Undo restores every entry, the deleted one included, and the course's `instructor_id`.
- [ ] **Step 2: Run to verify they fail.**
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** the new test and `test/features/buddies/data/repositories/buddy_merge_test.dart`.
- [ ] **Step 5: Commit** `fix(buddies): merging buddies keeps their course instructor links`

---

### Task 11: Demo data

**Files:**
- Modify: `tool/demo_data/src/seeders/training_seeder.dart`
- Test: `test/tool/demo_data/training_seeder_test.dart` (extend)

- [ ] **Step 1: Write the failing test:** after seeding, every course with a planned instructor has one Instructor entry, and at least one course also has an Assistant instructor entry.
- [ ] **Step 2: Run to verify it fails.**
- [ ] **Step 3: Implement:** pass `instructors: [...]` to `createCourse`; give one course a second plan person with `PersonRole.instructor` as Assistant instructor.
- [ ] **Step 4: Run** the test and `test/tool/demo_data/coverage_test.dart`.
- [ ] **Step 5: Commit** `feat(courses): demo courses with several instructors`

---

### Task 12: Finish

- [ ] **Step 1:** `dart format .` and `flutter analyze` (whole repo); both clean.
- [ ] **Step 2: After screenshots.** Update the throwaway golden test in `test/features/courses/presentation/zz_shots_tmp/` to give the course three entries (Instructor Anna Lee #123456 linked to a buddy, Instructor Marco Rossi, Assistant instructor Sam Okafor #998877), plus a six-entry course for the range check, and render detail, editor, list (390 and 760) in light and dark. Copy to `/private/tmp/claude-501/s/548704414119/scratchpad/shots/` as `<nn>-<screen>-after[-dark][-phone].png`. Look at each one.
- [ ] **Step 3:** Delete `test/features/courses/presentation/zz_shots_tmp/` entirely; `git status` shows no `zz_shots_tmp`, `goldens/` or `failures/` path.
- [ ] **Step 4:** Recheck the schema number against main and open PRs (Global Constraints) and renumber the rung if needed.
