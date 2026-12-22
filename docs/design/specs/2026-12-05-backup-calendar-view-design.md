# Backup history calendar view

Date: 2026-12-05. Release: v1.8.8.

## Intent

The diver wants a good visual picture of which dates have a backup. Today
Settings > Backups > History is a flat, newest-first list of
`BackupHistoryTile` rows, which answers "what is my latest backup" but not
"which days am I covered on".

## Goals

- A month calendar of the backup history, reached from a List / Calendar
  switch at the top of the History section.
- A day with a backup reads as filled at a glance. A day with 2 or more
  backups shows the count. A day holding a pinned backup (pinned here or on
  another device) shows a pin marker.
- Tapping a day lists that day's backups below the month (beside it on a
  wide window), using the same `BackupHistoryTile` rows and actions as the
  List view.

## Non-goals

- No change to how backups are made, stored, pruned or listed. The calendar
  reads `backupHistoryProvider` as the list does.
- No year or multi-month overview, no heat shading by count.
- No markers for backup type (automatic, manual, pre-migration) or origin
  device in the cells; the rows under the month already say these.

## Anti-goals

- The calendar must never disagree with the list: same records, same
  actions, same warnings (delete of another device's copy, restore
  confirmation, share while busy).
- A backup must never land on the wrong day: grouping uses the local date
  of `BackupRecord.timestamp`, so a 23:30 backup belongs to the day it was
  made.

## Approaches considered

1. **Hand-built month grid in the backup feature (chosen).** A pure function
   groups the history into days; a small grid widget draws the cells with the
   theme APIs; the selected day reuses `BackupHistoryTile`. No new package,
   every part testable alone.
2. **Flutter `CalendarDatePicker`.** Free paging and accessibility, but no
   hook to draw a count or pin marker inside a day cell, so the chosen cell
   design cannot be built on it.
3. **A calendar package (`table_calendar`).** Ready cell builders and paging,
   but a new dependency on every platform for one screen, and its styling
   fights the project's theme conventions, so the cells need as much custom
   code as option 1.

Chosen by the diver: 1.

## Decided design

- **Switch.** A `SegmentedButton` with List and Calendar at the top of the
  History section, shown only when the history has at least one backup.
  List stays the default.
- **Month.** One month at a time, a header with the month and year (locale
  formatted) and previous / next arrows. Weekday column headers follow the
  diver's First day of the week setting. Days outside the month are blank.
- **Bounds.** The arrows stop at the months of the oldest and newest
  backups, so paging never runs into empty years.
- **Opening state.** Calendar opens on the month of the newest backup, with
  that day selected and its backups listed.
- **Day cell.** Day number always. A backup day is filled with a primary
  container role; a count appears when the day has 2 or more; a pin icon
  appears when any backup that day is pinned or pinned on another device.
  The selected day gets a stronger fill (selection is a fill, never a
  border alone). Days without backups are not tappable.
- **Selected day.** Below the month on a phone, to its right on a wide
  window: a heading with the full date and count, then that day's rows
  newest first, with the same pin, Restore, Share and Delete handlers the
  list uses.
- **History changes.** When a delete or restore reloads the history and the
  selected day no longer has a backup, the selection moves to the newest
  backup day in the shown month, or to the newest backup overall when the
  month is now empty.
- **Accessibility.** Each backup day is a button whose label says the date,
  the number of backups and "pinned" when it holds one; the selected day is
  marked selected. Status is never colour alone: count and pin are drawn
  marks, not tints.

## Calls made by the builder (the diver can correct these)

- The List / Calendar choice is remembered per device in
  `BackupPreferences` (SharedPreferences), beside the other backup page
  state, so restoring an old backup or syncing never changes it.
- The selected month and day are not remembered between visits.
- Wide layout starts at the app's existing medium breakpoint.
- Colours come from `ColorScheme` roles and text on fills from
  `foregroundOn`; spacing and radii from `Spacing` and `Radii`.

## Range to check

- 1 backup, and several years of history with pinned backups far back.
- A day with 1, 2 and 10 or more backups (count stays legible).
- A month starting on each weekday, with Monday and Sunday week starts.
- Phone and desktop widths, light and dark.
- A backup at 23:30 local time in a non-UTC zone (CI runs under
  Australia/Sydney).
