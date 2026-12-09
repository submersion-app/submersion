# Notes on a dive plan's profile

Issue: #3533. Background: Discussion #2294.

## Intent

Divers want to mark points of a planned dive, "drop stage", "first T",
"junction", so they remember them under water and can compare plans with
their team. Two plans of the same dive often look different (one averages the
depth of a stretch, the other shows every up and down); the same note on both
says which part of the profile is which place.

The discussion settled the first step:

- A note is anchored to a time and a depth, not to a segment. When the plan
  changes, the diver moves the note; nothing moves it for them.
- A note has a short tag or icon, plus an optional longer description: the tag
  for a wetnotes-sized slate, the description for the debrief.
- It shows on the profile chart and on the printed slate.

## Goals

- Add, edit and delete notes on a plan: on the chart (secondary click or
  long-press on an empty spot adds one there; tapping a note edits it) and in
  a Notes section of the plan's Setup.
- A note: a tag (required, up to 24 characters), an optional icon from a small
  fixed set, an optional description, a runtime and a depth.
- The chart draws each note at its time and depth, with its icon and tag.
- The PDF slate lists the notes in runtime order: time, depth, tag and
  description.
- Notes are saved with the plan, synced, and kept by plan file export and
  import.

## Non-goals

- Anchoring to computed points (deco stops, bailout limits) or to segments.
- Cave-specific structure (jumps, junction maps).
- Notes on logged dives: those already have annotations (#4109).
- Moving a note by dragging it on the chart. The edit sheet sets time and
  depth.

## Design

### Model

`PlanAnnotation` (Equatable, immutable, `copyWith`): `id`, `runtimeSeconds`
(int, at least 0), `depthMeters` (double, at least 0), `tag` (String),
`icon` (`PlanAnnotationIcon?`), `description` (String, default empty).

`PlanAnnotationIcon`: `note`, `flag`, `stageDrop`, `stagePickup`, `junction`,
`gasSwitch`, `turn`, `warning`. Stored by name; an unknown name reads as no
icon, so a newer build's icon never breaks an older reader.

`DivePlan.annotations` and `DivePlanState.annotations`: `List<PlanAnnotation>`,
default empty, kept sorted by runtime. `planForEngine` drops them, since they
never change an outcome and must not trigger a recompute.

### Storage and sync

`dive_plans.annotations_json` (TEXT, nullable), schema v428: a JSON list of
`{id, t, d, tag, icon?, text?}`, null when there are none. Additive and
nullable, so the sync floor does not move. The decoder skips an entry it
cannot read instead of failing the plan, because a synced row may come from a
newer build. The sync conflict catalogue lists the column as opaque, like
`stopMinimumsJson`.

The plan file writes `annotations` only when there are some, with fresh ids
on import. An older app ignores the key; no version bump.

### Editing

Notifier: `addAnnotation`, `updateAnnotation`, `removeAnnotation`, each
re-sorting by runtime and marking the plan dirty. A locked plan shows its
notes but does not edit them, like every other plan input.

The edit sheet (bottom sheet): tag (required, 24 characters), icon choice
chips (with "none"), description (multi-line), runtime in minutes and depth in
the diver's depth unit. Delete when editing an existing note.

Chart:

- Secondary click on an empty spot of the plot, or a touch long-press there,
  opens the sheet with that spot's time and depth.
- Tapping a note opens the sheet for it. A note is hit-tested before
  waypoints, as the issue markers are.
- Read-only for a locked plan: notes still show, nothing opens.

Setup: a Notes section lists the notes (icon, tag, time and depth, first line
of the description) with Add, and a tap to edit. Add starts at the end of the
last authored segment, at its depth.

### Chart layer

`PlanAnnotationLayer` beside the issue markers: a small pin at the note's
time and depth, its icon (or a dot) inside, the tag in a label above. Labels
are placed with the existing label layout so neighbouring notes do not
overlap; past the plot edge they are clamped inside. The note's description
is not drawn on the chart (it would cover the profile); it is in the sheet and
on the slate.

### Slate

A Notes table after the runtime table: Time, Depth, Note ("tag: description"
or just the tag). Icons are not printed: the PDF font has no glyphs for them.
Left out when there are no notes.

## Decisions

| Question | Decision | Rejected | Why |
|---|---|---|---|
| Anchor | Time and depth | Segment, or a choice per note | Consensus in #2294: simplest, never moves unexpectedly; a choice can come later |
| Storage | One JSON column on dive_plans | A synced child table | Notes belong to one plan, are few, and are edited as a whole; a child table would need its own sync registration for no gain |
| Editable on a locked plan | No | Yes | Consistent with every other plan input; a locked plan is a logged one |
| Description on the chart | Not drawn | Always visible, collapsible | A long text covers the profile on a phone; the tag is the at-a-glance part, as the discussion proposed |
| Icon set | Eight fixed icons | Free emoji or any icon | Prints and reads consistently; enough for stage, junction, switch, turn |
| File format version | Unchanged | Bump | Optional key; older readers ignore it |
| A note past the end of a shortened plan | Drawn at the plot's edge, kept in the list | Deleted, or hidden | The diver moves notes; hiding one would lose it silently |

## Tests

- Entity JSON round-trip, unknown icon, bad entries skipped.
- Migration v428.
- Repository and plan file round-trips; a file without the key.
- Mapper: state and plan carry the notes both ways; `planForEngine` drops them.
- Notifier: add, update, remove, sorted by runtime, dirty.
- Edit sheet: validation (tag required, 24 characters), save and delete.
- Setup section: lists, adds, edits.
- Chart: a note draws its tag; tapping it opens the sheet; secondary click on
  an empty spot opens the sheet at that time and depth; locked plans open
  nothing.
- Slate cells: order, units, tag and description.

## Docs

`docs/user/planning.md`: a Notes paragraph.
