# Sync Row Last Synced Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** When the Settings > Data Sync row shows a problem, a second line keeps the last successful sync time.

**Architecture:** The pure `syncRowStatus` carries `lastSync` on its `syncAttention` status and the status says whether to show it (`showsLastSync`). A pure text helper turns that into "Last synced {when}" or "Not synced yet", and `DataRowTile` draws it as an optional second line under the status sentence, so the Sign in again action layout is unchanged.

**Tech Stack:** Flutter, Riverpod, ARB l10n (12 locales).

**Spec:** `docs/design/specs/2026-12-06-sync-row-last-synced-design.md`

## Global Constraints

- Problem reasons that get the line: syncNeedsPassphrase, syncAwaitingAdoption, syncSignedOut, syncFailed, syncConflicts, syncPeersHeld.
- syncOffline keeps its single line (its sentence already names the time).
- New string `settings_data_sync_lastSynced` = "Last synced {when}", translated in every locale, inserted beside `settings_data_sync_status_synced` in each ARB.
- `{when}` uses the row's mid-sentence relative time (`settings_data_time_justNow` under a minute, `relativeAgo` otherwise).
- No lastSync reads "Not synced yet" (`dataHealth_sync_neverSynced`).

## Review Focus

- A signed-out row on a narrow phone at large text: reason, Sign in again and the new line all fit with no overflow. Pinned in Task 2.
- Offline row: still one line, no repeated time. Pinned in Tasks 1 and 2.
- Healthy rows: no second line. Pinned in Task 2.
- A sync under a minute ago reads "Last synced just now" (lowercase). Pinned in Task 1.

---

### Task 1: Status and text

**Files:**
- Modify: `lib/features/settings/domain/data_health/data_row_status.dart`
- Modify: `lib/features/settings/presentation/widgets/data_health/data_row_status_text.dart`
- Modify: `lib/l10n/arb/app_*.arb` (12 files), regenerate with `flutter gen-l10n`
- Test: `test/features/settings/domain/data_health/data_row_status_test.dart`, `test/features/settings/presentation/widgets/data_health/data_row_status_text_test.dart`

**Interfaces:**
- Produces: `bool get DataRowStatus.showsLastSync` (true for `syncAttention` whose `health.reason != syncOffline`); `String? dataRowDetailText(AppLocalizations l10n, DataRowStatus status, DateTime now)` (null unless `showsLastSync`).

- [ ] **Step 1: failing tests.** In `syncRowStatus` group: `'problem reasons keep the last sync for a second line'` asserts, for the six reasons, `s.when == at` and `s.showsLastSync`; offline asserts `showsLastSync` false; a healthy `syncWithOne` asserts false. In the text test: `'a problem row adds when it last synced'` expects `'Last synced 3h ago'`-style output for a 3-hour-old lastSync (use the en string exactly as `relativeAgo` renders), `'Last synced just now'` under a minute, `'Not synced yet'` with null `when`, and null for offline and healthy.
- [ ] **Step 2:** run both files, expect FAIL.
- [ ] **Step 3:** set `when: lastSync` on the `syncAttention` return, add the getter, the ARB key in all locales, `flutter gen-l10n`, and `dataRowDetailText`.
- [ ] **Step 4:** run both files, expect PASS.
- [ ] **Step 5:** commit `feat(settings): problem Sync status keeps the last sync time`.

### Task 2: Second line on the Data page

**Files:**
- Modify: `lib/features/settings/presentation/widgets/data_row_tile.dart` (optional `String? detail`, a second `Text` under the subtitle in both the plain and the action layouts)
- Modify: `lib/features/settings/presentation/pages/data_section_content.dart` (`feature()` passes `detail: dataRowDetailText(l10n, status, now)`)
- Test: `test/features/settings/presentation/pages/data_section_content_test.dart`

- [ ] **Step 1: failing tests** in the Sign in again group, with `lastSync` three days before now: `'a paused sync row says when it last synced'` finds `'Sync paused: sign in again'` and `'Last synced 3d ago'`-style text in the Sync row; the narrow-phone test also finds the line and no exception; `'an offline sync row keeps one line'` finds no `'Last synced'` text; the healthy `'sync row names the only peer'` finds no `'Last synced'` text.
- [ ] **Step 2:** run the file, expect FAIL.
- [ ] **Step 3:** implement the tile field and the page wiring.
- [ ] **Step 4:** run the file, expect PASS; `dart format .`, `flutter analyze`.
- [ ] **Step 5:** commit `feat(settings): Sync row shows the last sync under a problem`.
