# Retire the Deco Calculator Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline in one session. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Remove the Deco Calculator and send every saved way into it to the Dive Planner.

**Architecture:** The change is a deletion with three seams. Two small maps of retired ids (one for nav shortcuts, one for Planning tool addresses) are read by the nav order normalizer and by router redirects, so the redirect rules live in data and are unit tested without the app. Everything else is removal: the feature folder, its hub card, its shortcut, its text keys and its docs.

**Tech Stack:** Flutter, Riverpod, go_router, ARB localization (`flutter gen-l10n`), `flutter_test`.

**Spec:** `docs/design/specs/2026-12-25-retire-deco-calculator-design.md`

## Global Constraints

- Issue #6135, release v1.8.9.
- Kept text keys, names unchanged: `decoCalculator_waterType`, `decoCalculator_waterType_custom`, `decoCalculator_diveParameters`. Every other `decoCalculator_*` key, both `info_decoCalculator_*` keys, both `planning_card_decoCalculator_*` keys and `navShortcut_short_deco` are removed from all 12 ARB files.
- The tissue chart (`TissuePressureBarChart`, in `lib/features/dive_log/`) is not touched. `DecoInfoPanel` was first listed here too; it turned out to have no other caller and was removed after Task 6 (see the spec's correction).
- The path redirect is a plain redirect to `divePlannerLocation` (`/planning/dive-planner`). It never starts a new plan.
- Retired shortcut ids are NOT added to `kRenamedNavIds`; `withLegacyNavIds` must never write a retired id back.
- The path `/planning/deco-calculator` stays in `viewOnlyOpenRoutes`, as `/planning/gps-logger` does.
- Past specs, plans and release notes under `docs/` are not edited.
- Run only the test files named in each task, by path. Never a folder.
- Stage explicit file paths. `test/_pr_shots/` is a throwaway screenshot harness and is never staged.
- No em-dashes anywhere. No tool or model attribution in commits.

## Review Focus

1. **A `tool` query on a child route must not redirect or loop.** `/planning/dive-planner?tool=deco-calculator` stays on the planner. Pinned in Task 2.
2. **Retired shortcut and its replacement both stored.** `['shortcut:dive-planner', 'shortcut:deco-calculator']` and the reverse order each yield one `shortcut:dive-planner`, at the earlier position. Pinned in Task 1.
3. **A retired shortcut keeps its slot.** `['shortcut:deco-calculator', 'dives']` yields `shortcut:dive-planner` first, so a phone bottom-bar slot is not lost. Pinned in Task 1.
4. **An old link with extra query parameters.** `/planning?tool=deco-calculator&x=1` still goes to the planner; `/planning?tool=no-fly` is left alone. Pinned in Task 2.
5. **Saving never resurrects the retired id.** `withLegacyNavIds(['shortcut:dive-planner'])` returns the list unchanged. Pinned in Task 1.

---

### Task 1: Retired nav shortcut ids

**Files:**
- Modify: `lib/shared/widgets/nav/nav_id_aliases.dart`
- Modify: `lib/shared/widgets/nav/nav_destinations.dart` (`normalizeNavOrder`, about line 300)
- Modify: `lib/core/router/nav_shortcut_pages.dart` (`navShortcutRoute`, about line 140)
- Test: `test/shared/widgets/nav/nav_normalize_test.dart`
- Test: `test/shared/widgets/nav/nav_id_alias_test.dart`
- Test: `test/core/router/nav_shortcut_route_test.dart`

**Interfaces:**
- Produces, in `nav_id_aliases.dart`:
  - `const Map<String, String> kRetiredNavShortcutIds = {'deco-calculator': 'dive-planner'};` (catalog shortcut ids, without the `shortcut:` prefix)
  - `String? replacementForRetiredShortcutOrderId(String orderId)`: for `shortcut:<retired>` returns `shortcut:<replacement>`, otherwise null. The `shortcut:` prefix is `kNavShortcutIdPrefix` from `nav_shortcuts.dart`; if importing it creates a cycle, declare the prefix in `nav_id_aliases.dart` and have `nav_shortcuts.dart` re-use it.

- [ ] **Step 1: Write the failing tests**

In `nav_normalize_test.dart`, inside the group `normalizeNavOrder with shortcuts (#2936)`:

```dart
const withPlanner = ['shortcut:dive-planner', 'shortcut:gas-blender'];

test('a retired shortcut becomes its replacement in the same slot', () {
  final result = normalizeNavOrder(
    stored: ['shortcut:deco-calculator', 'dives'],
    movableIds: movableNavIds,
    shortcutOrderIds: withPlanner,
  );
  expect(result.take(2), ['shortcut:dive-planner', 'dives']);
});

test('a retired shortcut is dropped when its replacement is stored too', () {
  for (final stored in [
    ['shortcut:dive-planner', 'shortcut:deco-calculator'],
    ['shortcut:deco-calculator', 'shortcut:dive-planner'],
  ]) {
    final result = normalizeNavOrder(
      stored: stored,
      movableIds: movableNavIds,
      shortcutOrderIds: withPlanner,
    );
    expect(result.first, 'shortcut:dive-planner');
    expect(result.where((id) => id.startsWith('shortcut:')), [
      'shortcut:dive-planner',
    ]);
  }
});

test('a retired shortcut never replaces an id the build still knows', () {
  final result = normalizeNavOrder(
    stored: ['shortcut:deco-calculator'],
    movableIds: movableNavIds,
    shortcutOrderIds: ['shortcut:deco-calculator', 'shortcut:dive-planner'],
  );
  expect(result.first, 'shortcut:deco-calculator');
});
```

In `nav_id_alias_test.dart`:

```dart
test('a retired shortcut is never written back for older builds', () {
  expect(withLegacyNavIds(['shortcut:dive-planner', 'dives']), [
    'shortcut:dive-planner',
    'dives',
  ]);
});

test('retired shortcut order ids map to their replacement', () {
  expect(
    replacementForRetiredShortcutOrderId('shortcut:deco-calculator'),
    'shortcut:dive-planner',
  );
  expect(replacementForRetiredShortcutOrderId('shortcut:gas-blender'), isNull);
  expect(replacementForRetiredShortcutOrderId('deco-calculator'), isNull);
});
```

In `nav_shortcut_route_test.dart`, add a `'dive-planner'` page (`Text('Planner')`) to the `pages` map in `_pump`, then:

```dart
testWidgets('a retired shortcut opens its replacement', (tester) async {
  final router = await _pump(tester, '/shortcut/deco-calculator');
  expect(find.text('Planner'), findsOneWidget);
  expect(
    router.routerDelegate.currentConfiguration.uri.path,
    '/shortcut/dive-planner',
  );
});
```

- [ ] **Step 2: Run the three test files and confirm the new tests fail**

Run: `flutter test test/shared/widgets/nav/nav_normalize_test.dart test/shared/widgets/nav/nav_id_alias_test.dart test/core/router/nav_shortcut_route_test.dart`
Expected: the new tests fail (compile error on `replacementForRetiredShortcutOrderId`, then assertion failures once it exists).

- [ ] **Step 3: Implement**

- `nav_id_aliases.dart`: add the map and the function, with a doc comment that says why this map is separate from `kRenamedNavIds` (a rename is written back so an older build keeps the slot; a retirement written back would make an older build show the retired shortcut to everyone who pinned its replacement).
- `normalizeNavOrder`: at the top of the loop, read each stored id through `replacementForRetiredShortcutOrderId` only when `shortcutOrderIds` does not contain it. The existing duplicate check then drops a second copy. Extend the doc comment's list of guarantees with one line for this.
- `navShortcutRoute` redirect: an id with no page that is a key of `kRetiredNavShortcutIds`, whose replacement has a page, redirects to `shortcutLocation(replacement)` with the original query string kept; anything else unknown still goes to `kRootLocation`.

- [ ] **Step 4: Run the three test files and confirm they pass**

Same command as Step 2. Expected: all pass.

- [ ] **Step 5: Commit**

```bash
git add lib/shared/widgets/nav/nav_id_aliases.dart lib/shared/widgets/nav/nav_destinations.dart lib/core/router/nav_shortcut_pages.dart test/shared/widgets/nav/nav_normalize_test.dart test/shared/widgets/nav/nav_id_alias_test.dart test/core/router/nav_shortcut_route_test.dart
git commit -m "feat(planning): map retired nav shortcuts to their replacement"
```

---

### Task 2: Redirect the calculator's addresses to the planner

**Files:**
- Create: `lib/core/router/retired_planning_tools.dart`
- Modify: `lib/core/router/app_router.dart` (the `/planning` route about line 445, the `deco-calculator` route about line 497, and the `DecoCalculatorPage` import)
- Test: `test/core/router/retired_planning_tools_test.dart` (new)
- Test: `test/core/router/app_router_test.dart`

**Interfaces:**
- Produces, in `retired_planning_tools.dart`:
  - `const Map<String, String> kRetiredPlanningToolLocations = {'deco-calculator': divePlannerLocation};`
  - `String? retiredPlanningToolRedirect(Uri uri)`: when `uri.path` is exactly `/planning` and its `tool` query value is a key of the map, returns that location; otherwise null.

- [ ] **Step 1: Write the failing tests**

`retired_planning_tools_test.dart`:

```dart
test('the hub address of a retired tool goes to the planner', () {
  expect(
    retiredPlanningToolRedirect(Uri.parse('/planning?tool=deco-calculator')),
    '/planning/dive-planner',
  );
  expect(
    retiredPlanningToolRedirect(
      Uri.parse('/planning?tool=deco-calculator&x=1'),
    ),
    '/planning/dive-planner',
  );
});

test('a tool that still exists is left alone', () {
  expect(retiredPlanningToolRedirect(Uri.parse('/planning?tool=no-fly')), isNull);
  expect(retiredPlanningToolRedirect(Uri.parse('/planning')), isNull);
});

test('a child route is never redirected, so there is no loop', () {
  expect(
    retiredPlanningToolRedirect(
      Uri.parse('/planning/dive-planner?tool=deco-calculator'),
    ),
    isNull,
  );
});
```

In `app_router_test.dart`, next to the `gps-logger` assertion (about line 820), using the existing `redirect` helper:

```dart
expect(
  await redirect('deco-calculator', '/planning/deco-calculator'),
  '/planning/dive-planner',
);
expect(
  await redirect('/planning', '/planning?tool=deco-calculator'),
  '/planning/dive-planner',
);
expect(await redirect('/planning', '/planning?tool=no-fly'), isNull);
```

In the same file's `planning disclaimer gate` group: replace `decoCalculator` with `weightCalculator` and `/planning/deco-calculator` with `/planning/weight-calculator` in the two shell tests, rename the first to `'weight-calculator and the gas calculators share one gated shell'`, remove `'decoCalculator'` from the `names` list, and reword the group comment's "(the deco calculator, ...)" example.

- [ ] **Step 2: Run and confirm failure**

Run: `flutter test test/core/router/retired_planning_tools_test.dart test/core/router/app_router_test.dart`
Expected: the new file fails to compile; the new `app_router_test` assertions fail.

- [ ] **Step 3: Implement**

- Create `retired_planning_tools.dart` with the map and the function.
- In `app_router.dart`: give the `/planning` `GoRoute` `redirect: (context, state) => retiredPlanningToolRedirect(state.uri)`; replace the `deco-calculator` route with a redirect-only route (no `name`, no `builder`), commented like the `gps-logger` one; remove the `DecoCalculatorPage` import.

- [ ] **Step 4: Run and confirm pass**

Run: `flutter test test/core/router/retired_planning_tools_test.dart test/core/router/app_router_test.dart test/core/router/view_only_routes_test.dart`
Expected: all pass (the view-only tables still list `/planning/deco-calculator`, and the router still declares it).

- [ ] **Step 5: Commit**

```bash
git add lib/core/router/retired_planning_tools.dart lib/core/router/app_router.dart test/core/router/retired_planning_tools_test.dart test/core/router/app_router_test.dart
git commit -m "feat(planning): redirect the deco calculator's addresses to the dive planner"
```

---

### Task 3: Remove the calculator from the hub and the catalog, and delete it

**Files:**
- Delete: `lib/features/deco_calculator/` (8 files), `test/features/deco_calculator/` (6 files)
- Modify: `lib/features/planning/presentation/planning_tools.dart` (remove the `deco-calculator` `PlanningTool`)
- Modify: `lib/features/planning/presentation/pages/planning_page.dart` (remove the `_buildTool` case and the import; change the `queryParamKey` comment's example URL to `?tool=weight-calculator`)
- Modify: `lib/shared/widgets/nav/nav_shortcuts.dart` (remove the `_planningTool('deco-calculator', ...)` entry)
- Modify: `lib/core/router/nav_shortcut_pages.dart` (remove the `'deco-calculator'` page and its import)
- Modify tests: `test/features/planning/planning_page_test.dart`, `test/features/planning/planning_tool_embedding_test.dart`, `test/features/planning/presentation/widgets/planning_list_content_keyboard_test.dart`, `test/features/gas_calculators/presentation/info/calculator_info_test.dart`, `test/shared/widgets/nav/nav_selection_test.dart`, `test/shared/widgets/nav/nav_shortcuts_test.dart`

**Interfaces:**
- Consumes: Task 1's `kRetiredNavShortcutIds` and Task 2's redirects, which now take effect for real users because the catalog no longer knows `deco-calculator`.

- [ ] **Step 1: Write the failing tests**

In `planning_page_test.dart`:
- Change the test `hub leads with New plan and recent saved plans`: its last assertion becomes `expect(find.text('Deco Calculator'), findsNothing);` followed by `expect(find.text('Weight Calculator'), findsOneWidget);`, with the comment "The Deco Calculator was retired (#6135); the other calculators remain."
- Add to the `desktop split view` group:

```dart
testWidgets('a retired tool id builds no pane', (tester) async {
  final router = await pumpWide(tester);
  router.go('/planning?tool=deco-calculator');
  await tester.pumpAndSettle();
  expect(find.byType(PlanningToolPane), findsNothing);
  expect(find.text('Select a tool to get started'), findsOneWidget);
});
```

In `nav_shortcuts_test.dart`, add:

```dart
test('the deco calculator shortcut is retired (#6135)', () {
  expect(navShortcutById('deco-calculator'), isNull);
  expect(navShortcutById(kRetiredNavShortcutIds['deco-calculator']!), isNotNull);
});
```

- [ ] **Step 2: Run and confirm failure**

Run: `flutter test test/features/planning/planning_page_test.dart test/shared/widgets/nav/nav_shortcuts_test.dart`
Expected: the three new or changed assertions fail.

- [ ] **Step 3: Remove the calculator**

Delete the two folders with `git rm -r`, then make the `lib/` edits listed under Files.

- [ ] **Step 4: Update the tests that used the calculator as their example**

- `planning_page_test.dart`: drop the `deco_calculator_providers.dart` import and the test `deco calculator environment defaults to legacy standard water`. In the remaining tests replace the calculator with the Weight Calculator: id `weight-calculator`, title `Weight Calculator`, route `/planning/weight-calculator`, stub page text `weight calculator page`. In `a tool opens beside the list, not over it`, assert `find.byType(PlanningToolPane)` finds one widget instead of the text `Dive Parameters`. Remove the `'deco-calculator'` entry from the `every tool id resolves to its own pane` map.
- `planning_tool_embedding_test.dart`: remove the `'deco calculator'` entry and the import; the test at about line 101 pumps another embedded tool already in the map.
- `planning_list_content_keyboard_test.dart`: start from the row the test's keyboard walk needs (read the file; keep its shape, replacing `deco-calculator` with the id of the row tapped).
- `calculator_info_test.dart`: remove the import and the deco half of `the deco calculator and surface interval tool have sheets`; rename it `the surface interval tool has a sheet`.
- `nav_selection_test.dart`: rename the `_deco` fixture to `_weight` with `weight-calculator` in its id, route, extra path and `queryValue`, and update the two tests that use it.
- `nav_shortcuts_test.dart`: remove `'deco-calculator'` from the `long` set.

- [ ] **Step 5: Analyze and run the touched tests**

Run: `flutter analyze`
Expected: no issues. An unused import, or a planner method left with no caller, is fixed here (the spec: remove a method only if nothing calls it).

Run: `flutter test test/features/planning/planning_page_test.dart test/features/planning/planning_tool_embedding_test.dart test/features/planning/presentation/widgets/planning_list_content_keyboard_test.dart test/features/gas_calculators/presentation/info/calculator_info_test.dart test/shared/widgets/nav/nav_selection_test.dart test/shared/widgets/nav/nav_shortcuts_test.dart test/core/router/nav_shortcut_pages_test.dart test/core/router/app_router_test.dart`
Expected: all pass.

- [ ] **Step 6: Commit**

Stage the deletions (already staged by `git rm`) and each modified file by path, then:

```bash
git commit -m "feat(planning): remove the deco calculator in favour of the dive planner"
```

Check `git show --stat HEAD` shows no `goldens/` or `_pr_shots` line.

---

### Task 4: Remove the calculator's text keys

**Files:**
- Modify: all 12 `lib/l10n/arb/app_*.arb`
- Regenerate: `lib/l10n/arb/app_localizations*.dart` (`flutter gen-l10n`)
- Modify: `test/l10n/kept_english_values.dart` (remove `'decoCalculator_ppO2Danger@fr'`)

- [ ] **Step 1: Confirm the removal set**

For every key in `app_en.arb` matching `decoCalculator_*`, `info_decoCalculator_*`, `planning_card_decoCalculator_*` or `navShortcut_short_deco`, search `lib/` and `test/` (outside `lib/l10n/arb/`) for a use. Expected: only the three kept keys in Global Constraints have one. Any other key with a use is kept too, and noted in the commit message.

- [ ] **Step 2: Remove the keys from every ARB file**

Use a throwaway Python script in the scratchpad (run with `python3.14`, files opened with `newline=''` and `encoding='utf-8'`) that removes, textually, each removal-set key's line and its `@key` metadata block (brace-balanced), leaving every other byte alone. After it runs, for each file: `json.load` succeeds, and the set of removed keys equals the removal set exactly (a locale that never had a key is fine).

- [ ] **Step 3: Regenerate and verify**

Run: `flutter gen-l10n`, then `flutter analyze`
Expected: no issues, which proves no remaining code reads a removed key.

Run: `flutter test test/features/settings/presentation/conflicts/conflict_enum_labels_test.dart` and the `test/l10n/` guard files that read every ARB (list them with `ls test/l10n/*_test.dart`, run each by path).
Expected: all pass. A guard that keeps a list of keys naming a removed one is updated.

- [ ] **Step 4: Commit**

```bash
git add lib/l10n/arb test/l10n/kept_english_values.dart
git commit -m "chore(l10n): remove the deco calculator's text"
```

(`lib/l10n/arb` holds only ARB and generated localization files, so the folder is safe to stage whole here.)

---

### Task 5: Docs and comments

**Files:**
- Modify: `docs/user/planning.md` (table row at line 26; the `## Deco Calculator` section from line 440 to the next `---`; the sentence at line 553 listing tools whose entries are kept while the app is open)
- Modify: `docs/user/settings.md:88` (drop "deco calculator" from the list)
- Modify: `docs/developer/navigation.md:238` (the route row becomes a redirect row, in the style of any existing redirect row there, or is removed if the table lists no redirects)
- Modify: `docs/contributing/roadmap.md` section 11.2 (add one line: retired in v1.8.9, issue #6135, the Dive Planner's Quick plan covers the single-level case)
- Modify comments that name the calculator as a living thing: `lib/features/planner/presentation/start_new_plan.dart`, `lib/features/dive_planner/presentation/widgets/simple_plan_dialog.dart`, `lib/features/planner/domain/services/plan_engine.dart:790`, `lib/shared/widgets/nav/nav_selection.dart:10`, `lib/shared/widgets/nav/nav_destinations.dart:61,80`, and any hit of `grep -rni "deco calculator\|deco-calculator" lib` outside the retired-id maps and the redirect route.

- [ ] **Step 1: Make the edits.** In `docs/user/planning.md`, where the Quick Plan paragraph said "as in the planner's Quick Plan" from the calculator's side, make sure the planner's own Quick plan description still stands alone, and add one sentence there: "Quick plan replaces the former Deco Calculator for a single-level dive."
- [ ] **Step 2: Verify.** Run: `python3.14 scripts/checks/check_docs_links.py` and any other `scripts/checks/` doc check named in `scripts/README.md` for user docs. Expected: ok. Run `grep -rn "#deco-calculator" docs lib` and fix any link to the removed heading.
- [ ] **Step 3: Commit**

```bash
git add docs/user/planning.md docs/user/settings.md docs/developer/navigation.md docs/contributing/roadmap.md <each comment-only lib file by path>
git commit -m "docs(planning): describe the dive planner as the one place to work out a dive"
```

---

### Task 6: Final checks and screenshots

- [ ] **Step 1:** `dart format .` then `flutter analyze`. Expected: no changes outside this branch's files, no issues.
- [ ] **Step 2:** Run every test file this plan created or changed, by path, in one command. Expected: all pass.
- [ ] **Step 3:** Capture the after screenshots: `flutter test test/_pr_shots/planning_hub_shots_test.dart --update-goldens --dart-define=STAGE=after`, copy `goldens/*-after.png` to the scratchpad `shots/` folder, look at them.
- [ ] **Step 4:** Delete `test/_pr_shots/` and confirm `git status --porcelain` is clean.

---

## Execution notes

What was built differs from the tasks above in these places:

- **Task 1:** `kNavShortcutIdPrefix` moved from `nav_shortcuts.dart` to
  `nav_id_aliases.dart` to avoid an import cycle. `nav_shortcut_route_test.dart`
  wraps its app in a `ProviderScope`, because the replacement shortcut is a
  planning page and the route gates it, and gained a test that the query is
  kept.
- **Task 2:** the router assertions are their own test in the planning group of
  `app_router_test.dart`, not beside the `gps-logger` line.
- **Task 3:** the desktop hub tests use Surface Interval, not the Weight
  Calculator: the weight pane's spinner never settles under `pumpAndSettle`.
  The "hub is covered" assertions check that Surface Interval is absent, since
  a check for the Deco Calculator would now pass for the wrong reason. The
  shortcut catalog count pin went from 43 to 42.
- **Task 4:** the removal set was 31 keys: `decoCalculator_ppO2Danger` had only
  its `kept_english_values.dart` entry as a user. Only the tests tied to changed
  files were run locally, not every `test/l10n` guard.
- **After Task 6:** `DecoInfoPanel`, its test and two text keys were removed
  (see the spec's correction). The tissue chart's bar area height became a
  constant, since the panel was the only caller that set it.
- **Review:** the user guide's opening paragraph still listed the calculator
  under another name ("a quick decompression calculator"); removed.
- **Later review:** the redirect-only page routes are built from
  `kRetiredPlanningToolLocations` instead of one hand-written route, so a map
  entry covers both of a tool's addresses. Tests now drive a router through
  the retired addresses, check every retired shortcut's replacement has a
  page, and name the retired addresses in the view-only cases. The user guide
  says which readouts the planner does not show.
