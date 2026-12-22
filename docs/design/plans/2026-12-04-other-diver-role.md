# Other Diver Role Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a built-in Other Diver dive role for people who were on the dive without being the diver's buddy, and keep them out of the buddy statistics.

**Architecture:** Other Diver is a tenth seeded row in `dive_roles`. It ranks first in `DiveRoleSet`'s canonical order, so `dive_buddies.role` (the primary role) is `otherDiver` exactly when the person holds it. One SQL helper spells "this link counts as a buddy" and the three buddy statistics read it.

**Tech Stack:** Flutter, Drift (SQLite), flutter_test, ARB l10n.

**Spec:** `docs/design/specs/2026-12-04-other-diver-role-design.md` (issue #5361)

## Global Constraints

- Role id `otherDiver`, constant `DiveRole.otherDiverId`; English name "Other Diver"; seed `sort_order` 9.
- No schema version bump and no migration rung: the seed re-runs on every open via `_assertDiveRoleVocabularySchema`.
- l10n key `diveRole_builtin_otherDiver` in all 12 ARB files (en, ar, de, es, fr, he, hu, it, ja, nl, pt, zh), inserted beside the other `diveRole_builtin_*` keys of each file.
- Statistics that skip Other Divers: Solo vs buddy (count, drill-in ids, focus factor rows), Top Buddies (Insights and home panel share `getTopBuddies`), the observation inputs' buddies. Nothing else changes.
- Run only the test files you changed; never a folder or the suite.

## Review Focus

1. A person linked to one dive by two `dive_buddies` rows, one `otherDiver` and one `buddy` (legacy multi-row data): they count as a buddy on that dive, since one row counts. Test in Task 3.
2. Other Diver beside Instructor on one person: primary is `otherDiver`, so they are not a buddy. Test in Task 2 (`primary`) and Task 3 (stats).
3. A dive whose only person is an Other Diver and whose own role is Solo reads as solo; without the Solo role it reads as not recorded, never as buddy. Test in Task 3.
4. An import or merge delivering `{buddy, otherDiver}` together keeps only `otherDiver`. Test in Task 2 (`normalize`, `union`, `accumulate`).
5. The own-role picker still shows Other Diver when the dive already holds it (agent write or import). Test in Task 4.

---

### Task 1: The role, its seed and its name

**Files:**
- Modify: `lib/features/dive_roles/domain/entities/dive_role.dart`
- Modify: `lib/core/database/tables/buddy_tables.dart` (`kSeedBuiltInDiveRolesSql` and its "nine" doc line)
- Modify: `lib/features/dive_roles/presentation/dive_role_display.dart`
- Modify: `lib/l10n/arb/app_{en,ar,de,es,fr,he,hu,it,ja,nl,pt,zh}.arb`, then regenerate with `flutter gen-l10n`
- Test: `test/features/dive_roles/domain/entities/dive_role_test.dart`, `test/features/dive_roles/data/repositories/dive_role_repository_test.dart`, `test/features/dive_roles/presentation/providers/dive_role_providers_test.dart`, `test/core/database/migration_v103_dive_roles_test.dart`

**Interfaces:**
- Produces: `DiveRole.otherDiverId = 'otherDiver'`, appended last to `DiveRole.builtInIds`; `DiveRole.othersOnlyIds = {otherDiverId}` (roles that describe someone else and never the diver).

- [ ] **Step 1: Update the tests pinning the built-in set.** `dive_role_test`: the list gains `DiveRole.otherDiverId` last, test renamed "ten seeded roles"; add `expect(DiveRole.othersOnlyIds, {DiveRole.otherDiverId})`. The repository, providers and v103 tests change 9 to 10. Add a display test (beside the existing ones for `diveRoleDisplayName` or in `dive_role_test` if none) that `otherDiver` renders "Other Diver" in English.
- [ ] **Step 2: Run those four files; expect FAIL** on the missing constant and the counts.
- [ ] **Step 3: Implement.** Constant, list entry, `othersOnlyIds`; seed row `UNION ALL SELECT 'otherDiver', 'Other Diver', 9`; display arm `DiveRole.otherDiverId => l10n.diveRole_builtin_otherDiver`. ARB values: en "Other Diver", ar "غواص آخر", de "Anderer Taucher", es "Otro buzo", fr "Autre plongeur", he "צולל אחר", hu "Másik búvár", it "Altro subacqueo", ja "他のダイバー", nl "Andere duiker", pt "Outro Mergulhador", zh "其他潜水员". Update the doc comments that say "nine" or list the six/nine ids.
- [ ] **Step 4: Run the four files; expect PASS.**
- [ ] **Step 5: Commit** `feat(dive-roles): add the built-in Other Diver role`.

### Task 2: Ordering and combination rules

**Files:**
- Modify: `lib/features/dive_roles/domain/services/dive_role_set.dart`
- Modify: `lib/features/dive_roles/data/diver_role_set_sql.dart` (`_rankSql`)
- Test: `test/features/dive_roles/domain/services/dive_role_set_test.dart`, `test/features/dive_roles/data/diver_role_set_sql_test.dart`

**Interfaces:**
- Consumes: `DiveRole.otherDiverId` (Task 1).
- Produces: rank order Other Diver, then the other built-ins in `builtInIds` order, then custom ids, then Buddy. `normalize` drops Buddy beside Other Diver.

- [ ] **Step 1: Write failing tests** in `dive_role_set_test`:
  - `normalize(['instructor', 'otherDiver'])` equals `['otherDiver', 'instructor']`; `normalize(['uuid-x', 'otherDiver'])` equals `['otherDiver', 'uuid-x']`.
  - `normalize(['buddy', 'otherDiver'])` equals `['otherDiver']`; `union([['buddy'], ['otherDiver']])` equals `['otherDiver']`; `accumulate(['buddy', 'otherDiver'])` equals `['otherDiver']`.
  - `primary(['instructor', 'otherDiver'])` is `'otherDiver'`.
  - `toggle(['buddy'], 'otherDiver')` equals `['otherDiver']`; `toggle(['otherDiver'], 'buddy')` equals `['buddy']`; `toggle(['instructor'], 'otherDiver')` equals `['otherDiver', 'instructor']`; `toggle(['solo'], 'otherDiver')` equals `['otherDiver']`.
  - `resolve(scalar: 'otherDiver', junction: ['otherDiver', 'instructor'])` returns both.
- [ ] **Step 2: Run `dive_role_set_test`; expect FAIL.**
- [ ] **Step 3: Implement** `_rank`: `otherDiver` gets -1. `normalize`: after the Solo rule, drop `buddy` when `otherDiver` is present. `toggle` needs no Buddy rule of its own: `normalize` already drops Buddy when Other Diver is added, and adding Buddy must remove Other Diver explicitly (`set.remove(otherDiverId)` when ticking `buddyId`). `_rankSql`: a `WHEN 'otherDiver' THEN -1` arm. Update the class doc ("generic Buddy role last", "Other Diver first").
- [ ] **Step 4: Run both files; expect PASS.** `diver_role_set_sql_test` checks SQL parity with Dart over `builtInIds`, so it covers `_rankSql` once `otherDiver` is in the universe.
- [ ] **Step 5: Commit** `feat(dive-roles): rank Other Diver first and keep it apart from Buddy`.

### Task 3: Buddy statistics skip Other Divers

**Files:**
- Create: `lib/features/dive_roles/data/buddy_link_counts_sql.dart`
- Modify: `lib/features/insights/data/repositories/insights_repository_chart_dives.dart` (`_soloBuddyColumnsSql`)
- Modify: `lib/features/insights/data/repositories/insights_repository.dart` (`getTopBuddies`)
- Modify: `lib/features/insights/data/repositories/observation_inputs_queries.dart` (`_buddiesByDive`)
- Test: Create `test/features/insights/data/repositories/other_diver_buddy_stats_test.dart`; `test/features/dive_roles/data/buddy_link_counts_sql_test.dart`

**Interfaces:**
- Consumes: `DiveRole.otherDiverId`.
- Produces: `String buddyLinkCountsSql(String alias)` returning `"($alias.role IS NULL OR $alias.role <> 'otherDiver')"`, binding no parameters.

- [ ] **Step 1: Write the failing tests.** `buddy_link_counts_sql_test`: the helper's exact string for alias `db`. `other_diver_buddy_stats_test` (fixtures modelled on `solo_vs_buddy_count_test.dart`: in-memory DB, diver, dives, buddies, `dive_buddies` rows with an explicit `role`):
  - Dive A: only Sam as `otherDiver`, own role `solo`. Dive B: only Sam as `otherDiver`, no own role. Dive C: Ana as `buddy`. Dive D: Sam with two rows, `otherDiver` and `buddy`. Dive E: Lee as `otherDiver` (primary of Other Diver + Instructor).
  - `getSoloVsBuddyCount()` gives solo 1 (A), buddy 2 (C, D), notRecorded 2 (B, E).
  - `getSoloVsBuddyDiveIds()` gives solo `[A]`, buddy `{C, D}`, notRecorded `{B, E}`.
  - `getFocusFactorRows(...)`: `buddyKey` is `'solo'` for A, `'buddy'` for C and D, null for B and E.
  - `getTopBuddies()`: Ana 1 dive, Sam 1 dive (D only), Lee absent.
  - `ObservationInputsQueries.dives()`: A, B and E have no buddies; D lists Sam once.
- [ ] **Step 2: Run both files; expect FAIL.**
- [ ] **Step 3: Implement.** Helper with a doc comment naming the rule and the spec. `_soloBuddyColumnsSql`: `EXISTS (SELECT 1 FROM dive_buddies db WHERE db.dive_id = d.id AND ${buddyLinkCountsSql('db')})` (the const becomes a final top-level string). `getTopBuddies` and `_buddiesByDive`: add `AND ${buddyLinkCountsSql('db')}` to the WHERE. Update each doc comment with one line saying Other Divers are not buddies (#5361).
- [ ] **Step 4: Run both new files plus `solo_vs_buddy_count_test`, `insights_repository_top_buddies_test`, `focus_factor_rows_test`, `observation_inputs_queries_test`, `insights_repository_chart_dives_test`; expect PASS.**
- [ ] **Step 5: Commit** `feat(insights): leave Other Divers out of the buddy statistics`.

### Task 4: The own-role picker leaves Other Diver out

**Files:**
- Modify: `lib/features/dive_roles/presentation/widgets/dive_role_selector_sheet.dart` (`showDiveRoleSelector`)
- Modify: `lib/features/buddies/presentation/widgets/buddy_picker.dart` (the `selectMyRole` call near line 347)
- Modify: `lib/features/dive_log/presentation/pages/bulk_dive_edit_page_form.dart` (the `selectMyRole` call near line 589)
- Test: `test/features/dive_roles/presentation/widgets/dive_role_selector_sheet_test.dart`

**Interfaces:**
- Consumes: `DiveRole.othersOnlyIds`.
- Produces: `showDiveRoleSelector(..., Set<String> omitRoleIds = const {})`: roles in it are not offered unless in `selectedRoleIds` or `keepRoleIds`.

- [ ] **Step 1: Write failing tests:** with `omitRoleIds: {DiveRole.otherDiverId}` and a role list containing it, the sheet shows no "Other Diver" row; with the same and `selectedRoleIds: ['otherDiver']`, the row shows ticked; without `omitRoleIds` it shows.
- [ ] **Step 2: Run the file; expect FAIL** (no such parameter).
- [ ] **Step 3: Implement** by filtering `roles` before `visibleBuiltIns`, keeping selected and kept ids. Both own-role callers pass `omitRoleIds: DiveRole.othersOnlyIds`.
- [ ] **Step 4: Run the file; expect PASS.**
- [ ] **Step 5: Commit** `feat(dive-roles): keep Other Diver out of the diver's own role picker`.

### Task 5: Checks and after screenshots

- [ ] **Step 1:** `dart format .`, `flutter analyze` (expect no issues).
- [ ] **Step 2:** Re-run the throwaway golden `test/zz_tmp_shots/role_sheet_shot_test.dart` with `--update-goldens`, copy `role_sheet_{light,dark}.png` to the scratchpad as `01-role-picker-after-phone.png` and `01-role-picker-after-dark-phone.png`, then delete `test/zz_tmp_shots/`.
- [ ] **Step 3:** `git status` shows no stray files; commit any format-only changes as `style: format`.
