# Remove the Pre-Dive Entry Point from the Trip Page Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The trip Checklist tab shows trip to-dos only; the "Pre-dive checklist" button and everything that exists only for it are gone.

**Architecture:** Delete the button from `_ChecklistTab`, delete its l10n key, flip the tests that expected it, then drop the `tripId` parameter from `showStartSessionSheet`, which no caller passes once the button is gone. The session entity, repository, table column, sync and agent-access writes keep `tripId` untouched.

**Tech Stack:** Flutter, Riverpod, gen-l10n ARB files.

**Spec:** `docs/design/specs/2026-12-05-pre-dive-trip-entry-removal-design.md`

## Global Constraints

- Do not touch `pre_dive_sessions.trip_id`, `PreDiveSession.tripId`, `PreDiveSessionRepository.startSession(tripId:)`, the sync serializer or agent-access writes.
- Run only the test files this plan changes, by path. Never a folder or the whole suite.
- No em-dashes in any text written. No attribution lines in commits.
- `dart format .` before each commit.

## Review Focus

- Trip Checklist tab with zero to-dos: the tab must still render the panel's empty state with nothing above it (no stray gap or leftover padding). Covered by the flipped test in Task 1, which pumps `testTrip` with no checklists.
- Trip page with the edit switch on: the Checklist tab must show no actions at all now. Covered by the flipped unlock assertion in Task 1.
- Other locales: a leftover `trips_detail_preDive_action` in any of the 12 ARB files breaks gen-l10n consistency. Covered by the grep in Task 1 Step 6.

---

### Task 1: Remove the button from the trip Checklist tab

**Files:**
- Modify: `lib/features/trips/presentation/widgets/trip_detail_tabs.dart` (imports line 6; `_ChecklistTab` around lines 163-195)
- Modify: all 12 `lib/l10n/arb/app_*.arb` (delete `trips_detail_preDive_action` and any `@trips_detail_preDive_action`)
- Regenerate: `lib/l10n/arb/app_localizations*.dart`
- Modify: `test/l10n/kept_english_values.dart:271` (delete the `trips_detail_preDive_action@nl` entry)
- Test: `test/features/trips/presentation/pages/trip_detail_page_test.dart:147-158`
- Test: `test/features/trips/presentation/pages/trip_detail_page_unlock_test.dart:113-123` and `:544-554`

**Interfaces:**
- Consumes: nothing.
- Produces: no caller of `showStartSessionSheet` passes `tripId` (Task 2 relies on this).

- [ ] **Step 1: Flip the trip page test.** Rename it `'the Checklist tab shows trip to-dos only'` and change the button assertion:

```dart
expect(find.text('Pre-dive checklist'), findsNothing);
expect(find.byType(TripChecklistsPanel), findsOneWidget);
```

- [ ] **Step 2: Flip the unlock tests.** In the test at line 113, replace the comment and assertion with `expect(find.text('Pre-dive checklist'), findsNothing);`. In the test at line 544, replace the button assertion with `expect(find.byType(TripChecklistsPanel), findsOneWidget);` (keep the `takeException` check). Use the literal string, not the l10n getter, since the getter is being deleted.

- [ ] **Step 3: Run both test files, expect FAIL** (the button is still there).

Run: `flutter test test/features/trips/presentation/pages/trip_detail_page_test.dart test/features/trips/presentation/pages/trip_detail_page_unlock_test.dart`

- [ ] **Step 4: Remove the button.** `_ChecklistTab.build` returns `SingleChildScrollView(padding: EdgeInsets.all(16), child: TripChecklistsPanel(trip: trip, editing: editing))`. Update its doc comment to say it is the trip's to-do list. Delete the `start_session_sheet.dart` import.

- [ ] **Step 5: Delete the l10n key** from all 12 ARB files and the `kept_english_values.dart` entry, then regenerate with `flutter gen-l10n`.

- [ ] **Step 6: Confirm the key is gone.**

Run: `grep -rn "trips_detail_preDive_action" lib test`
Expected: no output.

- [ ] **Step 7: Run both test files, expect PASS** (same command as Step 3), plus `flutter analyze lib/features/trips test/features/trips`.

- [ ] **Step 8: Commit.**

```bash
git add lib/features/trips/presentation/widgets/trip_detail_tabs.dart lib/l10n/arb test/l10n/kept_english_values.dart test/features/trips/presentation/pages/trip_detail_page_test.dart test/features/trips/presentation/pages/trip_detail_page_unlock_test.dart
git commit -m "fix(trips): remove the pre-dive checklist button from the trip Checklist tab"
```

### Task 2: Drop the unused tripId parameter from the start sheet, note the spec

**Files:**
- Modify: `lib/features/pre_dive/presentation/widgets/start_session_sheet.dart` (lines 30-45, 64-68, 170)
- Modify: `docs/design/specs/2026-07-16-pre-dive-checklist-design.md:248-249`

**Interfaces:**
- Consumes: Task 1's guarantee that no caller passes `tripId`.
- Produces: `Future<void> showStartSessionSheet(BuildContext context, {String? diveId})`.

- [ ] **Step 1: Remove the parameter.** Delete `tripId` from `showStartSessionSheet`, from `_StartSessionSheet`'s field and constructor, and the `tripId: widget.tripId` argument to `startSession`. The repository's `startSession(tripId:)` stays (it defaults to null). The fake repository in `start_session_sheet_test.dart` keeps its `tripId` parameter because it overrides the real signature.

- [ ] **Step 2: Note the spec.** Under the "Trips" entry point in the July spec, append: `Removed 2026-12-05: see 2026-12-05-pre-dive-trip-entry-removal-design.md.`

- [ ] **Step 3: Verify.**

Run: `flutter analyze lib/features/pre_dive && flutter test test/features/pre_dive/presentation/widgets/start_session_sheet_test.dart`
Expected: no issues; all tests pass.

- [ ] **Step 4: Commit.**

```bash
git add lib/features/pre_dive/presentation/widgets/start_session_sheet.dart docs/design/specs/2026-07-16-pre-dive-checklist-design.md docs/design/specs/2026-12-05-pre-dive-trip-entry-removal-design.md docs/design/plans/2026-12-05-pre-dive-trip-entry-removal.md
git commit -m "refactor(pre-dive): drop the start sheet's unused tripId parameter"
```
