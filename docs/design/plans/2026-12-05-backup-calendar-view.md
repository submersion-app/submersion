# Backup History Calendar View Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline in one session. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a List / Calendar switch to Settings > Backups > History, where Calendar shows one month of backup days (filled, count, pin marker) and lists the selected day's backups with the existing rows.

**Architecture:** A pure function groups `BackupRecord`s by local date. A stateless month grid draws one month from those groups. A stateful calendar view owns the shown month and selected day, keeps them valid as the history reloads, and lays out grid plus day list. `BackupHistorySection` adds the switch, persisted per device through `BackupPreferences`, and hands both views the same row builder.

**Tech Stack:** Flutter, Riverpod (`lib/core/providers/provider.dart`), `intl` `DateFormat`, SharedPreferences via `BackupPreferences`.

**Spec:** `docs/design/specs/2026-12-05-backup-calendar-view-design.md`

## Global Constraints

- No change to how backups are made, stored, pruned or listed; both views read `backupHistoryProvider`.
- Days group by the LOCAL date of `BackupRecord.timestamp` (`DateTime(t.year, t.month, t.day)` after `toLocal()`).
- Colours from `Theme.of(context).colorScheme` roles, text on fills from `foregroundOn`; spacing and radii from `Spacing` / `Radii` (`lib/core/theme/spacing.dart`). No literals (docs/developer/ui-conventions.md).
- Weekday columns start at `firstWeekdayOf(context)` (`lib/core/presentation/localizations/week_start_material_localizations.dart`).
- Every new string goes in `app_en.arb` and all 11 other ARBs (ar, de, es, fr, he, hu, it, ja, nl, pt, zh; ar needs two/few/many plural branches); run `flutter gen-l10n` last, after every ARB has its translation.
- Files stay under 400 lines; `backup_history_section.dart` must not grow past it.

## Review Focus

1. A backup at 23:30 local under `TZ=Australia/Sydney` (CI's zone) must land on its own local day: Task 1 test.
2. Deleting the last backup of the selected day: selection moves to the newest backup day in the shown month, else to the newest backup overall: Task 3 test.
3. History spanning years with a pinned backup far back: arrows stop at the oldest and newest backup months, and paging lands on months with no backups without error: Task 3 test.
4. A day with 12 backups: the cell shows `9+`, the heading shows the exact count: Task 2 and Task 3 tests.
5. Empty history: no switch shown, the existing empty text stays: Task 4 test.

---

### Task 1: Group backups by day

**Files:**
- Create: `lib/features/backup/domain/backup_calendar_days.dart`
- Test: `test/features/backup/domain/backup_calendar_days_test.dart`

**Interfaces:**
- Produces:
  - `class BackupDay { final DateTime date; final List<BackupRecord> records; int get count; bool get hasPinned; }` where `records` are newest first and `hasPinned` is true when any record is `pinned || pinnedOnAnotherDevice`.
  - `Map<DateTime, BackupDay> groupBackupsByDay(List<BackupRecord> history)`: keys are local midnight dates.
  - `DateTime monthOf(DateTime d)` returns `DateTime(d.year, d.month)`.
  - `({DateTime first, DateTime last})? backupMonthBounds(Map<DateTime, BackupDay> days)`: oldest and newest months with a backup, null when empty.
  - `DateTime? newestBackupDay(Map<DateTime, BackupDay> days, {DateTime? inMonth})`.

- [ ] **Step 1: Write the failing tests**
  - `groups two backups on one local day`: records at 2026-11-19 02:00 and 18:42 give one key `DateTime(2026, 11, 19)` with `count == 2` and records newest first.
  - `a 23:30 backup stays on its local day`: `DateTime(2026, 11, 18, 23, 30)` keys to `DateTime(2026, 11, 18)`; a UTC timestamp `DateTime.utc(2026, 11, 18, 13, 30)` keys to its `toLocal()` date.
  - `hasPinned counts a pin from another device`: one record with `pinnedOnAnotherDevice: true` makes `hasPinned` true; none pinned gives false.
  - `month bounds span the oldest and newest backups`: records in 2024-08 and 2026-12 give `first == DateTime(2024, 8)`, `last == DateTime(2026, 12)`; empty map gives null.
  - `newestBackupDay respects inMonth`: with days on Nov 18, Nov 30, Dec 5, `inMonth: DateTime(2026, 11)` gives Nov 30; no `inMonth` gives Dec 5; a month with none gives null.
- [ ] **Step 2: Run** `flutter test test/features/backup/domain/backup_calendar_days_test.dart`. Expected: FAIL, file not found.
- [ ] **Step 3: Implement** the interfaces above in `backup_calendar_days.dart`; return unmodifiable collections.
- [ ] **Step 4: Run** the same command, then again with `TZ=Australia/Sydney`. Expected: PASS both.
- [ ] **Step 5: Commit** `feat(backup): group backup history by local day`.

### Task 2: Month grid widget

**Files:**
- Create: `lib/features/backup/presentation/widgets/backup_calendar_month.dart`
- Test: `test/features/backup/presentation/widgets/backup_calendar_month_test.dart`
- Modify: `lib/l10n/arb/app_en.arb` (strings below) and run `flutter gen-l10n` so the getters compile; Tasks 3 and 4 do the same for their keys. The other locales get their translations in Task 5, which regenerates again.

**Interfaces:**
- Consumes: `BackupDay` (Task 1).
- Produces: `BackupCalendarMonth({required DateTime month, required Map<DateTime, BackupDay> days, required DateTime? selected, required ValueChanged<DateTime> onSelect, VoidCallback? onPrevious, VoidCallback? onNext})`. A null arrow callback disables that arrow.

New strings (en): `backup_calendar_previousMonth` "Previous month", `backup_calendar_nextMonth` "Next month", `backup_calendar_dayLabel` "{date}, {count, plural, =1{1 backup} other{{count} backups}}" (`date` String, `count` int), `backup_calendar_dayLabelPinned` "{label}, pinned" (`label` String: the whole day label, so each locale keeps its own separator).

- [ ] **Step 1: Write the failing tests** (pump inside `MaterialApp` with `locale: Locale('en')`, a Monday-start `WeekStartMaterialLocalizationsDelegate(DateTime.monday)` before the default delegates):
  - `header names the month`: month `DateTime(2026, 11)` shows `November 2026`.
  - `weekday headers follow the week start`: Monday start, first header is `M` (narrow weekday from `DateFormat.EEEEE`); with `DateTime.sunday`, first header is `S` and November 1 2026 (a Sunday) sits in column 0.
  - `backup day shows count from 2 and caps at 9+`: days with 1, 2 and 12 records show no count, `2`, and `9+`.
  - `pinned day shows a pin icon`: `find.byIcon(Icons.push_pin)` inside that day's cell.
  - `tapping a backup day selects it; an empty day does nothing`: `onSelect` called with `DateTime(2026, 11, 19)`; tapping day 21 (no backup) calls nothing.
  - `semantics label says date, count and pinned`: `find.bySemanticsLabel(RegExp('2 backups, pinned'))` for a pinned 2-backup day, and the selected cell has `isSelected`.
  - `null arrow callback disables the arrow`: `onPrevious: null` makes the Previous month `IconButton.onPressed` null.
- [ ] **Step 2: Run** `flutter test test/features/backup/presentation/widgets/backup_calendar_month_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement** `BackupCalendarMonth`: header row (`IconButton` chevron_left / chevron_right with the tooltips above, title `UnitFormatter.formatMonthYear`, the diver's date preference, in a live region), weekday row ordered by `weekdaysFrom(firstWeekdayOf(context))`, then a 7-column grid with leading blanks. Cell: day number; backup day filled `primaryContainer` (selected: `primary`), text via `foregroundOn`; count in `labelSmall` bottom-end when `count >= 2` (`'9+'` above 9); `Icons.push_pin` at `labelSmall` size top-start when `hasPinned`. Each backup day is wrapped in `Semantics(button: true, selected: ..., label: pinned ? backup_calendar_dayLabelPinned(dayLabel) : dayLabel)` with `excludeSemantics: true`. Cells square via `AspectRatio(1)`, max cell width 56 so desktop stays compact; empty days are excluded from semantics.
- [ ] **Step 4: Run** the test. Expected: PASS.
- [ ] **Step 5: Commit** `feat(backup): month grid for the backup calendar`.

### Task 3: Calendar view with selection

**Files:**
- Create: `lib/features/backup/presentation/widgets/backup_calendar_view.dart`
- Test: `test/features/backup/presentation/widgets/backup_calendar_view_test.dart`

**Interfaces:**
- Consumes: Task 1 helpers, `BackupCalendarMonth` (Task 2).
- Produces: `BackupCalendarView({required List<BackupRecord> history, required Widget Function(BackupRecord record) rowBuilder})`, a `StatefulWidget`. Requires a non-empty `history`.

New string (en): `backup_calendar_dayHeading` "{date} · {count, plural, =1{1 backup} other{{count} backups}}".

- [ ] **Step 1: Write the failing tests** (`rowBuilder` returns `Text(record.id)`):
  - `opens on the newest backup day`: history newest 2026-12-05 shows `December 2026`, heading contains `1 backup`, the row for that record.
  - `tapping another day lists its backups newest first`.
  - `arrows stop at the oldest and newest months`: history in 2024-08 and 2026-12: Next disabled on open; Previous pages to 2026-11 (no backups, no error, no day list rows); after 28 Previous taps Previous is disabled at `August 2024`.
  - `heading shows the exact count`: a day with 12 records says `12 backups`.
  - `selection follows a history reload`: pump with Nov 18, Nov 30 and Dec 5, select Nov 18, re-pump without Nov 18: selection becomes Nov 30 (same month). Re-pump with only Dec 5: shown month becomes December, selected Dec 5.
  - `wide layout puts the day beside the month`: at width 1000 the day list's left edge is right of the grid's right edge; at 400 it is below.
- [ ] **Step 2: Run** `flutter test test/features/backup/presentation/widgets/backup_calendar_view_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement**: state holds `_month` and `_selected`; `initState` and `didUpdateWidget` run one `_reconcile()`: regroup; if `_selected` is missing from the groups, pick `newestBackupDay(days, inMonth: _month) ?? newestBackupDay(days)` and set `_month = monthOf(selected)`; clamp `_month` into `backupMonthBounds`. Arrow callbacks are null at the bounds. Layout: `LayoutBuilder`, side by side (`Row`, grid `Flexible` with max width 420, day list `Expanded`) when `constraints.maxWidth >= ResponsiveBreakpoints.desktop`, else `Column`. Day list: heading in `titleSmall` from `units.formatDate(day)` via `unitFormatterProvider`, then `rowBuilder` for each record. Padding from `Spacing`.
- [ ] **Step 4: Run** the test. Expected: PASS.
- [ ] **Step 5: Commit** `feat(backup): calendar view of the backup history`.

### Task 4: Switch in the History section, remembered per device

**Files:**
- Modify: `lib/features/backup/data/repositories/backup_preferences.dart`
- Create: `lib/features/backup/presentation/providers/backup_history_view_provider.dart`
- Modify: `lib/features/backup/presentation/widgets/backup_history_section.dart`
- Test: `test/features/backup/presentation/widgets/backup_history_section_calendar_test.dart`, plus a case in the existing `test/features/backup/data/repositories/backup_preferences_test.dart` if it exists (else in the new test).

**Interfaces:**
- Produces:
  - `enum BackupHistoryView { list, calendar }` (in the provider file).
  - `BackupPreferences.historyView` getter (`String?`, key `backup_history_view`) and `Future<void> setHistoryView(String name)`.
  - `backupHistoryViewProvider`: a `NotifierProvider<BackupHistoryViewNotifier, BackupHistoryView>` that reads `backupPreferencesProvider` in `build()` (unknown or null name gives `list`) and has `Future<void> select(BackupHistoryView view)` that sets state then saves.

New strings (en): `backup_history_view_list` "List", `backup_history_view_calendar` "Calendar".

- [ ] **Step 1: Write the failing tests** (reuse the `_pump` harness of `backup_history_section_test.dart`, with `SharedPreferences.setMockInitialValues` and a `sharedPreferencesProvider` override):
  - `no switch on an empty history`: `find.byType(SegmentedButton<BackupHistoryView>)` finds nothing and `No backups yet` shows.
  - `list is the default`: with history, the switch shows and List rows render (`BackupHistoryTile` count equals history length).
  - `choosing Calendar shows the month and saves the choice`: tap `Calendar`, `BackupCalendarView` shows, and the prefs key `backup_history_view` reads `calendar`.
  - `a saved Calendar choice opens in Calendar`: initial pref `calendar` opens on `BackupCalendarView`.
  - `rows under the calendar keep their actions`: tap Calendar, open the popup on the shown row, `Restore`, `Share`, `Delete` items exist.
- [ ] **Step 2: Run** `flutter test test/features/backup/presentation/widgets/backup_history_section_calendar_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement**: add the prefs key and accessors; add the provider file; in `BackupHistorySection`, extract the existing `BackupHistoryTile(...)` construction into a local `Widget row(BackupRecord record)` closure used by both views; in the data branch, when non-empty, show a `SegmentedButton<BackupHistoryView>` (padding from `Spacing`) then either the existing list `Column` or `BackupCalendarView(history: history, rowBuilder: row)`.
- [ ] **Step 4: Run** the new test and the two existing section tests by path. Expected: PASS.
- [ ] **Step 5: Commit** `feat(backup): List / Calendar switch for the backup history`.

### Task 5: Translations and finish

**Files:**
- Modify: `lib/l10n/arb/app_{ar,de,es,fr,he,hu,it,nl,pt,zh}.arb`, generated `lib/l10n/arb/app_localizations*.dart`

- [ ] **Step 1:** Add the 8 new keys to every non-en ARB next to `backup_history_device_anotherDevice` (ARBs are feature-grouped), with real translations; Arabic plurals carry one, two, few, many and other.
- [ ] **Step 2:** `flutter gen-l10n`, then `grep -A1 "backup_calendar_nextMonth" lib/l10n/arb/app_localizations_de.dart` shows German, and `git diff --numstat lib/l10n/arb/` is even across locales.
- [ ] **Step 3:** `dart format .`, `flutter analyze` clean, then run the four new test files and the two existing section tests by path.
- [ ] **Step 4: Commit** `i18n(backup): translate the backup calendar`.
