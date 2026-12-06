# Sync row keeps the last sync time when sync needs attention (#2064)

## Intent

Issue #2064 asked for Settings > Data to say when the last cloud sync happened,
as it does for the last backup. Since #3500 the Sync row already does for a
healthy sync ("Synced 2 hours ago", "In step with Eric's iPad, 2 hours ago").
It drops the time exactly when the diver most needs it: when sync is paused or
failing, the row shows only the reason, so there is no way to tell how far
behind the other devices are.

## Goal

When the Sync row shows a problem, it keeps a second line with the last
successful sync:

- "Sync paused: sign in again" / "Last synced 3 days ago"
- "Last sync failed: 10 minutes ago" / "Last synced 3 days ago"
- a never-synced library: "Not synced yet"

Applies to the reasons that replace the sentence today: needs passphrase,
awaiting adoption, signed out, failed, conflicts, peers held.

## Non-goals

- Offline keeps its single line; "Offline (last synced: ...)" already names the
  time, and a second line would repeat it.
- No change to the healthy, off, folder or never-synced rows, the Cloud Sync
  page, or the feature page health marks.
- No other Data rows (backups, photos, libraries).

## Approaches

1. Close the issue as already done. Rejected: the problem rows still hide the
   time.
2. Second line under the problem rows (picked). Small, reuses the existing
   `syncRowStatus` inputs and the relative-time wording.

## How

- `syncRowStatus` passes `lastSync` on the `syncAttention` status (`when`), and
  the status says whether its reason already names the time (offline).
- The Data page builds the subtitle for an amber or red Sync row as the reason
  sentence plus the "Last synced {when}" line (or "Not synced yet"), so the
  Sign in again button still sits beside or under it as today.
- One new string, `settings_data_sync_lastSynced`: "Last synced {when}", using
  the row's mid-sentence relative time ("just now", "3 days ago").

## Left to the builder

Exact widget shape of the second line (a newline in the subtitle text or a
separate line in `DataRowTile`), test layout, and translations per the repo's
l10n workflow.
