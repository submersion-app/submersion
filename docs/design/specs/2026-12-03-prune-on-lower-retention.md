# Prune this device's backups when "Keep last N" is lowered

Issue: #5304

## Problem

Lowering "Keep last N backups" only saves the number. This device's own
backups are pruned by `pruneOldBackups`, which runs only at the end of
`performBackup`. With "Count backups from all devices" on, lowering prunes
the cloud folder at once (`changeRetentionCount` ->
`applyCrossDeviceRetention`), but that deletes cloud copies only, so this
device's records keep their local files. The settings page then says "Older
backups are automatically removed" above a history that still holds the old
number of backups, until the next backup runs.

The history also lists pre-migration backups, which have their own limit
(`PreMigrationBackupService`, 3) and never count against N. Nothing on the
page says so.

## Goal

After a lowered number is confirmed, this device's history holds at most N
regular, unpinned backups, exactly what the next backup would leave, and the
diver has seen what goes before it goes.

## Design

### Service (`backup_service_pruning.dart`)

- `previewOwnRetention(int keepCount)`: the records `pruneOldBackups` would
  prune now (regular, unpinned, past the newest `keepCount`), newest first.
  Pure read of the history.
- `applyOwnRetention(List<BackupRecord> planned, int keepCount)`: re-reads
  the preview and prunes only records that are in both `planned` and the
  fresh preview. Returns how many records left the history.
- `pruneOldBackups(keepCount)` and `applyOwnRetention` share one private
  step (`_pruneRecords`): local copies first (#4572), marker reconcile,
  pinned-elsewhere check, own cloud copies. Only `pruneOldBackups` adds the
  cross-device step; `applyOwnRetention` never does, so it removes nothing
  the dialog did not list.

### Flow (`cross_device_retention_actions.dart`)

`changeRetentionCount(count)`:

1. Not lowering: save, as today.
2. Lowering: `local = previewOwnRetention(count)`; `across =
   crossDeviceRetentionActive()`.
3. Neither `local` nor `across`: save, nothing to remove.
4. Otherwise one confirm flow (the existing busy guard): with `across`, the
   folder is listed for a cross-device plan; a failed listing changes
   nothing, as today. When nothing would go anywhere, save without a dialog.
   Otherwise one dialog lists both. Cancel keeps the old number. On confirm:
   save, `applyOwnRetention(local)`, then apply the cross-device plan without
   the candidates the own prune already covers (same backup stem), so a
   backup is neither listed nor counted twice. One snackbar with the total.

Turning the switch on (`setCrossDeviceRetention`) is unchanged: the number
does not change there, so this device's history is already within it.

### Dialog (`cross_device_retention_dialog.dart`)

`showRetentionConfirmDialog(context, keepCount:, cloudPlan:, local:)`
replaces `showCrossDeviceRetentionDialog`. Cloud only: exactly the current
dialog. With local rows the body is place-neutral ("Keeping the last {keep}
backups removes these ({size} in all)."), and when both lists are present
each gets a short header ("Made on this device", "Other backups in the cloud
folder"). A local row shows date, size and where it is: "On this device",
"On this device and in the cloud folder" or "In the cloud folder" (a record
whose local copy an earlier prune already removed).

### Hint text (`backup_advanced_section.dart`)

When the history holds pre-migration backups, the retention tile adds: "Backups
taken before an app update are not counted; the last {count} are kept." The
count comes from `PreMigrationBackupService.retainCount` (made public), not a
literal.

## Decisions

1. **Reuse the backup-time prune instead of a new delete path.** Lowering
   now does what the next backup would do, with the same safety rules (local
   first, pins elsewhere, held cloud copies). Rejected: a separate delete
   loop, which would drift from `pruneOldBackups`.
2. **Apply only what was shown.** `applyOwnRetention` intersects the
   confirmed list with a fresh preview. A backup that finishes between the
   dialog and the confirm runs its own prune with the saved number, so the
   intersection can only shrink; nothing unlisted is removed. Rejected:
   calling `pruneOldBackups(count)` after the confirm, which would remove a
   different set than shown when the history changed meanwhile and would run
   an unconfirmed cross-device prune.
3. **Ask before pruning, also with the switch off.** Today the switch-off
   path saves silently; deleting backups without a list would be a new
   silent deletion. Rejected: prune silently because "the next backup would
   do it anyway". The confirm already exists for the cloud case.
4. **Cancel keeps the old number.** Same as the cross-device dialog today, so
   the setting and the history never disagree. Rejected: save but defer.
5. **One dialog, two sections.** A backup in both lists would otherwise be
   asked about twice. Overlap (same stem) is shown once, in the device
   section, marked "On this device and in the cloud folder", and taken out of
   the cloud plan (`CrossDeviceRetentionPlan.withoutFileIds`, by the
   record's cloud file id, so a same-name duplicate on Google Drive stays in
   the plan) before it is applied, so the snackbar total counts it once. Rows say where a backup is
   rather than the section saying "on this device", because a record can be
   cloud-only already.
6. **Pre-migration note only when such backups exist.** Most divers never
   see one; a permanent line would be noise.
7. **No change to the pre-migration limit or to keep-all.** Out of scope.
8. **No lowering while a backup of this app runs.** A backup ends with its
   own `pruneOldBackups` over the same history; two prunes at once could
   write back a record the other just removed. The Keep tile is disabled
   while `backupOperationProvider` is in progress, and a backup that starts
   while the dialog is open makes the confirm save the number without the
   own prune (the next backup applies it). The desktop schedule's backup
   sets the same in-progress state while it runs and restores the state it
   found afterwards. Those checks only keep the flows apart before they
   start, so `pruneOldBackups`, `applyOwnRetention` and
   `applyCrossDeviceRetention` also run one at a time per history store in
   the isolate (`_oneAtATime`, PR #5305 review): a backup that starts after
   the check waits for the lowering's prune, and each reads the history only
   once it runs. The cross-device step inside `pruneOldBackups` calls the
   unlocked body, since it already holds the lock. The WorkManager isolate cannot
   see that lock; there every history write replaces or removes one record
   by id, so two prunes converge rather than restore a removed record. No
   Keep change is saved while a cross-device change is in flight, not even
   a higher number; both guards are read again after the folder setting is
   looked up, since either can start during that wait.
9. **Accepted gaps from review.** A record whose cloud copy is in another
   account, or whose cloud copy is held because the second listing failed,
   keeps that copy although the dialog row says "and in the cloud folder";
   with the switch on, its stem is also out of the cloud plan. Nothing
   unlisted is ever removed, and the next backup's prune removes what was
   held. Stale records (file gone, no other copy) do not reach the dialog:
   opening the page validates the history first.

## Cross-examination

- *A scheduled backup runs in the WorkManager isolate while the dialog is
  open.* It prunes with the number on disk. The new number is saved only on
  confirm, so it prunes with the old one, and its new backup can push one
  more past the new number. The confirm previews again before saving: any
  backup not yet shown brings the dialog back with the fresh list, so the
  history ends at the new number (PR #5305 review). Otherwise the confirm
  prunes the intersection (decision 2).
- *The folder listing fails with the switch on.* Unchanged: nothing is saved,
  the existing snackbar says so. The local prune does not run either, so the
  number and history stay consistent.
- *Own record's cloud copy is pinned by another device.* The shared step
  keeps that copy; the record stays cloud-only and is not counted as
  removed. Same as at backup time.
- *Listing unavailable with the switch off (signed out).* The shared step
  holds cloud copies (#4572): local copies go, cloud-backed records stay
  cloud-only until the next prune. The snackbar counts only records that
  left the history.
- *Keep all -> a number.* Counts as lowering, so it previews and confirms.
- *Raising the number.* Unchanged, nothing removed.
- *Keep all -> 5 with thousands of backups.* The dialog list is a
  `ListView.builder`; up to 40 rows it shrinks to its content, past that it
  fills the bounded `Flexible` and builds only the rows on screen.
