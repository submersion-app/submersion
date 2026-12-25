# View-only mode for the web app

Issue #4165, second of two parts. The first is SQLite imports
(`2026-12-23-web-sqlite-imports-design.md`). Follow-up from #4121.

Status: approved 2026-12-23.

## Why

A diver wants to see their logbook on a computer that should not be able to
change it: a dive shop PC, a buddy's laptop, or a browser given a key that can
only read. Today every connected browser is a full member of the library. It
uploads, it can delete, and it refuses a key that cannot write.

The maintainer left the use case open. The one above is this design's
assumption.

## Goals

- The browser shows the logbook, keeps it up to date, and exports from it.
- It never writes to the diver's store: no upload, no delete, no new folder.
- It never changes logbook data, by accident or through a control we missed.
- It connects with a key that can only read.
- It does not go on showing a dive deleted elsewhere. When it cannot be sure, it
  says it is not fully up to date (see the re-read rule).

Non-goals: installed apps, links that share selected dives, viewing without
credentials, and protecting the logbook from the person at the keyboard. View
only prevents changes. It is not a privacy feature.

Anti-goal: a mode that looks locked but lets one forgotten screen change data.

## Approaches

1. **Only block uploads.** Smallest, but a dive logged there never reaches the
   diver's other devices.
2. **Hide every edit control.** Add buttons are built directly in 36 feature
   files, and nothing would catch a control that was missed.
3. **Layered lock (chosen by the maintainer).** Screens, database and store
   each refuse changes on their own.

## What the diver sees

- **Connecting.** After choosing a store, a browser asks "What can this browser
  do?": "View and edit" (the default) or "View only: Reads your logbook. Never
  changes it."
- **A key that cannot write.** When the connection test reads but fails to
  write, the app offers "Use view only" beside the existing help for fixing
  the store. S3 and WebDAV report this today through
  `lastProbeFailedOnWrite`.
- **An empty store.** View only reports that there is no logbook there and
  connects nothing. It never creates a first diver or a sync folder.
- **Every screen** has a slim bar: "View only", when it was last updated, and a
  refresh button.
- **Controls that change the logbook are gone.** A link to an edit screen opens
  a page that says this browser is view only and offers a way back.
- **A control we missed** does nothing to the data and shows the same message.

### Changing the mode

The mode is fixed when the browser connects. To change it, the diver uses the
existing Forget this device and connects again. The same applies to a browser
that already holds a logbook: view only is offered only to an empty browser.
This removes every in-between state, such as unsent edits in a browser that
has just become view only.

## Layer 1: screens

- One provider, `viewOnlyProvider`, answers whether this browser is view only.
- The root redirect gains a third table beside `webUnavailableRoutePrefixes` and
  `demoSealedRoutePrefixes`. It covers create, edit, merge, import, review,
  manager, bulk tool and restore routes, and the `?mode=edit` and `?mode=new`
  queries. A test lists every route in the router and fails on one that is
  neither sealed nor marked as safe to view, so a new route needs a decision.
- Shared parts are switched off once each: `RecordEditHost.offersEditing`,
  `RecordEditorHost`, `SelectionAppBar`, `MasterDetailScaffold` and
  `FavoriteTap`. `recordOperationsAvailable` returns true for a page without
  editing, so it must also check the mode, or delete menus would remain.
- `BulkAction` gains a flag for actions that change data, so export and share
  stay.
- Floating add buttons, the Cmd/Ctrl+N shortcut and file drop are handled one
  by one.
- Planners and calculators still work, but nothing can be saved from them.
- Controls inside dialogs that are missed here are caught by layer 2.

## Layer 2: database

A drift interceptor on the main database checks each statement that writes.

- **Refused by default.** A write is refused unless it comes from trusted code,
  whichever table it is for. A statement the interceptor cannot read is
  refused. Tables that never sync (sync bookkeeping, the change log, local
  caches) are open, since nothing in them is the diver's logbook.
- **Trusted code** runs in a marked Dart `Zone`. There are four kinds:
  - Sync, while it applies what it read.
  - Startup. Opening the database seeds built-in lists, and startup seeds
    species with no error handling, so a refusal there would stop the app
    from starting.
  - Connecting, which records the account.
  - Saving a result worked out for display: safety reviews, gear findings,
    tides, trip weather and photo enrichment.
- **Why trust code and not tables.** The findings tables also hold the diver's
  decision to dismiss a finding, and `settings` also holds choices for the
  whole library. An open table would let a missed Dismiss button through. The
  zone is entered around the save of a computed result only.
- **Why a zone and not a flag.** A shared flag would let a diver's edit through
  while a sync runs. A zone follows only the code that is trusted.
- A test compares the open tables with the schema, so a new table is refused
  until someone opens it on purpose.
- Startup jobs that repair or publish logbook data are skipped.
- A refusal is logged and shown once as a short message.

The plan starts with a throwaway test in a real browser that the zone reaches
the interceptor through drift's transactions, batches and streams. If it does
not, the work stops and the maintainer decides.

## Layer 3: store

- `ReadOnlyCloudStorageProvider` wraps a store as
  `EncryptingCloudStorageProvider` does, outermost. Reads pass through. Upload,
  delete and folder creation throw.
- It is applied wherever a provider is built from an account, not only to the
  main sync's store. Shared libraries and backups build their own.
- Finding the sync folder becomes a lookup that creates nothing. WebDAV has
  `FolderLookup`; Google Drive gains it. S3 and Dropbox do not create folders.
- The connection test for view only lists and reads, and writes nothing.
- Settings actions that change the store (reset, clean up, replace, encryption
  changes, backups to the cloud, shared libraries) are hidden.
- Media is already read-only in a browser.

### Shared site libraries

A shared library has its own sync, which uploads a member card and site files.
A view-only browser does not run it. Shared sites appear as the diver's own
library last recorded them, and are refreshed when one of the diver's other
devices syncs. A read-only shared sync can follow if someone needs it.

## Updating the logbook

`performSync` cannot be reused. Besides publishing, it can write a retirement
marker, rewrite the library marker, or delete the store's sync files and
rebuild them from the local copy. View only gets its own run in its own file,
built from the same reading and applying code:

1. Check sign-in, unlock and the library marker. Never repair a marker.
2. If the library was replaced, adopt the new one without asking. The browser
   has nothing of its own to lose. If the new library is not readable yet, keep
   the old view and say so.
3. Pull what each device published and apply it. The store's copy always wins
   for every table, including results this browser worked out itself. The
   diver is never asked to resolve a conflict.
4. Record progress locally. Publish nothing.

**Re-read rule.** Other devices do not know this browser exists, so they do not
wait for it before clearing deletion records. The browser therefore reads the
whole library again, and removes what is no longer in it, when either is true:

- The last complete update is more than 21 days old. Devices keep a deletion
  record for at least 30 days (`SyncLiveness.gcFloorMillis`).
- A device's full copy starts more than two past the last change this browser
  read from it. The 30 days count from the deletion, not from when it was
  published, so a phone that was offline for a month can publish a deletion and
  clear it soon after. The gap is the sign that changes may have been missed. A
  device that folds its log writes a change and then the full copy in one run,
  so a copy two past the last change read has missed nothing.

Everything is downloaded first. Then one transaction empties the library and
merges every device's full copy and changes into it, as a first update does.
Replace and join has its own apply step, but that one ignores deletion records:
a dive deleted on one device and still in another's older full copy would come
back. The re-read refuses a library that is incomplete, damaged or from a newer
app version, because continuing would remove dives that still exist. The browser
then keeps what it has, the bar says "Not fully up to date", and it tries again
at the next update. When only the 21 days asked for the re-read, it still reads
the newest changes, so one device with damaged files does not stop the others'
dives from arriving.

It updates on opening, on returning to the tab, and on refresh, following the
existing sync preferences.

## View settings

Units, language and theme can be changed. The choice is kept in the browser's
preferences and laid over the diver's settings when they load, so
`diver_settings` is never written and the choice survives an update. This
builds on `SettingsNotifier.readOnly`, which already changes settings without
saving them.

Every other setting follows the library and is shown but locked. That includes
gradient factors and ppO2 limits, which change the deco and safety results on
screen, and column and card layouts, which are stored as library data.

## Privacy

Forget this device works as it does now. When connecting, "remember on this
device" keeps its current default.

## Testing

- Unit tests for each layer alone, with the other two switched off.
- One test per refused kind of statement, including batches, transactions and
  raw SQL, and one per kind of trusted code. Dismissing a finding is refused
  while a safety review is being saved.
- A store that fails the test on any write runs through a first download, an
  update, a replaced library, an unreadable library, both re-read triggers and a
  re-read refused because one device's copy is incomplete.
- A browser test against MinIO with a key that can only read.
- Widget tests at phone and desktop widths, for a logbook of 5 dives and one of
  15,000.

## Left to the builder

File layout, the exact look of the bar within the UI conventions, the wording
in each language, and the order of work after the zone test.
