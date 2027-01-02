# Photo library items: thumbnail only in the cloud. Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans, in one session, task by task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A per-platform switch that keeps only a thumbnail in the media store for photo library items, and a safe way to remove the full copies already there.

**Architecture:** One immutable value, `LibraryThumbnailRule`, answers "is this item thumbnail only?". Dart predicates and their SQL twin both take it, so the pipeline, backfill, counts, badge and menus cannot disagree. Removals are a third transfer-queue direction, drained by a new processor that proves the photo is in this device's library before it deletes anything.

**Tech Stack:** Flutter, Riverpod, Drift, photo_manager, ARB localizations.

**Spec:** [2026-12-30-library-photos-thumbnail-only-design.md](../specs/2026-12-30-library-photos-thumbnail-only-design.md) (issue #5815)

## Global Constraints

- No schema change. The two values live in the synced `settings` table: `media_library_thumbnails_only_apple`, `media_library_thumbnails_only_android`, `'true'` or `'false'`, off by default. Reads never throw and fall back to off.
- Nothing is ever deleted from a photo library, and a removal never reads an original (no `originBytes`, `originFile`).
- Any doubt keeps the full copy: a throw, no permission, limited access, no identifier, no thumbnail.
- `lib/features/media/data/repositories/media_repository.dart` is far over the size limit: only signature changes there; new queries go in new files.
- User-facing text goes in every `lib/l10n/arb/app_*.arb`. No em-dashes. Colours, spacing and radii from `docs/developer/ui-conventions.md`.
- Tests: only the files a task writes or changes, by path.

## Review Focus

1. **A look-alike in the library** (a burst neighbour matched by name and time, cached as this item's asset): the copy stays. Task 5.
2. **The same bytes on two items**, one linked from a file: the copy stays for the file. Task 6.
3. **The switch goes off by sync while removals are queued:** they finish without deleting. Task 6.
4. **An uploaded item whose thumbnail never made it to the store:** still counted as copied, and the removal makes the thumbnail first. Tasks 2 and 6.
5. **Android items marked missing before the switch was turned on:** the next check clears the mark. Task 9.

## File map

| File | Responsibility |
| --- | --- |
| `lib/features/media_store/domain/library_thumbnail_rule.dart` | The rule and `PhotoLibraryKind` |
| `lib/features/media_store/data/library_thumbnail_sql.dart` | SQL twin of `LibraryThumbnailRule.covers` |
| `lib/core/services/media_store/library_thumbnails_policy.dart` | Read and write the two synced values; build the rule |
| `lib/features/media/data/repositories/library_full_copies_repository.dart` | Find full copies, rows by hash, clear the stamps |
| `lib/features/media/data/services/library_photo_check.dart` | Is this exact photo in this device's library? |
| `lib/features/media_store/data/media_transfer_queue_removals.dart` | Queue part: enqueue, cancel, tally removals |
| `lib/features/media_store/data/full_copy_removal_processor.dart` | One removal, checks then delete |
| `lib/features/media_store/presentation/providers/library_thumbnails_providers.dart` | Rule, policy, state and actions for the UI |
| `lib/features/media_store/presentation/widgets/library_thumbnails_settings.dart` | Switch, row and dialog |
| `lib/features/media/presentation/widgets/media_viewer_notice.dart` | The dark pill, shared with "Still loading" |
| `lib/features/media/presentation/widgets/library_thumbnail_view.dart` | A video's still with the label |

---

### Task 1: The rule and its stored values

**Files:** Create the rule, the policy and the providers file; tests `test/features/media_store/domain/library_thumbnail_rule_test.dart`, `test/core/services/media_store/library_thumbnails_policy_test.dart`.

**Produces:**

```dart
enum PhotoLibraryKind { apple, android }

class LibraryThumbnailRule extends Equatable {
  const LibraryThumbnailRule({this.apple = false, this.android = false, this.deviceId, this.library});
  static const off = LibraryThumbnailRule();
  bool get isOff;
  bool get ownIsOn;                 // this device's own switch
  bool covers(MediaItem item);      // the item keeps only a thumbnail
  bool excusesMissing(MediaItem item);
}

class LibraryThumbnailsPolicy {
  LibraryThumbnailsPolicy({AppSettingsRepository? settings, Future<String?> Function()? deviceId, PhotoLibraryKind? library});
  Future<bool> isOn(PhotoLibraryKind kind);
  Future<void> set(PhotoLibraryKind kind, bool value);
  Future<LibraryThumbnailRule> rule();
}
```

Providers: `photoLibraryKindProvider` (null without `devicePhotoLibrary`), `libraryThumbnailsPolicyProvider`, `libraryThumbnailRuleProvider` (`FutureProvider`, re-read on `watchSettingsChanges`).

`covers`, in order: not `platformGallery` is false; linked by this device with a library uses `ownIsOn`; a non-empty `cloudAssetId` uses `apple`; anything else uses `apple || android`. `excusesMissing`: `library == android && android && remoteThumbUploadedAt != null`.

- [ ] Write the rule tests: a table over (own, Apple identifier, neither, no origin) x (off, apple, android) x (iPhone, Android, Windows), and one non-gallery row per other source type, never covered.
- [ ] Write the policy tests: default off; each value round-trips alone; a throwing settings store and a throwing device id read as off and null.
- [ ] Run both, expect failure to compile. Implement. Run, expect pass. Commit `feat(media-store): rule for thumbnail-only library items`.

### Task 2: Counts, backfill and badge follow the rule

**Files:** Modify `media_backup_status.dart`, `media_repository.dart` (`getBackfillCandidateIds`, `isUploadCandidate`, `countUploadProgress`, `_uploadDone`), `media_backfill_service.dart`, `media_upload_progress_provider.dart`, `species_cover_adopter.dart`, `media_provenance.dart`, `media_status.dart`, `media_provenance_providers.dart`. Create `library_thumbnail_sql.dart`. Tests: `test/features/media_store/media_backup_status_test.dart`, `test/features/media/data/repositories/media_repository_library_rule_test.dart`, `test/features/media/domain/entities/media_status_test.dart`, `media_provenance_test.dart`.

**Produces:** a named parameter `LibraryThumbnailRule library = LibraryThumbnailRule.off` on `isThumbOnlyMedia`, `isBackedUp`, `MediaProvenance.from`, `BackupFacts.from` and the three repository methods; `Expression<bool> coveredByLibraryRule($MediaTable m, LibraryThumbnailRule rule)`; `BackupFacts.standsInForOriginal` and `BackupFacts.thumbnailIsEnough`.

A covered row is done once it has **any** stamp (thumbnail, original or rendition). `standsInForOriginal` is `backedUp`, except false for a covered row with no original or rendition stamp; `mediaStatusFor` uses it, and only it, for `coveredByStore`.

- [ ] Tests: the SQL twin agrees with `isBackedUp` for every row of a table of origins, identifiers, stamps and switches; a covered row with only a thumbnail is not a backfill candidate, counts as copied and gets `MediaStatus.none`; the same row missing its original is `broken`, not `cloudOnly`; an Immich row missing its original stays `cloudOnly`; a covered row with an original stamp and no thumbnail is done.
- [ ] Run, see them fail, implement, pass. Regenerate mocks (`dart run build_runner build --delete-conflicting-outputs`), since signatures changed. Commit `feat(media-store): count a library item's thumbnail as its copy`.

### Task 3: The upload step decides

**Files:** Modify `media_upload_pipeline.dart` (constructor parameter `Future<LibraryThumbnailRule> Function()? libraryRule`, read once per entry), `media_store_providers.dart`, `media_reupload_menu.dart` and its callers, `media_info_panel.dart` (`_offerUpload` is false when `thumbnailIsEnough`). Tests: `test/features/media_store/media_upload_pipeline_library_rule_test.dart`, `test/features/media_store/media_reupload_menu_test.dart`, the info panel's test.

- [ ] Tests, each asserting the store's keys afterwards: a covered photo and a covered video put only `smv1/thumbs/`; a plain, a repair and an override entry all do the same; an entry queued before the switch went on does too; a covered row with a thumbnail stamp finishes as `deduplicated` without resolving its source; a `localFile` row uploads in full with both switches on; with the switch off again the next entry uploads the original.
- [ ] Fail, implement, pass. Commit `feat(media-store): upload only thumbnails of covered library items`.

### Task 4: Finding and unstamping full copies

**Files:** Create `library_full_copies_repository.dart`; test beside its siblings.

**Produces:**

```dart
class LibraryFullCopy { final String mediaId; final String contentHash; final int bytes; }
class LibraryFullCopiesRepository {
  Future<List<LibraryFullCopy>> find({required String storeId, required LibraryThumbnailRule rule});
  Future<List<MediaItem>> rowsWithHash(String contentHash);
  Future<void> clearFullCopyStamps(String mediaId);
}
```

`find` returns covered rows with an original or rendition stamp made in `storeId` or naming no store, that this device may try: `ownIsOn`, and linked by this device, or on an Apple device carrying an Apple identifier. `bytes` is the original's size plus the rendition's, whichever are stamped. `clearFullCopyStamps` clears both stamps, the level and the size in one transaction with `markFactsPending(group: SyncFactGroups.mediaUpload)`.

- [ ] Tests: another store's row, a file row, another Android phone's row and a thumbnail-only row are left out; on Apple another iPhone's row with an identifier is in; the thumbnail stamp survives the clear and a pending upload-fact record exists.
- [ ] Fail, implement, pass. Commit `feat(media-store): find the full copies a device may remove`.

### Task 5: Is this exact photo here?

**Files:** Create `library_photo_check.dart`; test `test/features/media/data/services/library_photo_check_test.dart`.

**Produces:** `enum LibraryPresence { present, notFound, unknown }` and `LibraryPhotoCheck({required AssetResolutionService resolution, required GalleryAssetReader reader, required CloudIdentifierSource identifiers, required Future<PhotoPermissionStatus> Function() permission, required PhotoLibraryKind library, required String? deviceId}).check(MediaItem item)`.

Linked here: `reader.exists(platformAssetId)` is enough. Otherwise, on Apple only: take the resolved local id and accept it only if its identifier equals `cloudAssetId` and it exists; on a mismatch call `reresolve` once and compare again. Not found counts only under full access; limited, denied or a throw is `unknown`.

- [ ] Tests: own photo present; own photo gone; another device's photo by identifier; a cached look-alike with another identifier is `notFound`; a look-alike whose re-search finds the right photo is `present`; an Android phone never accepts another phone's item; limited, denied and throwing are `unknown`; the fake reader fails the test if an original is read.
- [ ] Fail, implement, pass. Commit `feat(media): check that the library holds one exact photo`.

### Task 6: Removals in the transfer queue

**Files:** Create `media_transfer_queue_removals.dart`, `full_copy_removal_processor.dart`. Modify the queue repository (part line, `_summarize`), `media_transfer_summary.dart` (`removing`), `media_store_worker.dart` (`removalProcessor`), the gate and wiring in `media_store_providers.dart`, `photos_status.dart` and `photos_status_line.dart` (`PhotosRemoving(count)`), `transfers_view.dart`. Tests: `media_transfer_queue_removals_test.dart`, `full_copy_removal_processor_test.dart`, `media_store_worker_delete_test.dart`, `domain/photos_status_test.dart`, `transfers_page_delete_tile_test.dart`.

**Produces:**

```dart
const String kRemovalDirection = 'removeFullCopy';
enum CopyKept { notFound, noAccess }          // stored in payloadJson as {"kept": name}
extension MediaTransferQueueRemovals on MediaTransferQueueRepository {
  Future<int> enqueueRemovals(List<({String mediaId, String contentHash})> copies);
  Future<int> cancelRemovals();               // pending rows only
  Future<void> markKept(int id, CopyKept why); // done, with the reason
  Stream<RemovalTally> watchRemovals();       // outstanding ids, kept reason by media id
}
```

The processor, per entry: the row still exists and the rule still covers it, else done; `LibraryPhotoCheck`, else `markKept`; `head(thumbKey)`, else generate, upload and stamp, and fail for retry if none can be made; then, unless another row with the hash still needs a full copy (it has a full stamp, or is not covered), delete the original under every extension those rows use and the rendition; last, clear the stamps. Deleting before clearing means a crash in between leaves a stamped row, which the next run or the verify sweep puts right.

Gate: a removal runs on cellular when the thumbnail is already stamped, else it follows the photo policy.

- [ ] Queue tests: enqueueing replaces a finished or failed removal and leaves a live one; cancel leaves a transferring row and every upload; a removal never counts as an upload in the summary.
- [ ] Processor tests: each check failing on its own leaves every key and stamp; Review Focus 2, 3 and 4; both rows of shared bytes covered, gone only after the second; a delete that throws keeps the stamps and retries; a second run after a crash between delete and clear finishes; running twice is harmless.
- [ ] Widget tests: the Uploads row for a removal in each state, "Full copy kept" for a kept one; the status line says "Removing full copies, {count} to go".
- [ ] Fail, implement, pass. Commit `feat(media-store): remove full copies through the transfer queue`.

### Task 7: Verify picks up leftovers

**Files:** Modify `media_verify_service.dart` (`Future<bool> Function(String contentHash)? queueLeftover`), `media_sweep_providers.dart` and the scheduled cleanup's construction of the service. Test: `test/features/media_store/media_verify_service_test.dart`.

An object or rendition whose hash has rows but no full stamp on any of them is offered to `queueLeftover`, which queues a removal when every row is covered and has its thumbnail. The sweep itself never deletes it: only the processor's library check may, since a lost stamp must not cost the last copy. Not on a dry run or a deferred one.

- [ ] Tests: a leftover is queued and still present after the sweep; a row still waiting for its first upload is not offered; a removed copy is not re-uploaded by the next sweep; a missing thumbnail is repaired as a thumbnail.
- [ ] Fail, implement, pass. Commit `feat(media-store): verify finishes a half-done removal`.

### Task 8: The setting

**Files:** Create `library_thumbnails_settings.dart`; modify `photos_advanced_section.dart` (below `PhotosQualitySettings`, only when attached and `photoLibraryKindProvider` is not null and `mediaAttach`), the providers file, all ARB files. Test: `test/features/media_store/presentation/widgets/library_thumbnails_settings_test.dart`.

**Produces:** `libraryFullCopiesProvider` (count, bytes counted once per hash, removing, kept by reason), `libraryCopyRemovalProvider` (`start()`, `stop()`).

Copy, verbatim from the spec, plus: dialog title "Remove full copies from {account}?"; body "Up to {count} photos and videos, about {size}. A thumbnail of each stays, and nothing is deleted from your Photos library." (Android: "from this phone."); "Only copies of items found in this device's library are removed." (Android: "in this phone's library"); buttons "Keep them" and "Remove copies"; row "Remove full copies", "Up to {count} items, about {size}"; while running "{count} to go."; kept "{count} full copies stay: not found in this device's library." and "{count} full copies stay: Submersion can't see this device's whole photo library."; turning off "Nothing is uploaded now. For full copies, use Upload everything already attached."

- [ ] Tests: wording per platform; hidden with no library, in a browser, and with no store; turning on saves and opens the dialog only when copies exist; "Keep them" queues nothing; "Remove copies" queues all; a failed save puts the switch back and says so; turning off cancels waiting removals and shows the message; the row with 0, 1 and 2,168 items; 320 px and 1200 px wide without overflow.
- [ ] Fail, implement, pass. Commit `feat(media-store): setting to keep only thumbnails of library items`.

### Task 9: When the original is gone

**Files:** Modify `media_source_data.dart` (`UnavailableKind.keptAsThumbnail`), `verify_result.dart` (`VerifyResult.keptAsThumbnail`), `platform_gallery_resolver.dart` (constructor `Future<bool> Function(MediaItem)? excusesMissing`, used where a miss is judged on the linking device), `media_orphan_reconciler.dart` (both read as not missing), every exhaustive switch the analyzer names, `media_resolver_providers.dart`. Tests: the resolver's and reconciler's test files.

- [ ] Tests: Android with the switch on and a thumbnail stamp gives `keptAsThumbnail` for a full, a thumbnail and a verify request; without either it is `notFound`; Apple is always `notFound`; a row already marked missing is unmarked; the verification sweep does not mark one.
- [ ] Fail, implement, pass. Commit `feat(media): do not mark freed Android photos missing`.

### Task 10: The viewer says why it is soft

**Files:** Modify `media_tile_resolver.dart`, `media_item_view.dart` (`ValueChanged<UnavailableKind>? onLibraryThumbnail`), `media_viewer_still_loading.dart` (built on the new `MediaViewerNotice`), `media_viewer_photo.dart`, `media_viewer_video_item.dart`, `site_media_viewer_page.dart`. Tests: `media_tile_resolver_test.dart`, `media_viewer_photo_test.dart`, a new `library_thumbnail_view_test.dart`.

A full-size request for a gallery row with only a thumbnail stamp tries, in order: an offline copy at full size; for a foreign row, the store's full copy by probe (late stamps, as today); the stored thumbnail. `mediaBytesProvider` is unchanged: a thumbnail is never handed out as the original's bytes for sharing.

Label by the library's answer: `notFound` on Apple "Thumbnail only. The full photo is no longer in your Photos library."; `notFound` or `keptAsThumbnail` on Android "Thumbnail only. The full photo isn't on this phone. Look for it in Google Photos."; anything else "Thumbnail only. The full photo is in the photo library on {device}." or, with no name, "Thumbnail only. The full photo is in the photo library it was added from."

- [ ] Tests: each label; an offline copy shows full size and no label; a late original stamp still serves the original; a video shows its still and the label and no play button; an Immich item shows no label; a long device name at 320 px wraps inside the page.
- [ ] Fail, implement, pass. Commit `feat(media): label a thumbnail that stands in for a library photo`.

### Task 11: Guide and finish

- [ ] Add "Photos already in your photo library" to `docs/user/media-sync.md` after Upload quality: what the switch does per platform, removing copies, what each device shows, the limits. Run `python3.14 scripts/checks/check_docs_links.py`, expect ok.
- [ ] `dart format .`, `flutter analyze` (expect no issues), then every test file above by path.
- [ ] After screenshots of the setting, the dialog and row, and the viewer label.
