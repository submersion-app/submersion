# Backups page order and Storage heading Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Put History last on the Backups page and replace the "Advanced" heading with "Storage" (issue #5412).

**Architecture:** The page's `ListView` lists every group, each separated by one `Divider`. The storage rows stay in their own widget, renamed `BackupStorageSection`; Password protection and Set-aside databases move out of it into the page list, since each already draws its own heading.

**Tech Stack:** Flutter, Riverpod, ARB l10n (gen-l10n).

**Spec:** `docs/design/specs/2026-12-06-backups-page-order-design.md`

## Global Constraints

- New key `backup_section_storage`, English value "Storage", added to all 12 ARB files next to `backup_section_history` (each ARB is feature-grouped).
- `settings_data_header_advanced` is not changed or removed (Data and Photos pages use it).
- No row, dialog or behaviour inside any group changes. Browser page unchanged.

## Review Focus

- Set-aside databases present: exactly one divider between it and History (it draws its own trailing divider). Covered in Task 2.
- Set-aside databases absent: exactly one divider between Password protection and History. Covered in Task 2.
- Long History: the Storage and Password controls must appear above it. Covered by the order test in Task 2.
- Other locales: the heading is translated, not English. Covered by Task 1 writing a translated value into every ARB file; the pre-push l10n check only confirms the generated files match the ARBs.

---

### Task 1: Storage heading key and section rename

**Files:**
- Modify: all `lib/l10n/arb/app_*.arb` (insert `backup_section_storage` after `backup_section_history`; `@` description in `app_en.arb`: "Backups page: heading above how many backups to keep, the backup folder and saving a backup file (issue #5412)")
- Rename: `lib/features/backup/presentation/widgets/backup_advanced_section.dart` to `backup_storage_section.dart`, class `BackupAdvancedSection` to `BackupStorageSection`
- Rename: `test/features/backup/presentation/widgets/backup_advanced_section_test.dart` to `backup_storage_section_test.dart`

**Interfaces:**
- Produces: `class BackupStorageSection extends ConsumerWidget` whose column is the "Storage" heading, Keep the last, Count across devices (when available), Backup folder, Save a backup file. It no longer contains `BackupEncryptionSection` or `QuarantinedDatabasesSection`.

- [ ] **Step 1:** In the renamed widget test, assert `find.text('Storage')` is found and `find.text('Advanced')` and `find.text('Password protection')` are not.
- [ ] **Step 2:** Run it; expect FAIL (class missing).
- [ ] **Step 3:** Add the ARB key in every locale, run `flutter gen-l10n`, do the rename, switch the heading to `l10n.backup_section_storage`, drop the two sub-sections, and update the doc comment.
- [ ] **Step 4:** Run `flutter test test/features/backup/presentation/widgets/backup_storage_section_test.dart`; expect PASS.

### Task 2: Page order and dividers

**Files:**
- Modify: `lib/features/backup/presentation/pages/backup_settings_page.dart`
- Test: `test/features/backup/presentation/pages/backup_settings_page_layout_test.dart`

**Interfaces:**
- Consumes: `BackupStorageSection` (Task 1).

- [ ] **Step 1:** Rename the order test to `'status, schedule, copy, actions, Storage, Password protection, then History'`, with the order ending in `Restore from a file`, `Storage`, `Keep the last`, `Backup folder on this device`, `Save a backup file`, `Password protection`, `History`, plus `expect(find.text('Advanced'), findsNothing)`. Add `'one divider between each group'`: with no set-aside databases, exactly one `Divider` lies between the y of `Password protection`'s last row and the `History` heading. With one set-aside database (override `quarantinedDatabasesProvider`), exactly one lies between the set-aside heading's section and `History`. Rename `group('Advanced'` to `group('Storage'`.
- [ ] **Step 2:** Run the layout test; expect FAIL on order.
- [ ] **Step 3:** Page list after `RestoreFromFileTile()`: `Divider(), BackupStorageSection(), Divider(), BackupEncryptionSection(), Divider(), QuarantinedDatabasesSection(), BackupHistorySection(), SizedBox(height: 24)`. Update the class doc comment's order.
- [ ] **Step 4:** Run the layout test and `backup_settings_page_test.dart`; expect PASS. Then `dart format .` and `flutter analyze`.
- [ ] **Step 5:** Commit `feat(backup): History last and a Storage heading on the Backups page`.
