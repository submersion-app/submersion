# Offline Copies of Photos and Videos Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Two device-local switches keep every store-backed video and photo on this device, downloaded by a foreground keeper that reconciles against the library, so they play with no connection.

**Architecture:** A kept pool (its own store class over `media_cache_entries`, kinds `kept` and `keptThumb`, root in application support, excluded from backups) is filled by `OfflineCopiesKeeper`, which computes the wanted set from the main DB, downloads one item at a time with resume, and records failures in a new local-cache table. A `KeptCopies` lookup, needing no store runtime, is consulted by every reader before the store fallback. A summary row on Photos and videos opens the Offline page.

**Tech Stack:** Flutter, Riverpod 3, Drift (main DB and local cache DB), connectivity_plus, shared_preferences, method channels (Swift, Kotlin), dart:ffi (Linux, Windows).

**Spec:** `docs/design/specs/2026-12-06-offline-media-copies-design.md`

## Global Constraints

- Never delete or modify an original (issue #1472). The keeper deletes only files under the kept root and its own index rows.
- Not on the web: no keeper, no row, no page (`kIsWeb` or `deviceCapabilitiesProvider().mediaAttach`).
- Settings are SharedPreferences keys `media_keep_videos`, `media_keep_photos`, `media_keep_on_cellular`, all default `false`.
- Kept root: `<application support>/Submersion/media_kept/`, partials in `media_kept/.partial/`; never under `CacheLocation.mediaPools`.
- Free-space floor: max(2 GiB, 5% of the volume's total) must remain after the item.
- Failure backoff: 1 min, 5 min, 30 min, 2 h, then 6 h for every later attempt. `notFound` and hash mismatch are permanent until retried or the row's store stamps change.
- One download at a time. Order: `taken_at` descending, then `created_at` descending.
- Runs only while the app runs; no OS background transfer APIs.
- Paths with `p.join`; temp space via the kept root or `Directory.systemTemp`, never a literal `/tmp`.
- Colours, type, spacing from `docs/developer/ui-conventions.md`; every string in all 11 arb files; no em-dashes or en-dashes in prose, code or copy.
- Files 200-400 lines typical, 800 max. `lib/core/database/local_cache_database.dart` is at 801 lines: add only an import, an export, a table-list entry and a one-line rung.
- Tests that touch process-wide state (method channel mocks, `resetCacheLocationForTesting`, SharedPreferences mocks) restore it in `addTearDown`.
- Run only the test files written or changed, by path. Never a folder.

## Review Focus

1. A 15,000-item library: the wanted-set query is one statement and the counts on the page stay correct. Pinned in Task 5.
2. Rows stamped by a different store (`remoteStoreId` set and not the attached id) are not wanted, and with no store attached nothing is removed. Pinned in Tasks 5 and 7.
3. The app suspended or killed mid-download: the next attempt resumes from the partial's length, not from zero. Pinned in Tasks 4 and 7.
4. The disk fills during a write although the floor check passed: the pass stops with hold `lowStorage`, the partial stays, no index row is written. Pinned in Task 7.
5. A switch turned off mid-download: the transfer stops at the next chunk, its partial is deleted, and no kept row appears. Pinned in Task 7.

---

### Task 1: Device storage service (free space, backup exclusion)

**Files:**
- Create: `lib/core/services/storage/device_storage_service.dart`
- Create: `lib/core/services/storage/device_storage_ffi_io.dart`, `lib/core/services/storage/device_storage_ffi_stub.dart`
- Create: `ios/Runner/DeviceStorageHandler.swift`, `macos/Runner/DeviceStorageHandler.swift`, `android/app/src/main/kotlin/app/submersion/DeviceStorageHandler.kt`
- Modify: `ios/Runner/AppDelegate.swift`, `macos/Runner/MainFlutterWindow.swift`, `android/app/src/main/kotlin/app/submersion/MainActivity.kt` (register handlers); `ios/Runner.xcodeproj/project.pbxproj`, `macos/Runner.xcodeproj/project.pbxproj` (file membership: copy the entries `HealthExportHandler.swift` received in commit `b8bcab706f1`)
- Modify: `android/app/src/main/res/xml/data_extraction_rules.xml`, `android/app/src/main/res/xml/backup_rules.xml` (exclude `domain="file" path="Submersion/media_kept/"`; check the support dir's Android path with `path_provider` first and match it)
- Modify: `lib/core/services/storage/cache_location.dart` (add `Directory get mediaKept => _in(_supportBase, 'media_kept')`)
- Test: `test/core/services/storage/device_storage_service_test.dart`, `test/core/services/storage/cache_location_test.dart`

**Interfaces:**
- Produces: `class DeviceStorageService { Future<({int free, int total})?> space(String path); Future<void> excludeFromBackup(String directory); }` and `final deviceStorageServiceProvider = Provider<DeviceStorageService>`. `space` returns null when the platform cannot say (web, a failed call). Channel `app.submersion/device_storage`, methods `space` `{path}` -> `{free: int, total: int}` and `excludeFromBackup` `{path}` -> null.
- Produces: `CacheLocation.mediaKept`.

- [ ] **Step 1: Write failing tests:** `space` decodes `{free: 5, total: 9}` from a mocked channel to `(free: 5, total: 9)`; a `PlatformException` gives null; `excludeFromBackup` sends `{path: '/x'}`; on Android the call is skipped (XML rules cover it). `CacheLocation.mediaKept` is under the support base, not the regenerable base, on a phone layout.
- [ ] **Step 2: Run** `flutter test test/core/services/storage/device_storage_service_test.dart test/core/services/storage/cache_location_test.dart`; expect FAIL (undefined).
- [ ] **Step 3: Implement.** Swift: `URL(fileURLWithPath:).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey])`; exclusion sets `isExcludedFromBackup = true` on the directory URL. Kotlin: `StatFs(path).availableBytes` / `totalBytes`. Linux: `statvfs` via FFI (`f_bavail * f_frsize`, `f_blocks * f_frsize`, glibc 64-bit layout). Windows: `GetDiskFreeSpaceExW` from `kernel32.dll` via FFI. The FFI file is selected with a conditional import so the web build never sees `dart:ffi`.
- [ ] **Step 4: Run** the same tests; expect PASS. Run `flutter analyze`.
- [ ] **Step 5: Commit** `feat(media-store): device free space and backup exclusion service`.

### Task 2: Local cache v28, kept-copy failures table

**Files:**
- Create: `lib/core/database/local_cache_kept_failures_table.dart`
- Modify: `lib/core/database/local_cache_database.dart` (import, export, table list, `schemaVersion => 28`, rung `if (from < 28) await m.createTable(keptCopyFailures);`)
- Test: `test/core/database/local_cache_migration_v28_kept_failures_test.dart`

**Interfaces:**
- Produces: table `KeptCopyFailures` (`kept_copy_failures`): `contentHash` text PK, `mediaId` text, `attempts` int default 0, `errorKind` text (`transient` | `notFound` | `hashMismatch` | `noSpace`), `errorMessage` text nullable, `nextAttemptAt` int nullable (epoch ms; null = wait for retry), `stampsAtFailure` text (the row's `remoteUploadedAt|remoteCompressedUploadedAt` as epoch ms joined by `|`, so a changed stamp re-arms a permanent failure), `updatedAt` int.

- [ ] **Step 1: Write failing tests** modelled on `local_cache_migration_v26_media_aspect_test.dart`: schemaVersion >= 28; a fresh DB has the columns in the order above; a v27 database gains the table and accepts an insert.
- [ ] **Step 2: Run** the test; expect FAIL.
- [ ] **Step 3: Implement** the table and rung; run `dart run build_runner build --delete-conflicting-outputs` in the background (never with `--build-filter`).
- [ ] **Step 4: Run** the test; expect PASS.
- [ ] **Step 5: Commit** `feat(media-store): local cache table for kept copy failures`.

### Task 3: Kept copy store

**Files:**
- Create: `lib/features/media_store/data/kept_copy_store.dart`
- Modify: `lib/features/media_store/data/media_cache_store.dart` (add `kept` and `keptThumb` to `MediaCacheKind`, with `_kindName` `'kept'` / `'keptThumb'`; `evictIfNeeded`, `dropMissingEntries` and `clear` skip both kinds, since their files live under another root)
- Test: `test/features/media_store/data/kept_copy_store_test.dart`, `test/features/media_store/data/media_cache_store_test.dart`

**Interfaces:**
- Produces:
  - `class KeptCopyStore({required LocalCacheDatabase database, required Directory root})`
  - `Future<File?> find(String contentHash, {required bool thumb, DateTime? freshAfter})`: one index read, one stat; a dangling row is deleted and reads as null; a row older than `freshAfter` (by `sourceVersion`) reads as null and is left for the keeper to replace.
  - `Future<File> put(String contentHash, File source, {required bool thumb, String? extension, int? sourceVersion})`: rename, or copy then delete across volumes; indexes `sizeBytes`, `createdAt`, `sourceVersion`.
  - `Future<File> partialFile(String contentHash)` -> `<root>/.partial/<hash>`; `Future<void> discardPartial(String contentHash)`.
  - `Future<void> remove(String contentHash)` (both kinds); `Future<Set<String>> keptHashes()`; `Future<Map<String, int>> sizes()` (hash -> bytes, both kinds summed); `Future<int> totalBytes()`; `Future<int> dropMissing()`; `Future<void> clearAll()` (rows and the whole root, partials included).
  - `Future<bool> promoteFrom(MediaCacheStore cache, String contentHash, {required bool rendition, int? sourceVersion, String? extension})`: moves an existing `original` or `rendition` cache entry into the pool, true when it did.
  - `final keptCopyStoreProvider = FutureProvider<KeptCopyStore?>` (null on the web), root `(await cacheLocation()).mediaKept`, which calls `DeviceStorageService.excludeFromBackup` once when it creates the root.

- [ ] **Step 1: Write failing tests:** put then find returns the file under the kept root with the extension; find on a dangling row returns null and deletes the row; `freshAfter` newer than `sourceVersion` returns null; `remove` deletes both kinds' files and rows; `clearAll` removes partials; `promoteFrom` moves an original out of a `MediaCacheStore` built on a temp dir and leaves no row behind there; `MediaCacheStore.evictIfNeeded` with a tiny originals cap never deletes a `kept` row; `MediaCacheStore.clear(original)` leaves kept rows.
- [ ] **Step 2: Run** both test files; expect FAIL.
- [ ] **Step 3: Implement.** Content-addressed layout as `MediaCacheStore._relativePath` (`kept/<h0h1>/<hash>.<ext>`, `kept_thumbs/<h0h1>/<hash>.jpg`).
- [ ] **Step 4: Run**; expect PASS.
- [ ] **Step 5: Commit** `feat(media-store): kept copy store outside the OS cache`.

### Task 4: Resumable, cancellable store downloads

**Files:**
- Create: `lib/core/services/media_store/resumable_download.dart`
- Modify: `lib/core/services/media_store/s3_media_object_store.dart`, `dropbox_media_object_store.dart`, `google_drive_media_object_store.dart`, `webdav_media_object_store.dart`
- Test: one test per adapter beside its existing test (`test/core/services/media_store/<adapter>_resume_test.dart`), using `test/helpers/fake_s3_server.dart`, `FakeDropboxServer`, `FakeDriveServer` and the WebDAV fake the existing WebDAV test uses.

**Interfaces:**
- Produces: `abstract interface class ResumableDownloadStore { Future<void> getFileFrom(String key, File partial, {TransferProgressCallback? onProgress, bool Function()? isCancelled}); }`. Appends to `partial` starting at its current length; reports progress as total bytes including those already there; checks `isCancelled` between chunks and throws `DownloadCancelled` (declared in the same file) without truncating; a server answering `200` to a ranged request (ignoring Range) restarts the file from zero.
- Consumes: each adapter's existing ranged chunk helpers (`rangeOfAnswer` for WebDAV's `readRange`).

- [ ] **Step 1: Write failing tests per adapter:** with a 3-chunk object and a partial holding the first 1.5 chunks, the server sees a first range starting at that length and the final file equals the object; `isCancelled` returning true after the first chunk throws `DownloadCancelled` and leaves the partial longer than before; a fake that ignores Range yields the correct whole file.
- [ ] **Step 2: Run** the four files; expect FAIL.
- [ ] **Step 3: Implement** `getFileFrom` in each adapter by reusing its chunked download loop with an offset and `FileMode.append`.
- [ ] **Step 4: Run**; expect PASS.
- [ ] **Step 5: Commit** `feat(media-store): resumable cancellable downloads for S3, Dropbox, Drive and WebDAV`.

### Task 5: Wanted set and policies

**Files:**
- Create: `lib/core/services/media_store/offline_copies_policies.dart`
- Create: `lib/features/media_store/data/offline_copy_candidates.dart`
- Test: `test/core/services/media_store/offline_copies_policies_test.dart`, `test/features/media_store/data/offline_copy_candidates_test.dart`

**Interfaces:**
- Produces: `class OfflineCopiesPolicies({SharedPreferences? prefs})` with `keepVideos()`, `setKeepVideos(bool)`, `keepPhotos()`, `setKeepPhotos(bool)`, `useCellular()`, `setUseCellular(bool)`, and `static const` keys from Global Constraints; `final offlineCopiesPoliciesProvider`.
- Produces: `class KeepCandidate { final String mediaId; final String contentHash; final MediaType type; final bool rendition; final DateTime? storeStamp; final String? originalFilename; final String? localPath; }` and
  `class OfflineCopyCandidates({AppDatabase? db})` with
  - `Future<List<KeepCandidate>> wanted({required bool videos, required bool photos, required String storeId, required String deviceId})`: one SQL statement over `media`; conditions exactly as the spec's "What is kept" and "Local to this device" sections; one row per `content_hash` (the newest); `rendition` true when `remote_uploaded_at` is null; ordered `taken_at DESC, created_at DESC`.
  - `Future<Map<String, MediaType>> typesOfHashes()`: hash -> type for every video and photo row with a hash, for counts and switch-off removal.
  - `Future<({int videos, int photos})> eligibleCounts({required String storeId, required String deviceId})`.
  - `Stream<void> changes()`: a Drift watch of `SELECT COUNT(*), MAX(remote_uploaded_at), MAX(remote_compressed_uploaded_at), MAX(created_at) FROM media WHERE content_hash IS NOT NULL`, emitting on change.

- [ ] **Step 1: Write failing tests** on an in-memory `AppDatabase`: policies default false and round-trip; a video from another device with `remote_uploaded_at` is wanted with `rendition: false`; one with only `remote_compressed_uploaded_at` is `rendition: true`; a document is never wanted; `remote_store_id = 'other'` is not wanted, null is; this device's `localFile` row is not wanted, but the same row with `is_orphaned = 1` is, and with `origin_device_id` null it is; two rows with one hash give one candidate; photos only when `photos: true`; order is newest `taken_at` first; with 15,000 seeded rows `wanted` returns 15,000 and the test asserts one query by counting `customSelect` calls through a `QueryInterceptor`.
- [ ] **Step 2: Run** both files; expect FAIL.
- [ ] **Step 3: Implement** with a `customSelect` over `media` (column names from `lib/core/database/tables/media_tables.dart`; `file_type` holds the media type).
- [ ] **Step 4: Run**; expect PASS.
- [ ] **Step 5: Commit** `feat(media-store): offline copy settings and the wanted set`.

### Task 6: Failures repository

**Files:**
- Create: `lib/features/media_store/data/kept_copy_failures_repository.dart`
- Test: `test/features/media_store/data/kept_copy_failures_repository_test.dart`

**Interfaces:**
- Produces: `enum KeptCopyErrorKind { transient, notFound, hashMismatch, noSpace }` and `class KeptCopyFailure` (fields as the table). `class KeptCopyFailuresRepository({required LocalCacheDatabase database, Clock? clock})` with `Future<void> record(KeepCandidate c, KeptCopyErrorKind kind, String message)`, `Future<bool> isDue(KeepCandidate c)` (true with no row, true when the row's `stampsAtFailure` differs from the candidate's, else `nextAttemptAt != null && <= now`), `Future<void> clear(String hash)`, `Future<void> retry(String hash)` (sets `nextAttemptAt` to now), `Future<void> retryAll()`, `Future<void> keepOnly(Set<String> hashes)`, `Stream<List<KeptCopyFailure>> watch()`. Backoff from Global Constraints indexed by `attempts`; `notFound` and `hashMismatch` store `nextAttemptAt` null; `noSpace` is never recorded per item (it is a hold).

- [ ] **Step 1: Write failing tests** with `fakeAsync`/`Clock.fixed`: attempts 1..6 schedule +1 min, +5 min, +30 min, +2 h, +6 h, +6 h; `notFound` is not due until `retry`; a changed stamp makes it due; `keepOnly` drops others.
- [ ] **Step 2: Run**; expect FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run**; expect PASS.
- [ ] **Step 5: Commit** `feat(media-store): kept copy failures with backoff`.

### Task 7: The keeper

**Files:**
- Create: `lib/features/media_store/domain/offline_copies_status.dart`
- Create: `lib/features/media_store/data/offline_copies_keeper.dart`
- Test: `test/features/media_store/data/offline_copies_keeper_test.dart`

**Interfaces:**
- Produces: `enum KeeperHold { off, noStore, offline, waitingForWifi, lowStorage, none }` and `class OfflineCopiesStatus { final KeeperHold hold; final int? freeBytes; final String? currentName; final int? currentBytes; final int? currentTotal; final bool running; }`.
- Produces: `class OfflineCopiesKeeper` with constructor parameters `candidates` (Task 5), `kept` (Task 3), `failures` (Task 6), `policies` (Task 5), `network` (`NetworkStatusService`), `storage` (`DeviceStorageService`), `Future<({MediaObjectStore store, String storeId, MediaCacheStore? cache})?> Function() runtime`, `Future<String> Function() deviceId`, `Clock clock`. Methods: `Future<void> reconcile()` (single-flight: a call during a pass marks one more pass), `Future<void> removeType(MediaType type)`, `Future<void> removeAll()`, `void cancelCurrent()`, `Stream<OfflineCopiesStatus> get status`, `OfflineCopiesStatus get current`, `void dispose()`.
- Consumes: `ResumableDownloadStore.getFileFrom` when the store implements it, else `MediaObjectStore.getFile` into the partial (restart), `StoreKeys.objectKey`, `StoreKeys.renditionKey`, `StoreKeys.thumbKey`, `sha256OfFile`.

Pass algorithm (exact order):
1. Both switches off: hold `off`; stop (removal is `removeType`'s job, called by the page).
2. `runtime()` null: hold `noStore`; stop, removing nothing.
3. `wanted = candidates.wanted(...)`; `toFetch` = wanted minus `kept.keptHashes()`, plus kept renditions whose `sourceVersion` is older than the candidate's stamp.
4. For each item in `toFetch` that `failures.isDue`: network gate (offline: hold `offline`; cellular without `useCellular`: hold `waitingForWifi`; stop either way); space gate using `storage.space(kept root)` and the store's `head` size (null space means proceed); `promoteFrom` the cache; else download into the partial, verify the original's hash (mismatch: record `hashMismatch`, discard partial), `kept.put`, `failures.clear`; then the thumb into `keptThumb` when `remoteThumbUploadedAt` is set, failures ignored. Errors: `MediaStoreException` notFound records `notFound`; other exceptions record `transient`; `FileSystemException` with OS error 28 (ENOSPC) or 112 (Windows) sets hold `lowStorage` and stops, keeping the partial.
5. Tail: remove kept hashes not in the wanted set; `failures.keepOnly(wanted hashes)`; delete partials whose hash is not wanted; `kept.dropMissing()` once a day (timestamp in prefs key `media_keep_last_sweep`).

- [ ] **Step 1: Write failing tests** with an `InMemoryMediaObjectStore`-backed fake that implements `ResumableDownloadStore`, a fake network, a fake storage service and `Clock.fixed`: downloads newest first, one at a time; a hash shared by two rows downloads once; an item in the originals cache is promoted, not downloaded; cellular without the switch gives `waitingForWifi` and downloads nothing; free space under the floor gives `lowStorage` (floor = max(2 GiB, 5% of total)); no runtime gives `noStore` and keeps existing copies; a kept hash no longer wanted is removed in the tail; a partial of half the object is resumed (the fake records the start offset); a write throwing ENOSPC sets `lowStorage`, keeps the partial and writes no row; `cancelCurrent` during a download deletes the partial when the item is no longer wanted and writes no row; a reconcile requested during a pass runs exactly one more pass; `removeType(video)` removes only video hashes.
- [ ] **Step 2: Run**; expect FAIL.
- [ ] **Step 3: Implement.** Status updates throttled to at most one per 250 ms of progress.
- [ ] **Step 4: Run**; expect PASS.
- [ ] **Step 5: Commit** `feat(media-store): offline copies keeper`.

### Task 8: Kept copies reach every reader

**Files:**
- Create: `lib/features/media_store/data/kept_copies_lookup.dart`
- Modify: `lib/features/media/data/services/media_tile_resolver.dart` (new optional `Future<MediaSourceData?> Function(MediaItem, {required bool thumbnail})? kept`, consulted after native resolution is unavailable and before `storeConfirmed`), `lib/features/media/presentation/widgets/media_item_view.dart` (pass it), `lib/features/media/presentation/providers/media_bytes_providers.dart` (`_resolveRemote` asks kept first), `lib/features/media/presentation/providers/resolved_asset_providers.dart` (before the runtime fallback), `lib/features/media/data/resolvers/media_store_source_resolver.dart` and `lib/features/media/presentation/providers/media_resolver_providers.dart` (kept before `remote`), `lib/features/media/data/resolvers/disk_media_store_fetches.dart` (kept before cache in `original`, `rendition`, `thumb`), `lib/features/species_id/presentation/providers/carry_on_providers.dart`, `dive_species_run_providers.dart`, `lib/features/species_id/data/services/transient_downloads.dart` (kept before `cache.get`/`contains` of originals)
- Test: `test/features/media_store/data/kept_copies_lookup_test.dart`, `test/features/media/data/services/media_tile_resolver_test.dart`, `test/features/media/data/resolvers/disk_media_store_fetches_test.dart`, `test/features/media/presentation/providers/resolved_asset_providers_test.dart`

**Interfaces:**
- Produces: `class KeptCopiesLookup({required KeptCopyStore? Function() store})` with `Future<MediaSourceData?> find(MediaItem item, {required bool thumbnail})`: null without a hash; thumbnail requests read `keptThumb` (as `FileData` with `isPoster` for videos and documents) and photos fall back to the kept full copy; full requests read `kept` with `freshAfter: item.remoteUploadedAt == null ? item.remoteCompressedUploadedAt : null`; served with `ServedFrom.storeCache` and tier `original` or `rendition` by the stamps. `final keptCopiesLookupProvider = Provider<KeptCopiesLookup>`.

- [ ] **Step 1: Write failing tests:** the tile resolver serves a kept file when native resolution is `fromOtherDevice` and `remote()` returns null (store detached); a local file still wins over a kept copy; `resolvedFilePath` returns the kept video path with `mediaStoreRuntimeProvider` overridden to null; `DiskMediaStoreFetches.original` returns the kept file without calling the store (fake store throws if called); a video thumbnail request returns the kept poster with `isPoster: true`.
- [ ] **Step 2: Run** the four files; expect FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** the four files plus each modified file's existing test file by path; expect PASS.
- [ ] **Step 5: Commit** `feat(media): play kept copies before the store, with no store attached`.

### Task 9: Providers and app lifetime

**Files:**
- Create: `lib/features/media_store/presentation/providers/offline_copies_providers.dart`
- Modify: `lib/app.dart` (one `ref.listenManual(offlineCopiesKeeperProvider, (_, _) {});` beside `queryCachesKeeperProvider`, and `ref.read(offlineCopiesKeeperProvider)?.reconcile()` on resume in `didChangeAppLifecycleState`)
- Test: `test/features/media_store/presentation/providers/offline_copies_providers_test.dart`

**Interfaces:**
- Produces: `final offlineCopiesKeeperProvider = Provider<OfflineCopiesKeeper?>` (null on the web; builds the keeper, subscribes it to `candidates.changes()` debounced 2 s, `network.changes`, the policies (via `offlineCopiesSettingsProvider`), and `mediaStoreRuntimeProvider` (listened, which also keeps it alive while a switch is on); disposes the keeper); `final offlineCopiesStatusProvider = StreamProvider<OfflineCopiesStatus>`; `final offlineCopiesSettingsProvider = NotifierProvider<OfflineCopiesSettingsNotifier, ({bool videos, bool photos, bool cellular})?>` (null until loaded; setters write prefs then call `reconcile`; turning a switch off first calls `keeper.cancelCurrent()`, and the page then calls `removeType`); `final offlineCopiesSummaryProvider = StreamProvider<OfflineCopiesSummary>` with `class OfflineCopiesSummary { final int videosKept, videosWanted, photosKept, photosWanted; final int videoBytes, photoBytes; final List<KeptCopyFailure> failures; }`, recomputed on keeper status changes and failure changes.
- Consumes: Tasks 3 to 7.

- [ ] **Step 1: Write failing tests** with a `ProviderContainer` and overridden collaborators: a candidates change triggers one reconcile after 2 s, not one per event; a runtime appearing triggers a reconcile; turning videos on triggers a reconcile; the summary counts kept videos by joining kept hashes with `typesOfHashes`.
- [ ] **Step 2: Run**; expect FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run**; expect PASS.
- [ ] **Step 5: Commit** `feat(media-store): run the offline copies keeper while the app runs`.

### Task 10: Offline page, summary row, Storage category

**Files:**
- Create: `lib/features/media_store/presentation/pages/offline_copies_page.dart`, `lib/features/media_store/presentation/widgets/offline_copies_row.dart`, `lib/features/media_store/presentation/widgets/offline_copies_failures_sheet.dart`, `lib/features/media_store/presentation/widgets/offline_copies_dialogs.dart`
- Modify: `lib/features/media_store/presentation/pages/photos_videos_page.dart` (row after `PhotosStatusLine`, before the upload settings; hidden on the web), `lib/core/router/app_router.dart` (child route `offline`, name `photosOffline`, under `photos-media`), `lib/core/services/storage/storage_category.dart` (`StorageCategoryId.offlineCopies`), `lib/core/services/storage/storage_inventory.dart` (category in `StorageGroup.mediaCache`, measured by `KeptCopyStore.totalBytes`), `lib/features/settings/presentation/pages/storage_usage_page.dart` (label), all 11 `lib/l10n/arb/app_*.arb` then `flutter gen-l10n`
- Test: `test/features/media_store/presentation/pages/offline_copies_page_test.dart`, `test/features/media_store/presentation/widgets/offline_copies_row_test.dart`, `test/core/services/storage/storage_inventory_test.dart`

**Interfaces:**
- Consumes: Task 9 providers.
- l10n keys (English values; translate the rest): `settings_offline_title` "Offline on this device"; `settings_offline_rowOff` "Off"; `settings_offline_rowVideosAndPhotos` "Videos and photos, {kept} of {total} videos"; `settings_offline_rowVideos` "Videos, {kept} of {total} kept"; `settings_offline_rowPhotos` "Photos, {kept} of {total} kept"; `settings_offline_keepVideos` "Keep videos on this device"; `settings_offline_keepPhotos` "Keep photos on this device"; `settings_offline_keptLine` "{kept} of {total} kept, {size}"; `settings_offline_allKept` "All {total} kept, {size}"; `settings_offline_nothingYet` "Nothing to keep yet"; `settings_offline_useMobileData` "Use mobile data"; `settings_offline_waitsForWifi` "Off: downloads wait for Wi-Fi"; `settings_offline_holdWaitingForWifi` "Waiting for Wi-Fi"; `settings_offline_holdOffline` "No connection"; `settings_offline_holdLowStorage` "Paused: {free} free on this device"; `settings_offline_holdNoStore` "Connect {store} on this device to keep copies"; `settings_offline_downloading` "Downloading {name}, {done} of {total}"; `settings_offline_keepOpen` "Downloads run while Submersion is open. For a large first download, keep it open on Wi-Fi."; `settings_offline_failures` "{count, plural, =1{1 couldn't download} other{{count} couldn't download}}"; `settings_offline_retry` "Retry"; `settings_offline_retryAll` "Retry all"; `settings_offline_errorNotFound` "Not in the cloud copy"; `settings_offline_errorHash` "The downloaded file didn't match"; `settings_offline_errorTransient` "Couldn't connect. Trying again later."; `settings_offline_remove` "Remove offline copies"; `settings_offline_removeConfirmTitle` "Remove offline copies?"; `settings_offline_removeConfirmBody` "Removes {count} copies, {size}, from this device. They stay in {store}."; `settings_offline_offVideosTitle` "Remove kept videos?"; `settings_offline_offPhotosTitle` "Remove kept photos?"; `settings_offline_offBody` "Removes {count} copies, {size}, from this device. They stay in {store}."; `settings_offline_removeAction` "Remove"; `settings_storageUsage_category_offlineCopies` "Offline copies".

- [ ] **Step 1: Write failing widget tests:** the row reads "Off" with both off and opens `/settings/photos-media/offline`; with videos on and 412 of 1,137 it reads "Videos and photos, 412 of 1,137 videos" when photos are on too; the page shows both switches, a progress bar while `running` with a current item, the low-storage line with the formatted free size, the failures row with the plural count, and the keep-open hint only while more than 10 items remain; turning videos off shows the confirmation and on confirm calls `removeType(MediaType.video)` and writes the pref, on cancel changes nothing; Remove offline copies confirms and calls `removeAll` and turns both off; the failures sheet lists dive date, file name and reason, and Retry calls `failures.retry(hash)`; the page renders without overflow at 320 px wide with a 60-character file name and 15,000 items; the inventory lists `offlineCopies` in the media cache group.
- [ ] **Step 2: Run** the three files; expect FAIL.
- [ ] **Step 3: Implement** with `SwitchListTile`, `LinearProgressIndicator`, sizes through the app's existing byte formatter (find it via `settings_storageUsage` rows) and numbers with `NumberFormat.decimalPattern(locale)`. Strings in all 11 arb files, then `flutter gen-l10n`.
- [ ] **Step 4: Run** the three files plus `photos_videos_page_test.dart` and `storage_usage_page_test.dart` by path; expect PASS.
- [ ] **Step 5: Commit** `feat(media-store): Offline on this device page`.

### Task 11: Finish

- [ ] **Step 1:** `dart format .`, `flutter analyze` (whole repo, zero issues).
- [ ] **Step 2:** Run every test file written or changed in Tasks 1 to 10, by path.
- [ ] **Step 3:** After screenshots with the throwaway golden test in `test/_pr_shots/` (never committed): Photos and videos phone and desktop, Offline page phone light and dark at three states (downloading, low storage, all kept with failures), Storage phone.
- [ ] **Step 4:** Confirm `git status` shows no `test/_pr_shots/`, `goldens/` or `failures/` staged.
