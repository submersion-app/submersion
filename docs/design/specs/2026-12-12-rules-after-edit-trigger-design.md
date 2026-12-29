# Logbook rules: run after an edit (#4411)

Builds on the logbook rules design (`2026-10-18-logbook-rules-design.md`).

## Intent

A diver who sets a wreck site on an existing dive wants their rule
"site type is Wreck, then add dive type Wreck" to fire. Today a rule runs
only after an import, after a dive or site is first created by hand, or
when the diver runs rules themselves. Editing an existing dive does
nothing until a manual run.

This adds a third trigger, "after I edit", for dive rules and site rules.

## Goals

- A rule with the new trigger runs on a dive or site the diver has just
  saved by hand, when that save makes the record newly match the rule's
  condition.
- The result reads and undoes exactly like the after-create run: a
  snackbar naming the rules, a Details link to the run, undo from there.

## Non-goals

- Edits that do not come from the three save screens below: sync applying
  a remote edit, the table editor, assistant (MCP) writes, import
  follow-up writes, and the rules' own writes. None of them run edit rules.
- Knock-on runs: saving a site never runs dive rules on that site's dives,
  even when the edit (a new site type) makes them newly match. A manual
  "Run rules" covers that.
- Any change to the after-import and after-create triggers.

## Anti-goals

- A rule that undoes the diver's own edit. A diver who takes "Wreck" off a
  wreck-site dive and saves must not see it put straight back. This is the
  reason for "newly matching" over "every save".
- A rule run that blocks or fails the save. The save stands whatever the
  rules do; a failure is logged and reported, as after-create does.

## Behaviour

"Newly matching" means: the rule's condition did not match the record just
before the write, and matches it just after. The engine judges both with
the rule's condition as stored, through `RuleTargetScope.matches`.

- A record that matched before the save is never acted on by that rule in
  an edit run, whatever the save changed.
- A rule with no condition matches every eligible record, so it matches
  before and after and never fires on an edit. The rule editor says so
  (below).
- Rules run in their usual order in one run. As in every other run, an
  earlier rule's action can make a later rule newly match; that later rule
  then fires. Only the before check is taken ahead of the save.
- Planned dives and shared library sites are out of scope as everywhere
  else (`RuleTargetScope` eligibility), so they never fire.
- A planned dive saved as logged was in no rule's before set, so every
  after-edit rule it now matches fires, conditionless rules included.
  Decided: logging a planned dive is when it first becomes a real dive.
  The dive rule editor's no-condition note says so.
- A save that writes nothing, or fails, runs nothing.
- Skipped rules (broken, or an action with a missing reference) are not
  reported after an edit, unlike after-create: edits are frequent, and one
  broken rule would otherwise raise a snackbar on every save. The Rules
  page already flags them. (Builder's call.)

### Which saves count

| Save | Subject | Records judged |
| --- | --- | --- |
| Dive page, existing dive (`DiveDetailPageEditing.saveSitting`) | dives | that dive |
| Bulk dive edit screen (`bulk_dive_edit_page_save.dart`) | dives | the edited dives |
| Site page, existing site (`site_detail_page_editing.dart` `saveSitting`) | sites | that site |
| Bulk site edit screen (`site_bulk_edit_page_save.dart`) | sites | the edited sites |

The create paths (`isNew` sittings, new site page) keep running
after-create rules only; a first save is not an edit.

### Bulk edits and Undo (decided)

A bulk edit's Undo restores each record's full earlier copy
(`BulkDiveEditService._undoInner` writes back the whole prior row and
replaces whole collections, dive types among them). Left alone, it would
erase what an edit run changed while the rule history still listed that
run as undoable. So on both bulk screens, dive and site:

- One snackbar reports the save and the rules together: the bulk edit's
  existing message, plus a line naming the rules that changed records.
  It keeps the bulk edit's Undo action; the separate rules snackbar is not
  shown for a bulk save.
- That Undo reverses the edit run first (`RuleUndoService.undo(runId)`,
  so the history shows the run as undone), then the bulk edit, as today.
- If the rule undo fails, the bulk undo does not run and the failure is
  reported (builder's call: no half-undone state).
- A bulk save whose rules changed nothing behaves exactly as today.

## Approaches

**A. From the save screens (chosen).** The engine gains a before check and
an edit run; each of the three save screens wraps its write in the two,
through one helper beside `captureRulesAfterCreate`. Fires only on the
edits in scope and reuses the after-create pattern. The cost: three call
sites, and a future edit screen must opt in.

**B. From the data layer (rejected).** Hooking the dive and site write
code fires on every update, sync included: an edit synced from another
device would run the rules again there. It also catches the table editor,
assistant writes and the rules' own writes, each needing an exception, and
a write with no screen has nowhere to show the result.

**C. On a change to a field the condition reads (rejected).** Cheaper (no
before query) but not "newly matching": a condition that reads dive types
would fire again when the diver removes a type, which is the anti-goal.

## Design

### Trigger and storage

- `RuleTrigger.afterEdit` joins `afterImport` and `afterManualCreate`
  (`lib/features/rules/domain/rule_subject.dart`). Triggers are stored as
  a comma-joined string and unknown names are kept on save, so no schema
  change or migration is needed, and an older app keeps the new trigger
  when it saves the rule.
- `RuleRunTrigger.edited` joins the run triggers. An older app already
  hides a history row whose trigger it does not know
  (`RuleRunRepository._runFromRow` returns null).
- `RuleEngine._selects`: `RuleRunTrigger.edited` selects rules holding
  `RuleTrigger.afterEdit`.

### Engine

- A before check, `RuleEngine.matchesBeforeEdit(diverId, subject, ids)`,
  returns for each enabled, runnable after-edit rule of [subject] the ids
  among [ids] it matches now. It answers an empty map in one small query
  when the diver has no such rule (as `_anySelected` does), so a diver
  with no edit rules pays nothing measurable on save. It brings derived
  fields and query caches up to date first, as a run does, so the before
  and after judgements read the same kind of data.
- The edit run is an ordinary `run` with `trigger: RuleRunTrigger.edited`
  and a new optional `RuleRunRequest.matchedBefore`
  (`Map<String ruleId, Set<String> ids>`). In `_pass`, a rule's matched
  set has the ids in `matchedBefore[rule.id]` removed before its actions
  run. A rule missing from the map (enabled between the two calls) is
  judged with nothing removed. `preview` honours the field the same way.

### Presentation

- A helper beside `captureRulesAfterCreate` in `run_rules_flow.dart`
  captures the messenger, router, engine and diver before the write (the
  page may be gone after it), takes the before check, and returns the
  function the save calls once the write has committed. It reports as
  after-create does, with edit wording: silent when nothing changed, a
  snackbar naming the rules with Details otherwise, a failure message when
  the run throws.
- The dive page runs it after the commit, beside `DiveSittingFollowUp`;
  the before check runs after `beforeSave` and before `service.save`. The
  same order holds on the site page and both bulk pages.
- The bulk pages use the helper's run result instead of its snackbar, to
  build the combined message and the chained Undo described above.

### Rule editor and labels

- A third checkbox under "When it runs": "After editing a dive" / "After
  editing a site", following the subject as the after-create one does.
- When the rule has the edit trigger and no condition, a short note under
  the checkboxes says an edit only runs a rule whose condition a save can
  make true. Exact wording is the builder's.
- `ruleTriggersLabel` lists the new trigger; the history page labels
  `edited` runs ("Edited by hand").
- New strings go in every locale ARB, following the project's l10n rules.

## Tests

- Engine: newly matching fires; matched before does not (the "removed
  Wreck" case); no condition never fires; a rule chained by an earlier
  rule's action fires; no after-edit rules means no work; planned dives
  are skipped.
- Each save screen: a save that newly matches runs the rule and shows the
  snackbar; a failing run leaves the save standing.
- Bulk screens: the combined snackbar's Undo leaves the records as before
  the save, and the run reads as undone in the history; a failed rule undo
  leaves the bulk edit in place.
- Rule editor: the checkbox stores and reloads; an unknown trigger from a
  newer app still survives a save.

## Left to the builder

- Exact strings and the note's wording.
- The helper's name and signature, and whether the before check shares
  `_prepareDerived` and `_prepareQueryCaches` with `run` or factors them.
- Whether `matchedBefore` is checked inside `_pass` or by narrowing the
  eligible set per rule.
