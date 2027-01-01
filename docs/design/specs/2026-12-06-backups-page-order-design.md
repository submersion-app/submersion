# Backups page: History last, Storage heading (issue #5412)

## Why

On the Backups page, History sits between the settings groups. History can be
long (hundreds of rows for a diver who backs up daily, or the calendar view),
so the retention, folder and password controls end up behind it. The heading
"Advanced" also does not describe those rows: how many backups to keep and
where they go are ordinary choices, not expert ones.

## Approaches

- **Chosen: reorder and rename one heading.** Move History to the end and
  replace the "Advanced" heading with "Storage". Password protection and
  Set-aside databases already draw their own headings, so they read as their
  own groups once "Advanced" no longer sits above them.
- Keep "Advanced" and only reorder: leaves the reporter's first point open.
- Rename it to "Settings": smaller copy change, but the heading still says
  nothing about what is under it.
- Collapsible groups: behaviour nobody asked for.

## Design

Device page order, top to bottom:

1. Status line, Back up automatically, Copy to, extra copies, Back up now,
   Restore from a file (unchanged).
2. **Storage**: Keep the last N, Count backups from all devices (when
   offered), Backup folder, Save a backup file.
3. **Password protection** (unchanged, its own heading).
4. **Set-aside databases**, only when any exist (unchanged).
5. **History** last.

- The heading is a new key, `backup_section_storage` ("Storage"), translated
  in every locale. The shared `settings_data_header_advanced` is untouched,
  since the Data and Photos pages still use it.
- `BackupAdvancedSection` becomes `BackupStorageSection` (file and test file
  renamed with it).
- Exactly one divider separates each group, whether or not Set-aside
  databases is shown (that section draws its own trailing divider).
- The browser page has neither section and does not change.

## Non-goals

No collapsing, no moving rows between groups, no change to other settings
pages, no change to any row, dialog or behaviour inside the groups.

## Tests

- The layout test's order check becomes: actions, Storage, Password
  protection, History; "Advanced" no longer appears on the page.
- Divider count between Storage and History, with and without set-aside
  databases.
