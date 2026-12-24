# Multiple instructors per course

Issue: #5728. Release: v1.8.9.

## Intent

A course records exactly one instructor today. Real courses are often taught
by more than one person: the reporter's Deep course ran over two days with a
different instructor on the second day, and many courses have assistant
instructors or Divemasters helping. Divers want the course record to say
everyone who taught it, in the role they taught it in, the way their training
paperwork does.

## Goals

- A course holds any number of instructor entries, in an order the diver sets.
- Each entry is what today's single instructor is (a linked buddy and/or a
  typed name, plus an instructor number) and adds a role.
- Roles are a fixed list of three: Instructor, Assistant instructor,
  Divemaster.
- Every place that shows or carries a course's instructor today carries the
  whole list.
- Existing courses keep their instructor, moved into the list as one
  Instructor entry.
- Older app versions on the diver's other devices keep showing one instructor.

## Non-goals

- Recording when an entry taught (dates, days, dives). Per-day detail stays on
  the course's linked dives, whose buddies already carry roles. Decided with
  the maintainer.
- Certifications. A certification keeps its single instructor: one person
  signs the card.
- Signatures. Instructor signatures on dives and courses are unchanged.
- Custom or user-extensible course roles.

## Anti-goals

- Losing an existing instructor in the migration, or duplicating one across
  devices.
- A buddy delete or buddy merge that loses who taught a course: the typed name
  must survive a delete, and a merge must move the link to the survivor.
- Two ways to say "instructor" on one course in the UI (a primary field plus
  an extras list). The maintainer chose a single list.

## Approaches considered

1. **A list on the course (chosen).** A new synced child table replaces the
   single instructor as the source of truth; every surface reads the list.
   Biggest change (new synced table, migration), but one clear model.
2. **Primary plus extras.** Keep the instructor columns as "the" instructor
   and add an "Other instructors" list beside it. Less migration risk, but two
   ways to say instructor on one course, and every surface needs both.
3. **Derive from linked dives.** No schema change: show the instructors
   recorded on the course's linked dives. Smallest, but misses classroom and
   pool sessions and courses without linked dives.

The maintainer picked approach 1.

## Data model

### New table `course_instructors`

Shaped after `course_requirements` (a course child with its own clock):

| Column | Type | Notes |
| --- | --- | --- |
| `id` | text PK | Random UUID v4 for new entries; deterministic for migrated and legacy-seeded entries and for a course's first Instructor (below). Never a composite key. |
| `course_id` | text, FK `courses.id`, cascade | |
| `buddy_id` | text nullable, FK `buddies.id`, set null | The linked buddy. |
| `name` | text nullable | Typed name, the snapshot that survives a buddy delete. |
| `number` | text nullable | Instructor certification number. |
| `role` | text, default `'instructor'` | `instructor`, `assistantInstructor` or `diveMaster`. An unknown value reads as `instructor`. |
| `sort_order` | int, default 0 | Display order. |
| `created_at`, `updated_at` | int | Unix ms. |
| `hlc` | text nullable | Own sync clock; merges like `course_requirements` (newer copy wins). Null on a migrated entry, which is sent whenever its course changed and resolves by `updated_at`. |

The table goes in `lib/core/database/tables/` and its rung in
`lib/core/database/migrations/`, never in `database.dart`. It is a new synced
table, so it must be registered everywhere a synced child table is: the sync
serializer (export, parse, merge order, parent refs, clock target),
the change log parents, the record catalogue, conflict reference labels,
agent-write coverage and demo coverage. The builder takes the next free
schema version after checking main and open PRs for rung numbers already
claimed.

### Domain

A `CourseInstructor` entity (id, courseId, buddyId, name, number, role,
sortOrder, timestamps, `copyWith`) and a `CourseInstructorRole` enum.
`Course` gains `List<CourseInstructor> instructors` (empty by default). The
legacy `instructorId`, `instructorName` and `instructorNumber` fields stay on
`Course` only as the representative copy (below); UI code reads
`instructors`.

### Representative copy in the legacy columns

`courses.instructor_id`, `instructor_name` and `instructor_number` are kept,
following the multiple dive types precedent (`dives.dive_type`). On every save
they are rewritten from the first entry whose role is Instructor, or cleared
when there is none. They exist for:

- older app versions, which read only these columns and keep showing one
  instructor;
- single-value consumers that want one representative.

A course and its entries sync on clocks of their own, so the columns can name
somebody the list no longer does. A course with stored entries therefore reads
its three single-instructor values from the first Instructor in the list, never
from the columns.

### Reading a course with no entries

A course with no `course_instructors` rows but a non-empty legacy column (a
course created or edited on an older app version) reads as one Instructor
entry built from the legacy columns. That synthetic entry's id is
deterministic: UUIDv5 of `submersion:course-instructor-legacy:<courseId>`, so
two newer devices that both save the course create the same row, not two.
**The namespace string never changes once shipped.**

A course's first Instructor is stored under that id too when it is new and no
entry has the id. The legacy columns carry a copy of that person, and a device
that upgrades later builds its own entry from them: with one id the two are one
row, with two the course would list the person twice. A stored entry never
changes its id. The id can be deleted and used again, so saving an entry drops
its old tombstone and `courseInstructors` syncs as an entity with shared ids,
like `tripCourses`.

Known limit, accepted by the maintainer as with dive types: once a device
has upgraded, the migration gives every course with an instructor a list
entry, so **any** instructor edit later made on an older app version (a
corrected name, an added number) is ignored by upgraded devices, which keep
showing the list. It only affects a diver running an old version on one
device and this one on another, and ends when both are updated. No read-time
or sync-time adoption of legacy edits is built.

### Migration

The rung inserts one Instructor entry per course whose legacy columns are not
all empty, with the same deterministic id as the legacy read above, and the
course's original timestamps (no `now()`), so every device running the rung
produces identical rows. It does not touch the legacy columns. It is
idempotent (insert or ignore on the deterministic id), so a guarded
`beforeOpen` backstop can repeat it safely if the builder judges one necessary
against parallel-branch version collisions.

### Saving

Saving a course diffs its entries against the stored rows: update rows whose
id survives (stamping their clock only when a value changed), insert new rows,
delete removed rows with tombstones, rewrite `sort_order` from list order,
then rewrite the representative legacy columns. All in one transaction with
the course row.

## UI

### Editor

The course editor's Instructor card becomes **Instructors** (card id may stay
`instructor`). Each entry is a bordered row holding:

- a role dropdown (Instructor, Assistant instructor, Divemaster);
- the existing instructor buddy picker; picking a buddy fills the name and the
  number from their instructor certification, exactly as `instructorPicked`
  does today;
- the name and number text fields;
- a remove button.

Below the rows, **Add instructor** appends a new entry with role Instructor.
A new course opens with one empty Instructor row, so the one-instructor case
looks like today. Empty rows (no buddy, no name, no number) are dropped on
save. Reordering is the builder's call: drag handles if the shared editing
kit already offers a reorderable list; otherwise entries keep the order they
were added in.

The card counts as empty (for the editor's card visibility) when there are no
non-empty entries.

### Detail page

The **Instructors** card keeps the app's label-column rows (#3678). Each
entry is one row with its role as the label ("Instructor", "Assistant
instructor", "Divemaster") and its name as the value (a linked buddy's
current name when no name was typed; a linked entry opens the buddy, as
today), followed, when the entry has a number, by an "Instructor #" row with
its copy button, as the single instructor has today. Hidden when there are
no entries, as now. (The approved mockup showed name-over-subtitle rows; this
follows the real card's existing style instead.)

### Course list row

Today the instructor appears only on rows at least 600 px wide ("PADI -
Oct 11, 2026 - Instructor: Anna Lee"); phone rows leave it out and only the
semantics label names them. Wide rows now show the first entry's name and,
when there are more, a count: "Instructor: Anna Lee +2", still one line.
Phone rows are unchanged. The semantics label names every instructor.

### Range check

The builder checks: no instructors, one, and many (six or more); short and
long names; phone and desktop widths; light and dark.

## Other surfaces

- **List columns** (`CourseField.instructorName`, `instructorNumber`): every
  entry's names (or numbers) joined with ", "; sorting uses the first entry.
- **Query** (`course_query_entity`): the instructor name text field matches
  any entry's name; the instructor buddy relation joins through
  `course_instructors.buddy_id`. A role filter is the builder's call if the
  query entity makes it cheap.
- **PDF training log**: one info row per entry, labelled with its role, with
  the number when present. "Unknown Instructor" shows only when there are no
  entries.
- **UDDF export and import**: export keeps the existing single
  `instructorname` / `instructornumber` / instructor buddy link for the
  representative entry (so other readers and older Submersion builds still get
  one instructor), and adds the full list in a Submersion-specific element.
  Import reads the list when present, otherwise the single fields.
- **Agent access**: the course document gains an `instructors` array (id,
  buddy_id, name, number, role, sort_order) and keeps the `instructor_*` keys
  as the representative copy. Writes accept course instructors as course child
  entries, following how other course children are written; linking a buddy
  copies their name and number the way `instructorCopy` does today. A write
  that still sets the legacy `instructor_id`, `instructor_name` or
  `instructor_number` keys edits the first Instructor entry, creating one when
  there is none, so existing agent scripts keep working (design call).
- **Sync conflicts**: conflict cards label the new table's fields; `buddy_id`
  resolves to the buddy's name like `instructorId` does today.
- **Buddy merge** (follow-up found during design): merging buddies re-points
  `course_instructors.buddy_id` to the survivor and restores it on undo, as it
  already does for certification instructors. When the survivor and a
  duplicate are both on one course, the entry with the lower `sort_order` is
  kept with its role and the other is deleted; the kept entry takes a name or
  number that only the deleted one had. The undo snapshot records the changed
  entries and the deleted ones so undo restores both. Today's merge also skips
  the `courses.instructor_*` columns; the merge now rewrites them from the
  entries left and records them in the snapshot, rather than waiting for the
  next save to rewrite them (design calls).
- **Localization**: new strings (card title, role names, Add instructor, the
  list row count) in every locale.

## Left to the builder

- Exact sync registration points, guided by `course_requirements`.
- Whether a `beforeOpen` backstop is needed for the rung.
- Reordering UI, per the editing kit.
- The Submersion-specific UDDF element name and shape.
- The agent-access write shape, per existing child-entry families.
- Whether the query entity gets a role filter.
