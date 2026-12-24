# View-only mode for the web app: implementation plan

> Executed inline, task by task, test first. Steps use checkboxes.

**Goal:** a browser can be connected so that it shows the logbook, keeps it up
to date, and can never change it here or in the store.

**Architecture:** one process-wide switch, `ViewOnlyMode`, read synchronously by
three independent locks: the router and shared widgets, a drift interceptor on
the main database, and the cloud store classes. `SyncNotifier.performSync` stays
the only way in to a sync and runs a download-only update while the switch is on.

**Spec:** `docs/design/specs/2026-12-23-web-view-only-mode-design.md`

**Stacked on:** PR #6108 (`321653c342a`). PR to `main`, `Closes #4165`.

## Global constraints

- Web only. A native build never turns the switch on and never installs the
  interceptor.
- The mode is fixed when the browser connects; Forget this device clears it.
- Never written to the store: no upload, no delete, no folder.
- New text in all 12 languages. Colours, type and spacing from the UI
  conventions. Files stay under 800 lines.
- Lists and pages checked with 5 and with 15,000 dives, phone and desktop.

## What the search and the browser test settled

- The zone marker reaches the interceptor through inserts, transactions, nested
  transactions, batches and the write that opens the database. Work queued by
  the diver while a trusted transaction runs stays untrusted. drift's migrations
  and `beforeOpen` do not pass the interceptor. Work left running after a zone
  returns stays trusted, so a zone carries a flag that is switched off when its
  body ends, and it surrounds a save, never a page's loading.
- `SyncRepository.hlcTargets` misses one synced table, `equipment_findings`.
- `INSERT ... RETURNING` goes through `runSelect`, so reads are checked too.
- `RecordEditHost.offersEditing` is ignored by the lock button and by
  `openUnlockedOnce`.

## Rulings

1. **Re-read trigger.** A device's new full copy always takes the next change
   number and carries every deletion since the one before. So a copy at
   `last read + 1` proves nothing was missed; only a copy beyond that does. The
   spec's wording would re-read the whole library after every routine
   compaction.
2. **First download** uses the ordinary pull. Nothing local can be stale, and it
   works off the page's own thread.
3. **"The store wins"** applies to rows this browser stamped. The clock still
   decides between two other devices, as it does everywhere else.
4. **Last complete update** is the existing last sync time, advanced only when
   every device was read to its end. It lives in the database, so a browser that
   lost its database starts over.
5. **Switching diver** is viewing. The active diver is stored on this browser
   only, and that one write is trusted.
6. **Store lock in two places.** The wrapper the spec names, plus a check in the
   store classes themselves, because several callers use those directly.

## Review focus

- Reload in the middle of connecting: never an editable browser that was asked
  to be view only.
- An update that fails halfway: the old view stays and the bar says so.
- A second device that has published changes but no full copy (one that joined an
  existing library): its dives survive a re-read.
- A key that expires or is revoked: the logbook stays readable.
- A page left open for weeks: the next update takes the re-read path.

---

### Task 1: The switch and trusted code

**Files:** create `lib/core/view_only/view_only_mode.dart`,
`lib/core/view_only/trusted_writes.dart`,
`lib/core/view_only/view_only_providers.dart`; modify
`lib/core/bootstrap/app_bootstrap_web.dart`,
`test/helpers/global_test_defaults.dart`, `test/helpers/global_state_snapshot.dart`.

**Produces:**
- `ViewOnlyMode.instance` with `bool get isActive`, `void load(SharedPreferences)`,
  `Future<void> set(SharedPreferences, bool)`, `@visibleForTesting debugActive`
- `const viewOnlyPrefsKey = 'sync_view_only'`
- `viewOnlyProvider`: `NotifierProvider<ViewOnlyNotifier, bool>`
- `enum TrustedWriter { sync, startup, connecting, computedResult, activeDiver }`,
  `Future<T> trustedWrites<T>(TrustedWriter, Future<T> Function())`,
  `bool get writesAreTrusted`

- [ ] Tests: loaded before `run` is called; off without the key; `set` writes the
  preference before it changes the flag; the flag is seen through awaits; it is
  off for a timer that fires after the body ends; nested bodies; a throw.
- [ ] Watch them fail, implement, watch them pass, commit.

### Task 2: The database lock

**Files:** create `lib/core/database/view_only_write_guard.dart`,
`lib/core/database/view_only_open_tables.dart`; modify
`lib/core/services/database_service.dart` (`_openOnBackgroundExecutor`, web only).

**Produces:** `class ViewOnlyWriteGuard extends QueryInterceptor`,
`class ViewOnlyRefusal extends StateError`, `const viewOnlyOpenTables`,
`String? writtenTable(String sql)`, `ViewOnlyRefusals.instance.stream`.

- [ ] Tests, on a real in-memory database: refuses insert, update, delete,
  replace, upsert, `RETURNING` through select, a batch with one bad statement,
  raw SQL, a write inside a transaction (which rolls back), a `WITH` write, two
  chained statements and DDL; lets reads, open tables and trusted code through;
  lets everything through while the mode is off; a diver's write during a trusted
  transaction is refused.
- [ ] Test: open tables equal the schema less the synced tables.
- [ ] Implement, commit.

### Task 3: Trusted saves and skipped jobs

**Files:** `startup_page.dart`, `app.dart`, the repositories' callers for safety
reviews, gear findings, tides, trip weather, built-in table presets, the active
diver, account rows.

- [ ] Tests, each with the lock on: a safety review, a gear review, a tide record
  and a trip's weather are saved; dismissing a finding is refused, also while a
  review is being saved; the species list is seeded; the active diver switches.
- [ ] `viewOnlySkipsLaunchJob` covers repair and publish jobs in `app.dart` and
  `startup_page.dart`: orphan sweep, scanned pages, computer gear heal, gas mix
  repair, media republish, gear files, catalogue catch-ups, subscription polling,
  storage cleanup, shared library sync.
- [ ] One snack bar for a refusal, at most every 10 seconds.
- [ ] Commit.

### Task 4: The store lock

**Files:** create `lib/core/services/cloud_storage/read_only_cloud_storage_provider.dart`,
`lib/core/services/cloud_storage/store_write_seal.dart`; modify the S3, WebDAV,
Dropbox and Google Drive providers, `cloudStorageProviderProvider`,
`own_server_form.dart`.

**Produces:** `class ReadOnlyCloudStorageProvider implements CloudStorageProvider`,
`class StoreIsReadOnly extends CloudStorageException`, `void ensureStoreWritable()`
(demo mode and view only), `Future<String?> findSyncFolder()` on Drive and WebDAV,
`Future<void> testReadOnly(config)` on S3 and WebDAV.

- [ ] Tests: every write throws, through the wrapper and on each class directly;
  reads pass through, encrypted ones included; finding the folder and listing
  without one create nothing; the read-only check sends no PUT, MKCOL or DELETE.
- [ ] Implement, commit.

### Task 5: Updating

**Files:** create `lib/core/services/sync/sync_service_view_only.dart` (part);
modify `sync_service.dart` (merge winner), `sync_service_replace_join.dart`
(unreadable manifests, devices without a full copy), `sync_providers.dart`.

**Produces:** `Future<SyncResult> SyncService.viewOnlyUpdate()`,
`SyncResult.upToDate`, `SyncState.notUpToDate`, `bool needsWholeLibrary(...)`.

- [ ] Tests over a store that fails on any write: first download; an update; a
  deletion; a replaced library; a replaced library that cannot be read yet keeps
  the old view; 22 days since the last complete update; a full copy one past the
  last change read does not re-read, two past does; a re-read refused for an
  incomplete copy, a damaged manifest and a newer version; dives of a device
  without a full copy survive a re-read; a locked library; a finding saved here
  loses to the store's; no conflict is ever recorded.
- [ ] `performSync` calls it and runs none of the after-sync jobs that write.
- [ ] Implement, commit.

### Task 6: Connecting

**Files:** create `web_access_choice.dart` beside `set_up_account_step.dart`;
modify that step, `set_up_sync_step.dart`, `own_server_form.dart`,
`cors_help_sheet.dart`.

- [ ] Tests: the question shows in a browser with no logbook only, "View and
  edit" chosen; View only is stored before anything is saved; the ways past
  connecting (no sync, restore, sample logbook) are hidden with it; a check that
  fails on a write offers "Use view only"; an empty store connects nothing and
  leaves sync unset; automatic updates are on.
- [ ] Implement, commit.

### Task 7: Sealed pages

**Files:** create `lib/core/router/view_only_routes.dart`,
`lib/shared/widgets/view_only_page.dart`; modify `app_router.dart`,
`settings_pane_navigator.dart`.

- [ ] Test: every route in the router is in `viewOnlySealedRoutes` or
  `viewOnlyOpenRoutes`, and none is in both.
- [ ] Tests: create, edit, `?mode=edit` and `?mode=new` go to the page; a dive, a
  list and settings open; the desktop settings pane follows the same table.
- [ ] Implement, commit.

### Task 8: Controls

**Files:** the shared seams, then the direct controls the search listed.

- [ ] Tests: no lock button, no edit shortcut and no `openUnlockedOnce` on a
  record page; no add button in the master list; a selection bar offers export
  and share only; favourites do not respond; delete is not offered.
- [ ] `BulkAction.changesData` defaults to true; export, date range, 3D compare
  and sharing files are marked false.
- [ ] Widget tests per area (dives, sites, gear, trips, buddies, certifications,
  courses, centers, documents, media, tracks, insights, dashboard) that no add,
  edit or delete control shows.
- [ ] Implement, commit per area.

### Task 9: The bar

**Files:** create `lib/shared/widgets/view_only_bar.dart`; modify `main_scaffold.dart`.

- [ ] Tests at 375 and 1280 wide: "View only", when it was updated, refresh;
  "Not fully up to date"; progress while updating; the status bar inset is taken
  once; long languages do not overflow.
- [ ] Implement, commit.

### Task 10: View settings

**Files:** create `lib/features/settings/data/view_only_settings_overlay.dart`;
modify `settings_providers.dart` and the settings pages.

- [ ] Tests: a unit, a language and a theme changed here survive an update and a
  reload and are not in `diver_settings`; gradient factors are shown and locked;
  Forget this device clears them.
- [ ] Implement, commit.

### Task 11: In a real browser

**Files:** `test/web/sync/view_only_test.dart`, `.github/workflows/ci.yaml` (a
MinIO user that can only read), the web smoke test.

- [ ] A key that can only read connects, downloads, updates and leaves the
  store's file list unchanged.
- [ ] Screenshots, user docs, PR.
