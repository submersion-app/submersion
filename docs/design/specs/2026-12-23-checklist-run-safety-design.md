# Pre-dive Checklist Run Safety: Design

Date: 2026-12-23
Status: Implemented
Issue: [#6075](https://github.com/submersion-app/submersion/issues/6075)
Feature branch: `ericgriffin/chop-checklist-research-2bf6e1`

## Summary

Four changes to how a pre-dive checklist run behaves, so that a run is harder
to get wrong:

1. **Pause re-check.** On a strict-order list, coming back after a pause asks
   whether the last ticked step was really done, and the answer is recorded.
2. **Out-of-range readings must be decided.** A reading outside its range is
   either corrected or kept and flagged. It can no longer be saved silently.
3. **Hide done.** A toggle that removes finished steps from view so the next
   step is always near the top.
4. **Screen stays on** during a strict-order run.

Two existing defects are repaired because the feature rests on them: a note
edit moves a step's tick time, and a required reading can be saved blank.

## Why

The idea came from a study of CHOP Checklist, a single-purpose build
checklist for the Dive Rite O2ptima CM rebreather. Submersion's pre-dive
checklists are already broader than CHOP's (custom templates, sync, cell
linearity, service clocks, dive linking, Excel export), but CHOP is better at
one thing: guarding the run itself.

The failure these changes address is the interrupted checklist. A diver ticks
a step, is called away, and returns believing the step was done. A rebreather
build takes about an hour and is interrupted often, and a missed step there
can be fatal. The same guard is harmless or useful on any list that must be
worked in order.

Rebreather divers are a small share of users. The out-of-range rule, the Hide
done toggle and the repairs help every pre-dive checklist, including a
five-step buddy check.

## Goals

- A strict-order run notices a pause and makes the diver confirm the last
  step before going on.
- A re-check leaves a trace either way: the run's record and the Excel
  export show that a step was re-confirmed, when, and after how long, and
  they show when a ticked step was found not done.
- An out-of-range reading always results in a visible decision.
- A long list stays workable on a phone: the next step is near the top.
- The pause length follows the diver to their other devices.

## Non-goals

- A notification when the diver leaves the app mid-run. Home already shows
  "Checklist in progress", and the re-check covers the return.
- Reopening a completed run. Completed and aborted runs stay locked.
- A re-check switch on each template. Strict order is the switch.
- New step shapes (several readings in one step, sub-steps, two-tier limits,
  variant steps) and new run-record fields (buddy, site, unit). These were
  identified in the same study and are separate later work.
- Timers for timed steps.
- Trip checklists (`lib/features/checklists/`). Nothing there changes.
- Enforcing the out-of-range rule or the re-check on writes made through
  agent access. That path stays as it is. Known gap, accepted: a tick made
  through agent access after a long pause moves the latest tick forward, so
  the diver is not asked about the step before the pause.

## Anti-goals

The work has failed, even if it functions, when any of these is true:

- A list that is ticked over days (gear packing) asks for re-checks.
- A re-check or a note edit changes the time a step was originally ticked.
- The diver is ever blocked outright. Every prompt has a way forward that
  records what happened.
- English text is written into run data in place of a translated label.

## How a run works today

Relevant facts, all in `lib/features/pre_dive/`:

- A run (`PreDiveSession`) is a frozen copy of its template taken at start,
  including `strictOrder`. Each step (`PreDiveSessionItem`) has a `state`
  (pending, done, skipped, flagged), an optional `valueNumber`, a `note` and
  a `completedAt` tick time stored as epoch milliseconds.
- `ChecklistSessionEngine` holds the pure rules. In strict order only the
  first pending step in drawn order is actionable.
- `PreDiveSessionRunnerPage` is a stateless `ConsumerWidget`. It has no
  app-lifecycle hook and does not keep the screen awake.
- A `value` or `cellLinearity` step has optional `valueMin` and `valueMax`.
  `PreDiveSessionItem.valueOutOfRange` already evaluates them with the right
  meaning for each type. The result is shown as amber text only.
- `updateItemState` in `pre_dive_session_repository.dart` writes
  `completedAt = now` for every call that leaves the step non-pending. The
  runner's `_addNote` calls it with the unchanged state, so adding a note to
  a finished step re-stamps its tick time. The agent-access note write does
  the same.
- The value entry dialog lets a required step be saved with no number.

## Approaches

Three ways to build this were considered.

1. **No database change.** Derive the pause from existing tick times, keep
   "yes, it's done" in memory, keep both settings as device preferences.
   Smallest build, no migration. A re-check leaves no trace and the pause
   length does not sync.
2. **Record re-checks (chosen).** Store the re-check outcome on each run step
   and keep the pause length in synced diver settings. History and the export
   can show the re-check. Costs one schema step on two synced tables.
3. **Synced setting only.** Option 1 with the pause length synced. Pays most
   of option 2's cost for the smallest part of its gain.

Eric chose option 2, for the audit trail.

## Decisions

### Decided by Eric

- Run safety is the first of the three groups from the CHOP study to build.
- The pause re-check applies to strict-order runs only, with one setting for
  the pause length. Templates do not change.
- Finished steps are hidden by a "Hide done" toggle (not folded per section).
- Re-checks are recorded (approach 2).
- A "No" answer is recorded too, not only a "Yes".
- Ticks made through agent access are not held back by a due re-check.

### Proposed to Eric and not objected to

- The re-check wording and its two answers.
- Out of range offers "Fix it" or "Keep and flag"; there is no hard stop.
- A required reading cannot be saved blank.
- The default pause is 10 minutes.
- Hide done is off by default and remembered on the device.
- The screen stays on during a strict-order run.
- The leave-app notification and reopening a finished run are left out.

### Calls made in writing this document

Each is marked "(call)" where it appears below.

## Design

### 1. Pause re-check

**When it applies.** The run is in progress, its `strictOrder` is true, and
the diver's pause length is not Off.

**Which step.** The candidate is the resolved step with the latest
`completedAt`. The re-check is asked only when that step's state is done. A
skipped or flagged step makes no claim of completion, so there is nothing to
confirm (call).

**Which tick.** An answer is about the tick the question showed. When that
step was reset or ticked again elsewhere while the question stood, neither
answer is stored and nothing waiting on it goes on.

**The pause.** Reference time is the latest of three values: the candidate's
`completedAt`; its re-confirmed time when that is valid (see "Validity"
below); and the latest found-not-done time on any step of the run. The
re-check is due when `now - reference` is greater than the pause length. A
negative difference (clock moved back) is never due.

The third value is what makes one answer settle a return (call). Without it,
a "No" on step N would leave step N-1 as the candidate with an even older
tick, and the diver's next tap would be met by a second dialog.

**When it is evaluated** (call):

- when the runner opens with its data loaded,
- when the app returns to the foreground with the runner showing,
- before any step action (tick, opening the value dialog, skip, flag) and
  before Complete.

When a re-check is due at the moment of an action, the action is not carried
out. The diver answers, then acts again. Only one re-check dialog is ever on
screen.

**The dialog.** It cannot be dismissed without an answer.

```
You were gone for a while
Your last tick was 14 minutes ago, on:
  Loop assembled, mushroom valves checked
Did you complete this step?
[ Yes, it's done ]   [ No, take me back ]
```

- **Yes** stores the re-confirmed time (now) on the step.
- **No** stores the found-not-done time (now) on the step, returns it to
  pending through the existing reset path and scrolls to it. In strict order
  it becomes the next step again.

Either answer moves the reference time to now, so the re-check is not asked
again until another full pause passes. The answers are stored, so the rule
holds across an app restart and across devices.

Resetting the step a re-check would ask about settles the pause too: the
diver has just said that step is not done, and the older step before it must
not be asked about in its place. A reset stores no time, so the run screen
remembers this only while it is open.

The run is judged from the database at the moment of each action, before and
after the question, and Complete checks there that no required step is
pending. A tick that needs no question is written even if the diver leaves
the screen before those reads finish.

**The trace.** Each outcome shows as a line under the step's title, in an
in-progress run and in a locked one:

- "Re-confirmed 7:49 AM after a 14 min pause". The pause shown is the
  re-confirmed time minus `completedAt`.
- "Found not done at re-check, 7:49 AM". This line stays on the step after it
  is ticked again; it is the record of the catch.

Only the latest time of each kind is kept per step (call). A step can carry
both lines: caught once, redone, and later re-confirmed.

**Known limitation.** A step that itself takes longer than the pause (packing
a scrubber, a five-minute pre-breathe at a short setting) triggers a re-check
of the step before it. CHOP has the same property and its author says so.
The pause cannot tell working from walking away; the setting is the remedy.

### 2. Out-of-range readings

Applies to every run, strict or not, for `value` and `cellLinearity` steps
that carry a minimum, a maximum or both.

When the diver saves a reading for which `valueOutOfRange` is true, a second
dialog appears before anything is written:

```
Outside the expected range
Cell 3 mV in O2: you entered 38 mV. Expected 50 to 62 mV.
[ Fix it ]   [ Keep and flag ]
```

- The expected text has three forms: "X to Y", "at least X", "at most Y".
  For a linearity step the sentence reports the computed percentage against
  its floor.
- **Fix it** returns to the entry dialog with the typed text intact.
- **Keep and flag** resolves the step as Flagged with the reading and any
  note the diver typed. Flagged already feeds the app-bar flag count, the
  history filter, the confirmation on Complete and the export.
- No automatic note is written. The out-of-range marking on the row is
  derived from the stored reading and thresholds, as it is today (call; this
  replaces the "Outside expected range" note text floated in discussion, to
  keep untranslated text out of run data).

**Required readings.** For a required `value` or `cellLinearity` step, the
entry dialog refuses a blank number with an inline message. A diver who
cannot take the reading uses the existing Flag action, which satisfies
`canComplete`. An optional step may still be saved blank.

### 3. Hide done

- A "Hide done" toggle sits in the progress row beside "5 of 13". It is a
  device preference, off by default, kept the way other device preferences
  are (a small notifier seeded from `SharedPreferences`, as in
  `csv_unit_mode_provider.dart`).
- When on, every resolved step (done, skipped, flagged) is hidden. A section
  whose steps are all resolved shows its header alone with a check mark.
- Section headers always show "resolved / total", whether the toggle is on
  or off (call).
- Flagged steps hide too. The flag chip in the app bar keeps the count in
  view (call).
- When every step is hidden, the list shows a single line saying all steps
  are resolved, above the Complete button (call).
- A locked run shows no toggle and hides nothing.
- A reading still to be taken shows the range it is expected in.
- Hiding is a display filter only. Strict order and the re-check read the
  data, not the visible rows.

Agreed look, built-in CCR list at step 6 of 13 with the toggle on:

```
[=====-------]  5 of 13   [x] Hide done
Assembly                      v 2 / 2
Tests                         v 2 / 2
Cells                           1 / 6
  o Cell 2 mV in air
    Expected 8.5 to 13.0 mV
  o Cell 3 mV in air
  o Cell 1 mV in O2
Gas                             0 / 1
  o Diluent and O2 analyzed
[ Complete ]
```

### 4. Screen stays on

While the runner shows an in-progress strict-order run, hold the screen awake
with the existing `ScreenAwake` helper (`lib/core/services/screen_awake.dart`)
and release it when the run completes, is aborted, or the page closes.

The hold is bounded (call). It lapses when the pause length passes with no
step action, and is taken again on the next action. With the pause set to
Off, the bound is 10 minutes. A phone left on the bench mid-build therefore
sleeps at about the moment a re-check becomes due, and does not drain its
battery.

### 5. Repairs

- **Tick time.** `updateItemState` must leave `completedAt` and the frozen
  service-clock snapshot untouched when a call changes neither the state nor
  a value, which is the note-only case from the runner and from agent access.
  A change of state or a new reading still stamps now.
- **Blank required reading.** Covered in section 2.
- **Erased optional reading.** Saving an optional reading blank removes the
  stored number. Leaving a value out of the write still means "unchanged", so
  the erasure is passed on its own.
- **Completing.** The store refuses to complete a run while a required step is
  open, in the same transaction as the write.

### 6. The pause-length setting

- Choices: Off, 5, 10, 15, 30 minutes. Default 10 (call on the choice list).
- It is a per-diver synced setting, following the `trendGapCollapseMonths`
  pattern end to end: a domain enum with tolerant parsing (an unknown stored
  number reads as the default), `AppSettings` field, repository mapping,
  notifier setter, serializer default.
- Its control goes in Settings > Manage > Checklists, as a tile beside the
  two existing navigation tiles, labelled for what it does and noting that it
  applies to checklists run in strict order (call). That group has no setting
  tiles today, but other Manage groups embed them.
- Because the default is 10, existing divers get re-checks on strict-order
  runs after updating, with no action on their part.

## Data

One schema step adds three columns.

| Table | Column | Type | Meaning |
| --- | --- | --- | --- |
| `pre_dive_session_items` | `reconfirmed_at` | INTEGER, nullable | Epoch ms of the latest "Yes, it's done" |
| `pre_dive_session_items` | `recheck_failed_at` | INTEGER, nullable | Epoch ms of the latest "No, take me back" |
| `diver_settings` | `checklist_recheck_minutes` | INTEGER NOT NULL DEFAULT 10 | Pause length; 0 is Off |

**Validity of `reconfirmed_at`.** A re-confirmation is meaningful only for
the tick it followed. Readers treat it as present only when the step is done
and `reconfirmed_at >= completed_at`. Writers clear it when a step returns to
pending and when a step is resolved afresh.

**`recheck_failed_at` is never cleared.** It is written by a "No" answer and
by nothing else. A reset, a new tick and a later re-confirmation all leave it
alone, so it needs no validity rule: it is history, not a description of the
step's current state.

Sync keeps that promise too. Rows merge whole, by the newer clock, and a row
from a device that has not seen the "No" yet carries an explicit null, which
would otherwise clear it. So the merge, both conflict choices and an adopted
library join this one column: the later of the two times stands, whichever
copy wins the rest of the row.

The validity rule is what makes `reconfirmed_at` safe with older app versions
on the same sync. An older device ignores the unknown key, and a newer device keeps its
local value when a row arrives without it. If the older device resets and
re-ticks a step, the newer device is left with a re-confirmed time older than
the new tick, which the validity rule discards. `recheck_failed_at` has no such
hazard because no state change is meant to alter it. The sync compatibility floor is not raised, in line
with the rule at `database.dart` for new nullable or defaulted columns.

**Version number.** The worktree is at schema 462, main is at 465, and open
pull requests claim up to 467. The step takes the next free number when the
branch is brought up to date with main, and is renumbered at merge if needed.

**Project rules that apply** (from `docs/developer/database.md` and the
guards in `test/`):

- The helper for each column is called from the ladder and from a backstop:
  `before_open_settings_columns.dart` for the setting and
  `before_open_child_columns.dart` for the two step columns. `before_open.dart` is
  at its 800-line limit and must not grow.
- `tables/diver_settings_tables.dart` is at 792 of 800 lines and an open pull
  request adds five more. The new column's declaration and comment must be
  short, or the file needs a split.
- The column declarations in SQL must match the Drift declarations exactly,
  because main now compares the live structure with the declared one.
- Change-log triggers need no work; they are regenerated from the schema.
- All three columns need an entry in the sync conflict catalogue with a
  translated label.
- A commented column needs `tool/generate_sql_column_notes.dart` rerun.
- A new settings setter must be added to the setter-coverage list, and the
  full `SettingsNotifier` fakes in tests need the new member.
- A new repository write method must be either reachable from an agent write
  entity or listed as exempt with a reason. Neither re-check time may be
  writable through agent access: each records an act of the diver at the
  unit (call). Both may be exposed read-only in the run-item document.

## Where the record shows it

- **Run screen and locked run:** the re-confirmed and found-not-done lines
  on the step row.
- **Excel export** (`pre_dive_excel_export_service.dart`): "Reconfirmed At"
  and "Recheck Failed At" columns on the Checklist Items sheet. Header and row are matched by
  position, so both lists change together.
- **History list:** no change.

## Text and translation

All new strings go in the 12 ARB files with real translations; the parity and
untranslated-value tests enforce this. New text: the toggle, the all-resolved
line, both dialogs with their buttons and the three expected-range forms, the
blank-reading message, the re-confirmed and found-not-done lines, the
setting's label, subtitle and choices, and three conflict-catalogue labels.

Durations and times of day are formatted through the app's existing
formatters so they follow the diver's locale and settings.

## Both ends of the range

Check each of these before calling the work done:

- A five-step buddy check and a 41-step build, with Hide done on and off.
- A list with no sections, and one where every step is resolved.
- Long section titles and long step titles beside the counts.
- The progress row on a narrow phone at large text size, where the bar, the
  count and the toggle compete for width, and at desktop width.
- A pause of 14 minutes and one of 26 hours in the dialog and on the row.
- Readings with a minimum only, a maximum only, and both; a linearity step.

## Testing

Tests are written first. At minimum:

- Engine: when a re-check is due, across strict and non-strict runs, Off,
  the done-only rule, the validity rule, a backward clock, and a locked run;
  and that a "No" on one step does not make the step before it due.
- Repository: a note-only write keeps `completedAt`; a state change or new
  reading stamps it; re-confirming stores the time; reset and re-resolve
  clear it; a "No" stores the found-not-done time and resets the step, and a
  later tick or re-confirmation keeps that time; a locked run rejects all of
  these.
- Runner: the dialog on open, on resume and on action; Yes and No; no second
  dialog on the tap after a "No"; the out-of-range dialog and both answers;
  the blank required reading; Hide done with sections, without, and with all
  resolved; the screen hold lapsing and returning.
- Migration test for the new version, following
  `migration_v458_dive_detail_order_customised_test.dart`.
- Sync: an older peer's row without the keys keeps the local values, and a
  stale re-confirmed time is ignored after a re-tick.
- Settings: notifier setter, repository round trip, tolerant enum parsing.
- Export: the two new columns, by header.

Only the test files written or changed are run locally; the pre-push hook and
CI run the rest.

## Left to the builder

- Whether the two re-check answers are new repository methods or parameters
  on the existing write, within the agent-access rule above.
- How the runner gains lifecycle awareness (a stateful wrapper or a
  listener), and how double prompts are prevented.
- Exact wording of every string, the toggle's control type, and where the
  two new columns sit on the sheet.
- How the pause is worded when it exceeds an hour or a day.
- File layout, keeping each file within the project's size limits.

## Delivery

- An issue is opened first and the pull request links it.
- The pull request carries before and after screenshots of the run screen,
  both dialogs and the settings tile, at phone and desktop width.
- User documentation: the settings table in `docs/user/settings.md` gains the
  new setting.
