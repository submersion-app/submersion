# Logbook rules after-edit trigger Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A logbook rule can run "after editing a dive" or "after editing a
site", firing only on records a hand save makes newly match its condition.

**Architecture:** The engine gains a before check (which edit rules match
the records now) and an edit run that skips, per rule, the records that
matched before. One presentation helper wraps both around a write; the dive
page, site page and both bulk edit pages call it. On bulk pages one
snackbar reports the edit and the rules, and its Undo reverses the rule
run, then the bulk edit.

**Tech Stack:** Flutter, Riverpod, Drift (SQLite), flutter_test.

**Spec:** `docs/design/specs/2026-12-12-rules-after-edit-trigger-design.md`

## Global Constraints

- Issue #4411. PR body: `Closes #4411`.
- No schema change and no migration: triggers stay a comma-joined string.
- An edit run never blocks or fails a save: errors are logged and reported.
- Edit runs do not report skipped rules (no `ruleRunNotes` notes).
- Only the four save screens run edit rules; no hook in repositories,
  services, sync, the table editor or agent writes.
- New strings go in all 12 ARB locales (ar, de, en, es, fr, he, hu, it,
  ja, nl, pt, zh), in the `rules_` group beside their neighbours. Arabic
  plurals need zero, one, two, few, many, other.
- No em-dashes anywhere; colours and spacing from
  `docs/developer/ui-conventions.md`.
- Run only the test files a task names, by path; never a folder.
- `dart format .` before each commit.

## Review Focus

1. A dive that already carried the rule's result before the save (the
   diver removed "Wreck" on purpose): no re-add. Task 1 test
   `matched before the save is left alone`.
2. A save that changes nothing a rule reads: the before and after
   judgements agree, nothing fires. Task 1 test
   `an edit that leaves the match unchanged runs nothing`.
3. The diver has no after-edit rules (most divers): the save does no rule
   work beyond one small query. Task 1 test
   `with no after-edit rule the before check reads no names`.
4. The before check itself throws: the save still goes ahead and nothing
   runs after it. Task 2 test `a failing before check leaves the save alone`.
5. Bulk Undo after rules ran: records return to their pre-save state and
   the run reads as undone; if the rule undo fails the bulk edit stays.
   Task 6 tests.

---

### Task 1: Engine: after-edit trigger, before check, edit run

**Files:**
- Modify: `lib/features/rules/domain/rule_subject.dart:17` (enums)
- Modify: `lib/features/rules/domain/entities/rule_run.dart:108-135` (`RuleRunRequest`)
- Modify: `lib/features/rules/data/services/rule_engine.dart` (`_selects`, `_pass`, new method)
- Test: `test/features/rules/data/rule_engine_after_edit_test.dart` (new; copy the setUp of `rule_engine_test.dart`)

**Interfaces:**
- Produces:
  - `RuleTrigger.afterEdit` (appended after `afterManualCreate`)
  - `RuleRunTrigger.edited` (appended last)
  - `RuleRunRequest.matchedBefore: Map<String, Set<String>>?` (rule id to
    target ids), also in `copyWith`
  - `Future<Map<String, Set<String>>> RuleEngine.matchesBeforeEdit({required String diverId, required RuleSubject subject, required Set<String> ids})`

- [ ] **Step 1: Write the failing tests** (the copied `request()` helper
  gains a `Map<String, Set<String>>? matchedBefore` parameter; rules created with
  `triggers: {RuleTrigger.afterEdit}`; `request` built with
  `trigger: RuleRunTrigger.edited`, `dives: {...}` and `matchedBefore`):

```dart
test('newly matching after an edit fires', () async {
  await rule('Cold when deep', depthOver(30), tagCold,
      triggers: {RuleTrigger.afterEdit});
  final before = await engine.matchesBeforeEdit(
      diverId: 'me', subject: RuleSubject.dives, ids: {'d20'});
  expect(before.values.expand((s) => s), isEmpty);
  await db.customStatement("UPDATE dives SET max_depth = 40 WHERE id = 'd20'");
  final r = await engine.run(request(
      trigger: RuleRunTrigger.edited, dives: {'d20'}, matchedBefore: before));
  expect(await tagsOf('d20'), ['cold']);
  expect(r.runId, isNotNull);
});

test('matched before the save is left alone', () async {
  final id = await rule('Cold when deep', depthOver(30), tagCold,
      triggers: {RuleTrigger.afterEdit});
  final before = await engine.matchesBeforeEdit(
      diverId: 'me', subject: RuleSubject.dives, ids: {'d35'});
  expect(before[id], {'d35'});
  // The diver's save: nothing tagged, still deep.
  final r = await engine.run(request(
      trigger: RuleRunTrigger.edited, dives: {'d35'}, matchedBefore: before));
  expect(await tagsOf('d35'), isEmpty);
  expect(r.changedAnything, isFalse);
});

test('an edit that leaves the match unchanged runs nothing', ...);
  // d20 stays at 20 m: before empty, after empty, no tag, no run row.

test('a rule with no condition never fires on an edit', ...);
  // condition null: before = {'d20'}, run leaves d20 untagged.

test('a rule chained by an earlier one fires', ...);
  // rule A (afterEdit) depthOver(30) -> addDrysuit; rule B (afterEdit)
  // gearDrysuit -> tagCold. Before on d20 is empty for both; after setting
  // 40 m both fire and d20 is tagged 'cold'.

test('only after-edit rules run on an edit', ...);
  // an afterImport-only rule that newly matches does not fire for
  // RuleRunTrigger.edited; matchesBeforeEdit omits it from the map.

test('a rule missing from matchedBefore is judged with nothing removed', ...);
  // matchedBefore: {} for a newly matching rule still fires.

test('planned dives never fire', ...);
  // seedRuleDive(db, 'p', planned: true, maxDepth: 40): before empty,
  // run changes nothing.

test('with no after-edit rule the before check reads no names', ...);
  // engine built with a names callback that counts calls; only an
  // afterImport rule exists; matchesBeforeEdit returns {} and the counter
  // stays 0.

test('preview honours matchedBefore', ...);
  // same as "matched before the save is left alone" via engine.preview.

test('site rules: newly matching after an edit fires', ...);
  // site subject, condition on country (seedRuleSite with country:
  // 'Egypt' after the before check), action adds a site tag.
```

- [ ] **Step 2: Run to verify they fail**

Run: `flutter test test/features/rules/data/rule_engine_after_edit_test.dart`
Expected: compile errors (`afterEdit`, `edited`, `matchesBeforeEdit` undefined).

- [ ] **Step 3: Implement**
  - Enums: append the two values.
  - `_selects`: `RuleRunTrigger.edited => triggers.contains(RuleTrigger.afterEdit)`.
  - `_pass`: after computing a rule's `matched`, remove
    `request.matchedBefore?[rule.id] ?? const {}` before the empty check.
  - `matchesBeforeEdit`: build a `RuleRunRequest(trigger: edited, targets:
    {subject: ids})`; return `{}` when `!_anySelected(request)`; otherwise
    names, `_load`, `_prepareDerived`, `_prepareQueryCaches` as `run`
    does, then for each runnable rule of [subject]
    `_scope.matches(rule.condition, subject, diverId, ids, cte: cte)`.
    No transaction is needed (read only).
  - Check `RuleRunRepository` and the history page compile with the new
    `RuleRunTrigger` (history label comes in Task 3; use a temporary
    `rules_history_triggerCreatedByHand` only if the switch must be
    exhaustive now, and replace it in Task 3).

- [ ] **Step 4: Run to verify they pass** (same command; expect all PASS),
  then also run `test/features/rules/data/rule_engine_test.dart` (touched
  code) and expect PASS.

- [ ] **Step 5: Commit** `feat(rules): judge after-edit rules on newly matching records (#4411)`

---

### Task 2: Presentation helper `captureRulesAfterEdit`

**Files:**
- Create: `lib/features/rules/presentation/run_rules_after_edit.dart`
- Modify: `lib/l10n/arb/app_*.arb` (12 files) for `rules_edit_changedDives`
- Test: `test/features/rules/presentation/run_rules_after_edit_test.dart` (new; pattern of `run_rules_after_create_test.dart`)

**Interfaces:**
- Consumes: Task 1's `matchesBeforeEdit`, `RuleRunRequest.matchedBefore`, `RuleRunTrigger.edited`.
- Produces:

```dart
/// What a save screen holds between its before check and its write.
class RulesAfterEdit {
  /// Runs the edit rules; null when nothing ran or the run failed (logged).
  Future<RuleRunResult?> run();
  /// [run], then the after-create style report: silent when nothing
  /// changed, "Rules changed this dive/site: {rules}" with Details
  /// otherwise, `rules_create_failed` when the run throws.
  Future<void> runAndReport();
  /// A short line for a bulk snackbar, or null when [result] changed
  /// nothing: `rules_edit_changedDives` / `rules_create_changedSites`.
  String? bulkLine(RuleRunResult? result);
}

/// Reads l10n, messenger, router, engine and diver synchronously from
/// [context]/[ref], then awaits the before check. Never throws: a failed
/// before check is logged and yields a [RulesAfterEdit] whose run does
/// nothing.
Future<RulesAfterEdit> captureRulesAfterEdit(
  BuildContext context,
  WidgetRef ref, {
  required RuleSubject subject,
  required Set<String> ids,
});
```

- New string (all locales): `rules_edit_changedDives`: "Rules changed dives: {rules}" (`rules` String placeholder; description "Line in a bulk edit snackbar naming the rules that changed the edited dives").

- [ ] **Step 1: Write the failing widget tests**
  - `newly matching dive is changed and the snackbar names the rule`: rule
    `Deep` (afterEdit, depthOver(30), add dive type); capture on d20 at
    20 m, update to 40 m, `runAndReport`; expect the dive type added and
    text `Rules changed this dive: Deep` plus a `Details` action.
  - `no change is silent`: capture and run on d35 (already deep): no
    snackbar, no rule run row.
  - `a skipped rule is not reported`: a broken afterEdit rule (unknown
    action, as `run_rules_after_create_test.dart` builds one) and nothing
    changed: no snackbar.
  - `a failing before check leaves the save alone`: override
    `ruleEngineProvider` with an engine whose `matchesBeforeEdit` throws;
    `captureRulesAfterEdit` completes, `run()` returns null, no snackbar.
  - `a failing run reports the failure`: engine whose `run` throws:
    `rules_create_failed` text shown.
  - `bulkLine names the rules`: result with `changedCountByRule {'Deep': 2}`
    gives `Rules changed dives: Deep`; a result with no change gives null.

- [ ] **Step 2: Run to verify they fail**

Run: `flutter test test/features/rules/presentation/run_rules_after_edit_test.dart`
Expected: compile errors.

- [ ] **Step 3: Implement** the class and function; reuse `ruleEngineProvider`,
  `validatedCurrentDiverIdProvider`, `rules_create_changedDive`,
  `rules_create_changedSite`, `rules_create_details`, `rules_create_failed`
  and the `/rules/history/$runId` route exactly as `_runAfterCreate` does.
  Add the ARB key to all 12 files, then `flutter gen-l10n`.

- [ ] **Step 4: Run to verify they pass** (same command).

- [ ] **Step 5: Commit** `feat(rules): run after-edit rules around a save (#4411)`

---

### Task 3: Rule editor, labels and history

**Files:**
- Modify: `lib/features/rules/presentation/pages/rule_edit_page.dart:281-291`
- Modify: `lib/features/rules/presentation/rule_labels.dart:302-316` (`ruleTriggersLabel`)
- Modify: `lib/features/rules/presentation/pages/rule_history_page.dart:25`
- Modify: `lib/l10n/arb/app_*.arb` (12 files)
- Test: `test/features/rules/presentation/rule_edit_page_test.dart`, `test/features/rules/presentation/rule_labels_test.dart`, `test/features/rules/presentation/rule_history_page_test.dart`

**Interfaces:**
- Consumes: `RuleTrigger.afterEdit`, `RuleRunTrigger.edited`.
- New strings (all locales):
  - `rules_trigger_afterEditDive`: "After editing a dive"
  - `rules_trigger_afterEditSite`: "After editing a site"
  - `rules_edit_afterEditNoCondition`: "On an edit, a rule runs only when the save makes its condition true. Add a condition for it to run after edits."
  - `rules_history_triggerEdited`: "Edited by hand"

- [ ] **Step 1: Write the failing tests**
  - rule_edit_page_test: `the edit trigger box stores and reloads` (tick
    "After editing a dive", save, reopen: ticked; switch subject to sites:
    label reads "After editing a site").
  - rule_edit_page_test: `the no-condition note shows only with the edit
    trigger and no condition` (note text absent until the box is ticked;
    disappears once a condition is added).
  - rule_labels_test: `ruleTriggersLabel lists the edit trigger` for both
    subjects, joined after the others with ", ".
  - rule_history_page_test: `an edited run is labelled Edited by hand`.
  - rule_repository_test (only if not already covered):
    `an unknown trigger survives a save alongside afterEdit`.

- [ ] **Step 2: Run each file to verify they fail.**

- [ ] **Step 3: Implement** the third `_triggerBox`, the note (bodySmall,
  shown when `_triggers.contains(afterEdit) && _condition == null`), the
  label and history cases; add the strings to all 12 ARBs; `flutter gen-l10n`.

- [ ] **Step 4: Run each file to verify they pass.**

- [ ] **Step 5: Commit** `feat(rules): offer the after-edit trigger in the rule editor (#4411)`

---

### Task 4: Dive page save

**Files:**
- Modify: `lib/features/dive_log/presentation/pages/dive_detail_page_editing.dart:149-245` (`saveSitting`, existing-dive branch only)
- Test: `test/features/dive_log/presentation/pages/dive_page_rules_after_edit_test.dart` (new)

**Interfaces:**
- Consumes: `captureRulesAfterEdit(context, ref, subject: RuleSubject.dives, ids: {session.stored.id})`, `RulesAfterEdit.runAndReport()`.

- [ ] **Step 1: Write the failing widget tests**
  - `setting a wreck site on a dive adds the Wreck dive type`: a site with
    site type Wreck, a dive without a site, an afterEdit rule with
    condition `site.types` name = Wreck (build the `ScopedNode` /
    multi-hop `ConditionNode` the query parser yields for
    `site.types.name = "Wreck"`) and action add dive type Wreck. Save the
    dive with the site set through the page's sitting; expect the dive
    type stored and shown on the page, and the snackbar.
  - `removing Wreck from a wreck-site dive keeps it removed`: dive already
    at the wreck site with Wreck; remove it, save; expect it stays removed.

- [ ] **Step 2: Run to verify they fail.**

- [ ] **Step 3: Implement**: capture right before `undoMediaOnFailure(...)`
  (after the sync reads, context still mounted); call `runAndReport()`
  right after the commit check (`if (result == null) return;`), before the
  list refresh, so the refresh reads the rules' writes. If the page does
  not show the new dive type, invalidate `diveProvider(result.after.id)`
  when the run changed something.

- [ ] **Step 4: Run to verify they pass.**

- [ ] **Step 5: Commit** `feat(dive-log): run after-edit rules when a dive is saved (#4411)`

---

### Task 5: Site page save

**Files:**
- Modify: `lib/features/dive_sites/presentation/pages/site_detail_page_editing.dart:375-391` (`saveSitting`, not `_sendReaderSitting`)
- Test: `test/features/dive_sites/presentation/pages/site_page_rules_after_edit_test.dart` (new)

**Interfaces:**
- Consumes: `captureRulesAfterEdit(context, ref, subject: RuleSubject.sites, ids: {siteId})`.

- [ ] **Step 1: Failing test** `setting a country on a site runs the site
  rule`: afterEdit site rule (country = Egypt, add site tag); save the
  site's country through the sitting; expect the tag and
  `Rules changed this site: ...`.
- [ ] **Step 2: Run to verify it fails.**
- [ ] **Step 3: Implement**: capture before `saveSiteSitting`, `runAndReport()`
  after `if (result == null) return;` and before `_refreshSiteList`.
- [ ] **Step 4: Run to verify it passes.**
- [ ] **Step 5: Commit** `feat(sites): run after-edit rules when a site is saved (#4411)`

---

### Task 6: Bulk dive and bulk site edit, combined snackbar and Undo

**Files:**
- Modify: `lib/features/rules/presentation/run_rules_after_edit.dart` (add the undo helper)
- Modify: `lib/features/dive_log/presentation/pages/bulk_dive_edit_page_save.dart:437-490`
- Modify: `lib/features/dive_sites/presentation/pages/site_bulk_edit_page_save.dart:94-177`
- Test: `test/features/rules/presentation/run_rules_after_edit_test.dart` (helper), `test/features/dive_log/presentation/pages/bulk_edit_rules_after_edit_test.dart` (new), `test/features/dive_sites/presentation/pages/site_bulk_edit_page_test.dart`

**Interfaces:**
- Consumes: Task 2's `captureRulesAfterEdit`, `RulesAfterEdit.run()`, `bulkLine`.
- Produces:

```dart
/// Undoes [runId] (when not null) with [rules], then [undoEdit]. A rule
/// undo that throws stops there and rethrows, leaving the edit in place.
Future<void> undoRulesThenEdit({
  required RuleUndoService rules,
  required String? runId,
  required Future<void> Function() undoEdit,
});
```

- [ ] **Step 1: Failing tests**
  - helper: `undo runs the rule undo first, then the edit` (call order
    recorded); `a failing rule undo leaves the edit` (undoEdit not called,
    error rethrown); `no run id undoes only the edit`.
  - bulk dives: `bulk-setting a wreck site adds Wreck and one snackbar
    names the rules` (text holds `diveLog_bulkEdit_applied` and
    `Rules changed dives: <rule>`; exactly one SnackBar); `Undo restores
    the dives and marks the run undone` (no site, no Wreck, the
    `rule_runs` row has `undone_at` set); `a bulk save with no rule
    change shows today's snackbar` (text unchanged).
  - bulk sites: same three, with a site rule and `diveSites_bulkEdit_done`.
- [ ] **Step 2: Run each file to verify they fail.**
- [ ] **Step 3: Implement**: on both pages capture after the confirm
  dialog and before `service.apply` (read `ruleUndoServiceProvider` then
  too); after apply, `final rulesResult = await afterEdit.run();` before
  building the snackbar; append `afterEdit.bulkLine(rulesResult)` as a new
  line of the existing content; the existing Undo action calls
  `undoRulesThenEdit(rules: ..., runId: rulesResult?.runId, undoEdit: ...)`.
  On the dive page wrap that Undo in try/catch: log and show
  `diveLog_edit_snackbar_errorSaving`-style failure text (reuse an
  existing undo-failed string if one exists in the `diveLog_bulk` group;
  otherwise add `diveLog_bulkEdit_undoFailed` to all 12 ARBs). The site
  page's `_undo` already reports failures; route it through the helper.
  On the site page, show the Undo action when either sites changed or the
  rules changed something.
- [ ] **Step 4: Run each file to verify they pass.**
- [ ] **Step 5: Commit** `feat(rules): run after-edit rules on bulk edits with one Undo (#4411)`

---

### Task 7: Docs, format, PR

**Files:**
- Modify: the user-facing rules docs if the repo holds them (search
  `docs/` for "logbook rules" or "afterManualCreate"; the wiki page is
  outside the repo and is not edited here).

- [ ] **Step 1:** `dart format .` and `flutter analyze` on the changed
  files; expect no issues.
- [ ] **Step 2:** Capture screenshots (rule editor with the new box and the
  note, light and dark; the dive page snackbar after an edit; a bulk edit
  snackbar with the rules line; phone and desktop widths), following the
  PR screenshot rules in `CLAUDE.md`.
- [ ] **Step 3:** Commit the spec and plan if not yet committed, push, open
  the PR with `Closes #4411` and the screenshots embedded.
