# Dive Center Photos Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline in one session (never subagents). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Give the dive center page a "Photos" card of media linked to the center itself and a read-only "Media from dives" card (issue #1744).

**Architecture:** A new owner column `media.dive_center_id` (schema v417) makes a media row a center photo, exactly as `media.equipment_id` makes one a gear photo. The center's Photos card is modelled on the gear item's Photos card (held add and unlink in the page's sitting, written at Save). The site page's "Media from dives" query, providers and card are generalized over a `DiveMediaScope` (site or dive center) and reused on the center page. Center-only rows are held out of sync exports while a device below v417 is in the library.

**Tech Stack:** Flutter, Drift (SQLite), Riverpod, the app's sync serializer and held-media machinery.

**Spec:** `docs/design/specs/2026-12-05-dive-center-photos-design.md`

## Global Constraints

- Links only: every center photo is a media row pointing at the original (gallery asset, linked file, URL). No path in this feature copies a file into app storage or stores image bytes; never call `MediaImportService.importLocalFileForDive`.
- Schema rung is v417; the compatibility floor does not move. Table change in `lib/core/database/tables/media_tables.dart`, rung in `lib/core/database/migrations/ladder/rungs_v340_onward.dart`, column helper in `lib/core/database/migrations/helpers/media_migrations.dart`, backstop in beforeOpen. Nothing added to `database.dart` except the `currentSchemaVersion` bump and the `migrationVersions` entry.
- Desktop drop routing is unchanged: no `MediaDropDestination` case for center pages.
- Every user-facing string goes through l10n in every `lib/l10n/arb/app_*.arb`, then `flutter gen-l10n`.
- Colours, spacing and type come from the APIs in `docs/developer/ui-conventions.md`.
- No em-dashes anywhere. Commits carry no tool attribution.
- Local tests: run only the test files written or changed, by path.

## Review Focus

1. A device on an older build in the library: a center-only photo must not be exported while it is present, and its sweep's tombstone must not delete the row here. (Task 3 tests.)
2. A center photo older than 24 hours on this build must survive the orphan sweep. (Task 2 test.)
3. Deleting a center whose photo is also a dive photo keeps the row on the dive. (Task 4 test.)
4. A center with no dives and no photos renders exactly as before: neither card present. (Task 8 test.)
5. Cancel on a sitting that added and unlinked center photos writes nothing. (Task 6 test.)

---

### Task 1: Schema v417 and the entity field

**Files:**
- Modify: `lib/core/database/tables/media_tables.dart` (after `equipmentId`)
- Modify: `lib/core/database/migrations/helpers/media_migrations.dart`, `lib/core/database/migrations/ladder/rungs_v340_onward.dart`, the beforeOpen backstop list (part file beside `before_open.dart`, which is at its line guard)
- Modify: `lib/core/database/database.dart` (`currentSchemaVersion = 416`, add `417` to `migrationVersions`)
- Modify: `lib/features/media/domain/entities/media_item.dart`, `lib/features/media/data/repositories/media_row_mapper.dart`, `lib/features/media/data/repositories/media_row_restore.dart`, `lib/features/agent_access/data/documents/media_document.dart`
- Test: `test/core/database/migration_v417_media_dive_center_test.dart`, the existing `media_item` entity test

**Interfaces:**
- Produces: column `media.dive_center_id TEXT NULL REFERENCES dive_centers(id) ON DELETE SET NULL`, index `idx_media_dive_center_id`; `MediaItem.diveCenterId` (`String?`, in constructor, `copyWith` with the `_undefined` sentinel like `equipmentId`, `props`); Drift `MediaCompanion.diveCenterId`.

- [ ] **Step 1: Failing migration test** modelled on `migration_v415_map_overlays_test.dart`: `'v417 is in the ladder and keeps the floor'` (`migrationVersions` contains 417, floor is not 417); `'upgrading from v416 adds media.dive_center_id and its index'` (PRAGMA `table_info('media')` has `dive_center_id`; `PRAGMA index_list('media')` has `idx_media_dive_center_id`); `'a database already carrying the column keeps its values'`.
- [ ] **Step 2: Run** `flutter test test/core/database/migration_v417_media_dive_center_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement** `TextColumn get diveCenterId => text().nullable().references(DiveCenters, #id, onDelete: KeyAction.setNull)();`, `Future<void> _assertMediaDiveCenterIdColumn()` (same shape as `_assertMediaEquipmentIdColumn`), rung `if (from < 416) await _assertMediaDiveCenterIdColumn();` plus progress, backstop call, version bump. Thread `diveCenterId` through `MediaItem`, the row mapper, the restore path (kept only when the center still exists, as `kept(row.equipmentId, gear)` does) and the agent document (`'dive_center_id': m.diveCenterId`). Run build_runner unfiltered in the background.
- [ ] **Step 4: Add** a `MediaItem` test: `copyWith(diveCenterId: null)` clears, omitted keeps, and the field takes part in equality.
- [ ] **Step 5: Run** both test files. Expected: PASS. `flutter analyze`.
- [ ] **Step 6: Commit** `feat(media): add media.dive_center_id (schema v417)`.

### Task 2: A center link counts as a logbook link

**Files:**
- Modify: `lib/features/media/data/repositories/media_repository.dart` (`isLinkedToLogbook`; keep rules in `partitionMediaForDiveDeletion`, `partitionMediaForSiteDeletion`, `partitionMediaForEquipmentDeletion`, `partitionForSiteUnlink`, `partitionForEquipmentUnlink`, the dive unlink partition; any other `siteId != null` keep rule)
- Modify: `lib/features/media/data/repositories/media_parent_cascade.dart`, `lib/features/divers/data/repositories/diver_repository.dart` (`_dyingMediaParents`), `lib/core/services/sync/held_media_releaser.dart` (a row that gained a center link is placed)
- Test: `test/features/media/data/repositories/media_parent_cascade_test.dart`, the orphan sweep repository test, the partition tests

**Interfaces:**
- Produces: `DyingMediaParents.diveCenterIds` (`Set<String>`, default empty, in `isEmpty`); `MediaSurvivor.diveCenterId` (`String?`); `mediaRowLivesOn` and `planMediaCascade` count `diveCenterId`.

- [ ] **Step 1: Failing tests:** `'getSweepableOrphanIds spares a row linked only to a dive center'`; `'a dive deletion keeps a photo its center still links'` (row in `unlinkIds`, not `doomed`); the same for a site and a gear deletion; `'planMediaCascade dooms a row whose only link is a dying center'`; `'planMediaCascade keeps a center-linked row when only its dive dies'` (survivor with `diveId` named, `diveCenterId` null); `'deleting a diver dooms the photos of their centers'`.
- [ ] **Step 2: Run** those files. Expected: FAIL.
- [ ] **Step 3: Implement** by adding `| m.diveCenterId.isNotNull()` / `|| row.diveCenterId != null` to each rule, a `reach(parents.diveCenterIds, (m, c) => m.diveCenterId.isIn(c))` read, and `diveCenterIds: SELECT id FROM dive_centers WHERE diver_id = ?` in the diver's dying parents. Survivors with a dying center have the column cleared with `_unlinkColumns` in the diver cascade's survivor step.
- [ ] **Step 4: Run** again. Expected: PASS.
- [ ] **Step 5: Commit** `feat(media): count a dive center link as a logbook link`.

### Task 3: Hold center-only photos from older devices

**Files:**
- Modify: `lib/core/services/sync/held_media_export.dart`, `lib/core/services/sync/sync_service.dart` (deletion guard near the `isDeliberateHeldMediaDelete` call), `lib/core/services/nearby/nearby_sync_protocol.dart`, `lib/core/services/sync/sync_data_serializer.dart` (the two `isUnplacedKeptMediaRow` / `unplacedKeptMediaIn` uses)
- Test: `test/core/services/sync/held_media_sync_test.dart`, `test/core/services/sync/held_media_delete_test.dart`

**Interfaces:**
- Produces: `const int centerMediaSchemaVersion = 417;` and `heldMediaSchemaVersion` stays 401 for the deliberate-delete test of kept rows. `isOlderThanHeldMedia(manifest)` compares against `centerMediaSchemaVersion` (the hold decision); `bool isCenterOnlyMediaRow(Map<String, dynamic> row)` (has `diveCenterId`, no `diveId`/`siteId`/`equipmentId`); `bool isHeldCandidateMediaRow(Map<String, dynamic> row) => isUnplacedKeptMediaRow(row) || isCenterOnlyMediaRow(row)`; `heldMediaIdsForExport` also selects center-only rows; `bool isDeliberateHeldMediaDelete(String? hlc, Map<String, int> writerSchemas, {int minimumSchema = heldMediaSchemaVersion})`.
- Decision (plan's call, within the spec): the hold switches on while any peer is below v417. That also holds kept-with-no-place rows from peers on 401 to 416 until they update, which delays those rows and loses nothing. It keeps the one boolean the export path already threads.

- [ ] **Step 1: Failing tests:** `'a center-only photo stays out of the export while a v416 peer is present'`; `'it goes out once every peer is at v417'` (released and stamped); `'a center photo with a dive is never held'`; `'a delete of a held center photo from a v416 device is ignored'`; `'a delete from a v417 device is applied'`; nearby: `'a v416 nearby peer is not sent a center-only photo'`.
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement.** The serializer and sync service switch their row checks to `isHeldCandidateMediaRow`; the deletion guard passes `minimumSchema: centerMediaSchemaVersion` when the local row is center-only; nearby compares against `centerMediaSchemaVersion`. Update the file's doc comments.
- [ ] **Step 4: Run** both files. Expected: PASS.
- [ ] **Step 5: Commit** `feat(sync): hold center-only photos from devices before v417`.

### Task 4: Center photo reads, unlink and the delete cascade

**Files:**
- Modify: `lib/features/media/data/repositories/media_repository.dart`, `lib/features/media/data/services/media_unlink_service.dart`, `lib/features/dive_centers/data/repositories/dive_center_repository.dart`, `lib/features/dive_centers/presentation/widgets/dive_center_delete_usage.dart` and its two callers (`dive_center_detail_page_editing.dart`, `dive_center_list_content.dart`)
- Create: `lib/features/media/presentation/providers/dive_center_media_providers.dart`
- Test: `test/features/dive_centers/data/repositories/dive_center_repository_test.dart` (delete group), media repository tests, `test/features/dive_centers/presentation/widgets/dive_center_delete_usage_dialog_test.dart`

**Interfaces:**
- Produces in `MediaRepository`: `Future<List<MediaItem>> getMediaForDiveCenter(String centerId)` (oldest first, browsable types only); `Future<List<MediaItem>> getGalleryLinksForDiveCenter(String centerId)`; `Future<int> getMediaCountForDiveCenters(List<String> centerIds)`; `Future<void> unlinkFromDiveCenter(List<String> mediaIds)`; `partitionForDiveCenterUnlink(List<String> mediaIds)` (same record type as the site one); `partitionMediaForDiveCenterDeletion(List<String> centerIds)` returning `({List<MediaItem> doomed, List<String> unlinkIds})`; `Future<void> unlinkMediaFromDeletedDiveCenters(List<String> mediaIds)`.
- `MediaUnlinkService.unlinkFromDiveCenter(List<String> mediaIds)` returning `SiteUnlinkOutcome`-shaped `DiveCenterUnlinkOutcome`.
- Providers: `mediaForDiveCenterProvider` (`FutureProvider.family<List<MediaItem>, String>`, invalidated on `watchMediaChanges`).
- `readDiveCenterDeleteUsage` returns `({int dives, int photos})`; `withDiveCenterDeleteUsage(l10n, body, usage)` adds `diveCenters_dialog_deletePhotosGo(count)` when photos > 0.

- [ ] **Step 1: Failing tests:** `'deleting a center deletes and tombstones its center-only photos'`; `'deleting a center keeps a photo a dive still links, with dive_center_id cleared and stamped'`; `'unlinkFromDiveCenter deletes a center-only row and clears the link on a dive photo'`; `'the delete confirmation names how many photos go'` (and says nothing at 0).
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement.** `deleteDiveCenter` reads the partition inside its transaction, calls `unlinkMediaFromDeletedDiveCenters` there, and hands `doomed` to `MediaDeletionCoordinator.deleteMediaItems` after the commit, as `EquipmentRepositoryImpl._cascadeMediaForEquipmentDeletion` does. The repository takes the coordinator and media repository as optional constructor parameters with the app's defaults. Add the arb string `diveCenters_dialog_deletePhotosGo` ("{count, plural, =1{Its 1 photo is unlinked.} other{Its {count} photos are unlinked.}}"; the originals stay where they are).
- [ ] **Step 4: Run.** Expected: PASS.
- [ ] **Step 5: Commit** `feat(dive-centers): unlink a center's photos when it is deleted`.

### Task 5: The dive center attach target and import paths

**Files:**
- Modify: `lib/features/media/domain/value_objects/media_attach_target.dart` and every exhaustive switch the analyzer then flags (`network_import_targets.dart`, `scratch_keeper.dart`, `files_tab_providers.dart`, `media_import_view.dart`, `media_import_review_page.dart`, `species_photo_import_helper.dart`, `files_tab.dart`, `url_tab.dart`, `file_review_pane.dart`, `media_drop_import.dart`)
- Modify: `lib/features/media/data/services/media_import_service.dart`
- Create: `lib/features/dive_centers/presentation/helpers/dive_center_photo_import_helper.dart`
- Test: `test/features/media/data/services/media_import_service_dive_center_test.dart`, `test/features/media/data/services/network_import_targets_test.dart`

**Interfaces:**
- Produces: `final class DiveCenterAttachTarget extends MediaAttachTarget { const DiveCenterAttachTarget(this.diveCenterId); final String diveCenterId; }` with `ownsEveryFile => true`; every switch arm treats it as the equipment target does (no dive matching, rows stamped `diveCenterId`). `MediaImportService.prepareForDiveCenter({required List<AssetInfo> selectedAssets, required String diveCenterId, Set<String> ignoringMediaIds = const {}})` returns `List<PreparedMedia>`. `DiveCenterPhotoImportHelper.holdPhotosInSitting({required BuildContext context, required WidgetRef ref, required EditSession<DiveCenter> session})` opens `showPhotoPicker` with `DiveCenterAttachTarget` and an all-time window, and hands picks to `addMediaToSitting`.

- [ ] **Step 1: Failing tests:** `'prepareForDiveCenter stamps the center and copies nothing'` (prepared row has `diveCenterId`, `diveId` null, same `sourceType`/`platformAssetId` as the asset); `'a URL resolved for a dive center target is inserted on the center'`; `'a file linked for a dive center target is a link'` (row `sourceType` is the local-file link type, nothing under the app documents folder).
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement,** following each `EquipmentAttachTarget` arm. The Files tab's dive-mode test (`ownsEveryFile`) covers the target with no new UI.
- [ ] **Step 4: Run.** Expected: PASS. `flutter analyze` is clean (no missed switch).
- [ ] **Step 5: Commit** `feat(media): link picked files to a dive center`.

### Task 6: The center's media sitting and viewer unlink

**Files:**
- Modify: `lib/features/media/presentation/editing/record_media_sitting.dart` (`SittingMediaWriters.forDiveCenter`), `lib/features/media/presentation/editing/photo_viewer_unlink.dart` (`ViewerUnlinkScope.diveCenter`)
- Modify: `lib/features/dive_centers/presentation/editing/dive_center_card_ids.dart` (`photos`, titled `diveCenters_photos_title`), `dive_center_edit_cards.dart` (an `EditCard` with `isEmpty: (_) => false`), `lib/features/dive_centers/presentation/pages/dive_center_detail_page_editing.dart` (`onSittingStart` calls `holdSittingMedia(session, SittingMediaWriters.forDiveCenter(container.read), cardId: DiveCenterCardId.photos.name)`; `saveSitting` wraps the save in `undoMediaOnFailure` and runs `mediaAfterCommit(session)` steps after it, each logged on failure, as `site_sitting_save.dart` does)
- Test: `test/features/dive_centers/presentation/pages/dive_center_photos_sitting_test.dart`

**Interfaces:**
- Consumes: Task 4's `MediaUnlinkService.unlinkFromDiveCenter`; Task 5's helper.
- Produces: `SittingMediaWriters.forDiveCenter(ProviderRead read)`; `ViewerUnlinkScope.diveCenter`.

- [ ] **Step 1: Failing tests:** `'Save writes the photos a sitting added and unlinks those it removed'`; `'Cancel writes nothing'`; `'a failed save takes back the media write'`; `'the viewer's Unlink on a center photo unlinks it from the center only'`.
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement** as above; `forDiveCenter` relinks nothing (`replace` throws `UnsupportedError`, as the gear one).
- [ ] **Step 4: Run.** Expected: PASS.
- [ ] **Step 5: Commit** `feat(dive-centers): hold center photo changes until Save`.

### Task 7: The Photos card

**Files:**
- Create: `lib/features/dive_centers/presentation/widgets/dive_center_photos_section.dart`
- Modify: `lib/features/dive_centers/presentation/pages/dive_center_detail_page_body.dart` (framed card after Notes, before Documents; shown when the center has photos, or `_showsWhileEmpty(DiveCenterCardId.photos)`; not on the creating page)
- Modify: every `lib/l10n/arb/app_*.arb`: `diveCenters_photos_title` ("Photos"), `diveCenters_photos_titleWithCount`, `diveCenters_photos_add` ("Add photos"), `diveCenters_photos_remove` ("Unlink"), `diveCenters_photos_empty` ("Link photos of the center: the shop, its boats, the team."), `diveCenters_photos_showAll`, `diveCenters_photos_showLess`
- Test: `test/features/dive_centers/presentation/widgets/dive_center_photos_section_test.dart`

**Interfaces:**
- Produces: `DiveCenterPhotosSection({required DiveCenter center, EditSession<DiveCenter>? editing, EditSession<DiveCenter>? shown})`. Structure follows `EquipmentPhotosSection` (selection bar with Unlink, `RecordCardPencil`, Add button only in the open card and when `deviceCapabilitiesProvider.mediaAttach`), with the body drawn as the dive photos card draws it: `JustifiedMediaBlock` of `mediaInSitting(sitting, stored)` newest first, one row with Show all / Show less when more fit than one row, tiles `MediaThumbnailTile` with selection flags, tap opening `openMediaViewer(context, photos, id, unlinkScope: ViewerUnlinkScope.diveCenter)`.

- [ ] **Step 1: Failing widget tests:** `'a closed card shows the stored photos and no Add'`; `'the open card adds held photos and shows them before Save'`; `'Unlink in the open card hides the photo and asks nothing'`; `'one photo and 40 photos both lay out at 360 and 1200 px wide'` (no overflow; Show all present only for 40); `'the card is absent for a center with no photos on a locked page'`.
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement**; `flutter gen-l10n`.
- [ ] **Step 4: Run.** Expected: PASS.
- [ ] **Step 5: Commit** `feat(dive-centers): Photos card for photos of the center`.

### Task 8: Media from dives, generalized over a scope

**Files:**
- Create: `lib/features/media/domain/value_objects/dive_media_scope.dart`
- Modify: `lib/features/media/data/repositories/site_dive_media_repository.dart` (rename file and class to `dive_scoped_media_repository.dart` / `DiveScopedMediaRepository`), `lib/features/media/presentation/providers/site_media_providers.dart` (providers move to `dive_scoped_media_providers.dart`), `lib/features/media/presentation/widgets/site_dive_photos_card.dart` (becomes `dive_photos_card.dart` / `DivePhotosCard`), and their site callers (`site_providers.dart`, `site_detail_page.dart`, `site_media_viewer_page.dart`, `site_media_section.dart`) and tests
- Modify: `lib/features/dive_centers/presentation/pages/dive_center_detail_page_body.dart` (calculated card above `_DivesSection`, only when the count is non-zero and not creating)
- Modify: arb files: `diveCenters_divePhotos_titleWithCount` ("Media from dives ({count})")
- Test: the renamed repository, provider and card tests; `test/features/dive_centers/presentation/pages/dive_center_detail_page_media_test.dart`

**Interfaces:**
- Produces: `final class DiveMediaScope extends Equatable { const DiveMediaScope.site(String id); const DiveMediaScope.diveCenter(String id); final String id; String get diveColumn; }` (`'site_id'` or `'dive_center_id'`, a closed set, so interpolating it into SQL is safe; ids stay bound variables). Repository: `countMediaFromDives(DiveMediaScope)`, `getMediaFromDives(DiveMediaScope)`, `getRecentMediaFromDives(DiveMediaScope, {required int limit})`. Providers: `mediaCountFromDivesProvider`, `flatMediaFromDivesProvider`, `recentMediaFromDivesProvider`, each `.family<_, DiveMediaScope>`; `kDivePhotoStripLimit = 12`. Card: `DivePhotosCard({required DiveMediaScope scope, required int count, String Function(AppLocalizations, int)? title})`; a site scope opens `SiteMediaViewerPage` as today, a center scope opens `MediaViewerPage(mediaList: flat, initialMediaId: id, showGoToDive: true)`.

- [ ] **Step 1: Failing tests:** `'counts and lists media from dives with the center, leaving out documents and signatures'`; `'recent is capped and newest first'`; center page: `'a center with no dives shows neither card'` (Review Focus 4); `'a center whose dives have media shows Media from dives above Dives'`; existing site tests pass with `DiveMediaScope.site`.
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement**; behaviour for the site unchanged. Check `dives.dive_center_id` is indexed; if not, the count still reads one dive index plus `idx_media_dive_taken`, and add no index unasked.
- [ ] **Step 4: Run** the changed test files. Expected: PASS.
- [ ] **Step 5: Commit** `feat(dive-centers): Media from dives card`.

### Task 9: Finish

- [ ] `dart format .`, `flutter analyze` clean, every changed test file passes by path.
- [ ] Grep for readers of `media.equipment_id` / `siteId` that list or group media (`media_library_rows.dart`, `media_library_group_order.dart`, `media_library_groupers.dart`, `media_tag_navigation.dart`, `files_tab_providers.dart`) and give center photos a place where gear photos have one (the center's name as the group). A reader with no place for them treats them as linked, never as unlinked.
- [ ] After screenshots of the dive center page: light and dark, phone and desktop, with no photos, with center photos, and with Media from dives.
