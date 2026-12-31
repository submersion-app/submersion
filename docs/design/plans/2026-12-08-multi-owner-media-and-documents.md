# One Photo or Document, Many Owners: Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans
> (inline, in this session). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Let one photo, video or document belong to any number of dives,
sites, trips, gear items, dive centers (and, for documents, courses,
certifications and buddies) by moving ownership into two link tables.

**Architecture:** Two synced link tables (`media_owner_links`,
`document_owner_links`) become the only source of ownership. The old owner
columns stay in the database under renamed Drift getters (`legacyDiveId`
and so on), always null after v430. Renaming them turns every old use into a
compile error, which drives the refactor. One routine,
`foldLegacyOwnerColumns`, copies any non-null legacy column into a link with
a deterministic id. It is both the v430 rung and an inbound-sync repair for
payloads from older peers.

**Tech Stack:** Flutter, Riverpod, Drift (SQLite), `uuid` v5 ids, ARB l10n
(11 locales).

**Spec:** `docs/design/specs/2026-12-08-multi-owner-media-and-documents-design.md`

## Global Constraints

- Schema v430: `currentSchemaVersion = 430`, append 430 to
  `migrationVersions`, `minimumCompatibleSchemaVersion = 430` with a doc
  paragraph in the style of the existing floor raises.
- Link ids are frozen name strings:
  `'submersion:media-owner:$mediaId:$kind:$ownerId'` and
  `'submersion:document-owner:$documentId:$kind:$ownerId'`, using
  `Uuid().v5(Namespace.url.value, ...)`. `kind` is the owner kind's storage
  name (`dive`, `site`, `trip`, `equipment`, `diveCenter`, `course`,
  `certification`, `buddy`).
- A link that has a tombstone is never re-created by the fold or the sync
  repair. Only an explicit user link re-creates it, and that clears the
  tombstone.
- These stay single-owner, with locked lists: certification-card documents,
  shared-site-library documents, instructor and buddy signatures
  (`file_type = 'instructor_signature'`), and gear check-in photos
  (`observation_id` set).
- A media item never has a dive link and a trip link at the same time.
  Adding a dive link removes its trip links, and a trip link is offered only
  when it has no dive link.
- Every new string goes in all 11 ARB files. No literal colours, spacing or
  type (see `docs/developer/ui-conventions.md`). No em-dashes anywhere.
- Paths are built with `p.join`. Tests restore any global state they replace.
- Local runs cover only the test files written or changed, by path.

## Review Focus

1. **The lake map on 30 sites.** The chip list wraps at phone width (390)
   and on desktop with no overflow, and every chip can be removed. The test
   goes in Task 10.
2. **An older peer re-sends `dive_id` after the link was removed on an
   upgraded device.** The link stays removed. The test goes in Task 2.
3. **Deleting one of the 30 sites.** The map survives on the other 29.
   Deleting the last owner deletes the photo, and its blob only when no
   other row shares the hash. The test goes in Task 6.
4. **The site gallery for an item linked to the site and to a dive there.**
   The item appears once. The trip gallery does the same for an item on two
   of its dives. The test goes in Task 4.
5. **Duplicate import.** When two copies exist, the import links the oldest.
   Importing onto an owner that is already linked is skipped and not counted
   as linked. The test goes in Task 5.

---

### Task 1: Link tables, identity, v430 rung and fold

**Files:**
- Create: `lib/core/database/tables/owner_link_tables.dart`
  (`MediaOwnerLinks`, `DocumentOwnerLinks`)
- Create: `lib/core/database/owner_link_identity.dart`
- Create: `lib/core/database/legacy_owner_columns.dart`
  (`foldLegacyOwnerColumns`)
- Create: `lib/core/database/migrations/helpers/owner_link_migrations.dart`
  (a part file with `_assertOwnerLinkSchema`)
- Modify: `lib/core/database/tables/media_tables.dart` and
  `document_tables.dart`. Rename the owner getters to `legacy*`, keeping the
  SQL and JSON names.
- Modify: `lib/core/database/database.dart` (import and export the tables,
  the `@DriftDatabase` list, version, floor, `migrationVersions`),
  `migrations/app_database_migrations.dart` (part),
  `ladder/rungs_v340_onward.dart` (v430), and
  `before_open_table_backstops.dart` (schema backstop only, never the fold).
- Test: `test/core/database/migrations/owner_links_v430_migration_test.dart`
  and `test/core/database/owner_link_identity_test.dart`

**Interfaces:**
- Produces:
  - `String mediaOwnerLinkId(String mediaId, String kind, String ownerId)`
  - `String documentOwnerLinkId(String documentId, String kind, String ownerId)`
  - `Future<int> foldLegacyOwnerColumns(AppDatabase db)` returns the number
    of links created.
  - Drift tables `db.mediaOwnerLinks` and `db.documentOwnerLinks`, with
    columns `id, mediaId|documentId, diveId, siteId, tripId, equipmentId,
    diveCenterId` (documents also have `courseId, certificationId, buddyId`),
    `createdAt`, `hlc`.
  - Legacy getters on `MediaData`, for example `legacyDiveId`.

Table shape: each owner column is a nullable FK with `ON DELETE CASCADE`,
and the item FK also cascades. Each owner column gets its own index, plus a
unique partial index per owner column on (item, owner) `WHERE owner IS NOT
NULL`. The table class doc says exactly one owner column is set.

Legacy getter shape, for example
`@JsonKey('diveId') TextColumn get legacyDiveId => text().named('dive_id').nullable().references(Dives, #id, onDelete: KeyAction.setNull)();`.
The doc says: "Pre-v430 owner column, always null after v430. Read only by
`foldLegacyOwnerColumns`."

Fold behaviour:
- For each media and document row with a non-null legacy column, insert the
  link with its deterministic id, `INSERT OR IGNORE`.
- Skip any id that has a deletion tombstone. Use the same table and
  `entity_type` that `logDeletion` writes, with entity types
  `'mediaOwnerLinks'` and `'documentOwnerLinks'`.
- Skip an owner id that no longer exists (a dangling FK).
- Stamp each new link pending with `markRecordPending`.
- Null every legacy column on the item without touching the item's `hlc`
  or `updated_at`.
- Guard on table and column existence, because fixtures build partial
  schemas.
- The v430 rung drops `idx_media_asset_dive_unique` and
  `idx_media_asset_site_unique`, then runs `_assertOwnerLinkSchema`, then
  runs the fold.

- [ ] **Step 1: Write failing tests.**
  - `owner_link_identity_test`: `mediaOwnerLinkId('m1','dive','d1')` is
    stable across calls, differs from `('m1','site','d1')`, and equals a
    pinned literal uuid. Write the literal on the first run.
  - `owner_links_v430_migration_test`, using the existing migration-test
    harness (copy the setup of the newest `*_migration_test.dart` under
    `test/core/database/migrations/`):
    - **`v430 moves each media owner column into one link`**: a v429 row
      with `dive_id = 'd1'` and `site_id = 's1'` produces two links with
      ids `mediaOwnerLinkId('m1','dive','d1')` and
      `('m1','site','s1')`, and `dive_id` and `site_id` are null afterwards.
    - **`v430 moves a document owner column into one link`**
    - **`v430 skips a link whose id has a tombstone`**
    - **`v430 skips an owner that no longer exists`**
    - **`v430 drops the per-owner asset unique indexes`**
    - **`a fresh v430 database has both link tables and no fold work`**
- [ ] **Step 2: Run** `flutter test test/core/database/owner_link_identity_test.dart test/core/database/migrations/owner_links_v430_migration_test.dart`.
  Expected: FAIL (the symbols are missing).
- [ ] **Step 3: Implement** the tables, identity, fold, rung and backstop.
  Then run `dart run build_runner build --delete-conflicting-outputs` in
  the background (never `--build-filter`).
- [ ] **Step 4: Run** the two tests. Expected: PASS. `flutter analyze` will
  now list every old owner use; leave those for Tasks 3 to 9.
- [ ] **Step 5: Commit** the explicit paths:
  `feat(media): owner link tables and the v430 move of owner columns`

### Task 2: Sync both link tables, and fold older peers' rows

**Files:**
- Modify: `lib/core/data/repositories/sync_repository.dart`
  (`'mediaOwnerLinks'` → `media_owner_links`, `'documentOwnerLinks'` →
  `document_owner_links`)
- Modify: `lib/core/services/sync/sync_service.dart`
  - apply order: after media, documents and every owner table
  - the conflict-card map is `false` for both
  - `parentRefs` for both list `mediaId`/`documentId` as non-nullable and
    each owner column as nullable
  - drop the five owner entries from `parentRefs['media']` and the eight
    from `parentRefs['documents']`
  - `_repairLegacyPeerRows` calls `foldLegacyOwnerColumns(db)` and, when it
    returns more than 0, notifies `media`, `documents` and both link tables
- Modify: `lib/core/services/sync/sync_data_serializer.dart`, at every point
  `mediaEquipment` appears (payload field, table lists, export, apply via
  `_reconcileJunctionIds` and DoNothing)
- Modify: `lib/core/database/change_log/change_log_policy.dart`
  - both tables are `tracked`
  - both are parented to `media.media_id` and `documents.document_id`
  - remove the `'media' → dives.dive_id` parent
- Modify: `lib/features/divers/data/repositories/diver_delete_steps.dart`
  (link rows pointing at the diver's dives, sites, trips, gear, centers,
  courses, certifications and buddies, tombstoned)
- Modify: `lib/features/change_log/presentation/change_log_labels.dart`
- Test:
  - Create `test/core/services/sync/legacy_owner_columns_sync_test.dart`,
    modelled on `legacy_dive_water_temp_sync_test.dart`, covering both
    `debugApplyPayload` and `debugApplyBaseFile`.
  - Extend `test/core/services/sync/sync_parent_refs_completeness_test.dart`
    (or the test that pins the table list) if it fails.

**Interfaces:**
- Consumes: Task 1's `foldLegacyOwnerColumns` and the Drift tables.

- [ ] **Step 1: Write failing tests** in `legacy_owner_columns_sync_test`:
  - **`a v429 peer's media row with diveId becomes a dive link`**: the
    payload JSON has `"diveId": "d1"`. After apply, the link exists and the
    legacy column is null.
  - **`a link removed here stays removed when an older peer re-sends the
    column`**: tombstone `mediaOwnerLinkId('m1','dive','d1')`, apply a
    payload with `"diveId": "d1"`, and no link exists afterwards.
  - **`a v429 peer's document row with siteId becomes a site link`**
  - **`media owner links round-trip through a payload`**: export, then
    apply to a fresh database, and the links are equal.
- [ ] **Step 2: Run** the new test file. Expected: FAIL.
- [ ] **Step 3: Implement** the registrations and the repair call.
- [ ] **Step 4: Run** the new test file plus
  `sync_parent_refs_completeness_test.dart`. Expected: PASS.
- [ ] **Step 5: Commit:** `feat(sync): sync owner links and fold older peers' owner columns`

### Task 3: Media domain owners and the link repository

**Files:**
- Create: `lib/features/media/domain/value_objects/media_owners.dart`
- Create: `lib/features/media/data/repositories/media_owner_link_repository.dart`
- Create: `lib/features/media/presentation/providers/media_owner_providers.dart`
- Modify: `lib/features/media/domain/entities/media_item.dart`. Replace the
  five fields with `final MediaOwners owners` (default `MediaOwners.none`),
  plus read-only getters `diveId`, `siteId`, `tripId`, `equipmentId` and
  `diveCenterId`, each returning the first link of that kind. Update
  `copyWith(owners:)` and props, and drop the five copyWith params.
- Modify: `lib/features/media/domain/entities/media_scrubber_entry.dart` the
  same way.
- Modify: `lib/features/media/data/repositories/media_row_mapper.dart`.
  `mediaItemFromRow(row, {MediaOwners owners = MediaOwners.none})`. Every
  list read loads owners with one `ownersOfMany` query per page, never one
  query per row.
- Test:
  - `test/features/media/domain/value_objects/media_owners_test.dart`
  - `test/features/media/data/repositories/media_owner_link_repository_test.dart`

**Interfaces:**
- Produces:
  - `enum MediaOwnerKind { dive, site, trip, equipment, diveCenter }`, with
    `String get storage` and `String get column` (`dive_id` and so on).
  - `class MediaOwnerRef { final MediaOwnerKind kind; final String id; }`
    (Equatable).
  - `class MediaOwners`, immutable and ordered by link `created_at`:
    - `static const none`
    - `List<MediaOwnerRef> refs`
    - `Iterable<String> idsOf(MediaOwnerKind)`, `String? firstOf(MediaOwnerKind)`
    - `bool has(MediaOwnerRef)`, `bool get isEmpty`, `int get length`
    - `MediaOwners adding(MediaOwnerRef)`: adding a dive drops trip refs
    - `MediaOwners removing(MediaOwnerRef)`
  - `MediaOwnerLinkRepository(AppDatabase db)`:
    - `Future<MediaOwners> ownersOf(String mediaId)`
    - `Future<Map<String, MediaOwners>> ownersOfMany(Iterable<String> mediaIds)`
    - `Future<bool> link(String mediaId, MediaOwnerRef owner)`: false when
      already linked. Clears the tombstone, marks pending, and removes trip
      links when `owner` is a dive.
    - `Future<bool> unlink(String mediaId, MediaOwnerRef owner)`: tombstones
      with `logDeletion`.
    - `Future<void> unlinkAllOf(MediaOwnerRef owner)`: used by owner
      deletes, tombstoned.
    - `static String ownedBySql(MediaOwnerKind kind, {String alias = 'media'})`
      returns `EXISTS (SELECT 1 FROM media_owner_links l WHERE l.media_id = <alias>.id AND l.<column> = ?)`.
    - `static String hasAnyOwnerSql({String alias = 'media'})`.
  - `mediaOwnersProvider` (family on media id, autoDispose, watching the
    link table).
- Linking a locked item (a signature, or a check-in photo) throws
  `StateError`.

- [ ] **Step 1: Write failing tests:**
  - **`adding a dive drops trip refs`**
  - **`refs keep link order`**
  - **`link is idempotent and reports false the second time`**
  - **`unlink writes a tombstone that the fold respects`**
  - **`relinking clears the tombstone`**
  - **`ownersOfMany reads 500 items in one query`** (count statements
    through the test database's executor log, or assert on a single
    `customSelect` via a spy)
  - **`linking a signature throws`**
- [ ] **Step 2: Run** both test files. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run.** Expected: PASS.
- [ ] **Step 5: Commit:** `feat(media): owners on a media item and the owner link repository`

### Task 4: Media reads through the link table

**Files (each owner filter becomes `MediaOwnerLinkRepository.ownedBySql` or a
join, and every list hydrates owners):**
- `media_repository.dart`:
  - `getMediaForDive`, `getMediaForSiteVisibleTo`,
    `getMediaCountForSiteVisibleTo`, `getMediaForEquipment`,
    `getMediaCountForEquipment`, `getRecentMedia`, `getMediaCountForDive`
  - `getGpsFromDiveMedia`, `getBestPhotoGpsForDives`
  - the `getGalleryLinksFor*` and `getLinkedLocalPathsFor*` keys (Unplaced
    means `NOT hasAnyOwnerSql`)
  - `_ownerAlreadyLinks`
- `dive_center_media_repository.dart`, `media_library_repository.dart`
  (`_diverScope`, `_attachedToFacet`, `_baseWhere`, the joins),
  `media_library_rows.dart`, `media_library_group_order.dart`,
  `media_library_scrubber_index.dart`, `media_library_tile_markers.dart`
- `media_species_repository.dart`, `media_people_repository.dart`,
  `media_gear_repository.dart`, `media_color_adjustment_repository.dart`,
  `cover_photo_repository.dart`, `outing_cover_repository.dart`,
  `site_dive_media_repository.dart`
- `trips/.../trip_media_repository.dart`,
  `equipment/.../gear_photo_repository.dart`,
  `dive_log/.../card_photo_repository.dart`,
  `dive_repository_impl.dart` (photo GPS EXISTS)
- `species_id/.../dive_media_batch_repository.dart`,
  `media_identification_repository.dart`,
  `marine_life/.../species_gallery_repository.dart`,
  `species_facts_repository.dart`
- `data_quality/.../diver_data_sql.dart`,
  `documents/.../equipment_file_converter.dart` (the media join)
- `core/data/visibility/visibility_filter.dart`. `tripMediaVisibleSql`
  becomes: visible when the item has at least one link the diver can see.
  A dive link counts when the dive is the diver's and its trip is not
  hidden; a trip link counts when the trip is visible; a site, gear or
  center link counts when that record is visible to the diver.
- `core/database/performance_indexes.dart`: `idx_media_dive_taken` moves to
  the link table plus `media.taken_at`. Drop the old one in v430 (add it to
  Task 1's rung if found here).
- Test: extend the existing test file of each repository touched, adding
  one multi-owner case per read, plus Review Focus 4.

Rules:
- An item linked to two owners in one merged view appears once:
  `SELECT DISTINCT` or an `id IN (...)` subquery, never a join that
  multiplies rows.
- `media_library_groupers.dart` and `media_library_group_order.dart` group
  by the first owner by precedence dive > trip > site > equipment > center,
  as today.

- [ ] **Step 1: Write failing tests** in the existing repository test files:
  - **`getMediaForSiteVisibleTo lists an item linked to this and another site`**
  - **`getMediaForDive lists a photo linked to two dives on both`**
  - **`site gallery shows an item linked to the site and a dive there once`**
    (`site_dive_media_repository_test.dart`, Review Focus 4)
  - **`trip media lists an item on two of its dives once`**
  - **`library diver scope shows an item when any link is visible`**
  - **`library hides an item whose only link is a hidden trip`**
- [ ] **Step 2: Run** those files. Expected: FAIL (or a compile error until
  Task 3's getters are used).
- [ ] **Step 3: Implement** the read changes.
- [ ] **Step 4: Run** the touched test files only. Expected: PASS.
- [ ] **Step 5: Commit:** `feat(media): read photos and videos through their owner links`

### Task 5: Media writes, and a duplicate import links the existing item

**Files:**
- `media_repository.dart`: `createMedia(MediaItem item)` inserts the row
  and its `owners` in one transaction; `updateMedia` never touches links.
- `media_import_service.dart`, `network_fetch_pipeline.dart` and
  `network_import_targets.dart` (the request carries one `MediaOwnerRef`),
  `files_tab_providers.dart`, `local_file_link_service.dart`,
  `document_import_service.dart` (media documents), `lightroom_scan_service.dart`,
  `scratch_keeper.dart`, `media_hold.dart`, `subscription_poller.dart`,
  `manifest_duplicate_merger.dart`, `picker_copy_relinker.dart`,
  `trip_media_scanner.dart`, `equipment_clone_service.dart`,
  `import_wizard/.../import_photo_linker.dart`, `universal_adapter.dart`
- Create: `lib/features/media/data/services/existing_media_matcher.dart`
- Modify: the import result types and the snackbar helpers that report
  imports. Add the count `linkedExisting`. New ARB key
  `media_import_linkedExisting` ("Already in your library: linked" for one,
  plural form "{count} already in your library: linked").
- Test:
  - `test/features/media/data/services/existing_media_matcher_test.dart`
  - extend `media_import_service_test.dart` and the files-tab and
    network-import tests

**Interfaces:**
- Produces:
  - `ExistingMediaMatcher(AppDatabase db)`
  - `Future<MediaItem?> match({String? platformAssetId, String? cloudAssetId, String? localPath, String? bookmarkRef, String? url, required String? diverId})`
    returns the oldest live row (by `created_at`) with the same identity,
    across all owners. Signatures and check-in photos never match.
- Every import path calls the matcher first.
  - **Match not yet linked to the target:** call `link` and count it as
    linked.
  - **Match already linked to the target:** skip, as the per-owner dedupe
    does today, and don't count it.
  - **No match:** `createMedia` with `MediaOwners([target])`.

- [ ] **Step 1: Write failing tests:**
  - **`matcher returns the oldest of two copies`** (Review Focus 5)
  - **`importing a gallery photo already on site A onto site B links it`**:
    one media row, two links, result `linkedExisting == 1`
  - **`importing onto an owner already linked skips without counting`**
  - **`a URL import matching an existing row links it`**
  - **`a desktop file with the same bookmark links it`**
  - **`createMedia writes the row and its owners together`**
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** the touched test files. Expected: PASS.
- [ ] **Step 5: Commit:** `feat(media): import onto any owner links an item already in the library`

### Task 6: Liveness, unlink, deletion, cascades, restore and merges (media)

**Files:**
- `media_repository.dart`:
  - `isLinkedToLogbook(item) => !item.owners.isEmpty`
  - `getSweepableOrphanIds` uses `NOT hasAnyOwnerSql`
  - the dive, site and equipment deletion partitions; a survivor is one
    with another link or `retainInLibrary`
  - the `unlinkMediaFromDeleted*` family becomes `unlinkAllOf`
  - the unlink partitions
  - `_reassign` and `reassignMediaToDiveIfStillOn`: a move replaces every
    dive link and trip link with the target dive
  - `_unlinkColumns`, and `linkMediaTo*` delegate to the link repository
- `dive_center_media_repository.dart`, `media_parent_cascade.dart`
  (`mediaRowLivesOn` and `planMediaCascade` read links;
  `unlinkMediaFromDeletedParents` deletes and tombstones links),
  `media_trip_links.dart`, `media_row_restore.dart` (restore re-links
  through owners; `readMediaSiteIds` and `relinkMediaToSites` work on
  links)
- `trips/.../trip_media_cascade.dart` (`countTripOnlyMedia`),
  `side_trip_links.dart`
- `site_repository_impl.dart` (delete, merge snapshot, undo, re-point to
  the survivor; a re-point that would duplicate a link drops it)
- `dive_merge_snapshot.dart`, `dive_merge_service.dart`,
  `dive_consolidation_service.dart`, `dive_timeline_rezero.dart`,
  `equipment_item_fold.dart`, `dive_repository_impl.dart`,
  `equipment_repository_impl.dart`, `dive_center_repository.dart`,
  `trip_repository.dart`
- `divers/.../diver_repository.dart` (`_dyingMediaParents`,
  `clearDyingTripLinks`)
- `media_unlink_service.dart`. An unlink removes one link. When it was the
  last link and the item is not retained, it deletes the item as today.
- Test: extend `media_repository_partition_test.dart` (or whichever file
  holds the partition tests), `media_parent_cascade_test.dart`,
  `media_unlink_service_test.dart`, `media_row_restore_test.dart`, and the
  site merge and dive merge tests.

- [ ] **Step 1: Write failing tests:**
  - **`deleting one of 30 sites keeps the map on the other 29`**
    (Review Focus 3)
  - **`deleting the last site deletes the photo and keeps a blob another row shares`**
  - **`unlinking from one dive keeps the photo on the other dive`**
  - **`unlinking the last link deletes the photo`**
  - **`move to dive replaces both dive links and the trip link`**
  - **`merging site B into A re-points B's links without duplicating A's`**
  - **`undo of a site delete restores its links`**
  - **`the orphan sweep never takes an item that has a link`**
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** the touched test files. Expected: PASS.
- [ ] **Step 5: Commit:** `feat(media): unlink and delete one owner at a time`

### Task 7: Remaining media consumers

Fix every analyzer error left on the media side using these rules. Use the
context id when the screen already knows its dive, site or trip (`widget.diveId`
and so on). Otherwise use `item.owners`.

**Files:**
- `dive_media_enricher.dart` and `media_enrichment` writes: a photo gets
  depth and time on each linked dive whose window holds its timestamp.
  `manual_elapsed_seconds` stays one value.
- `species_tagging_service.dart`, `species_review_repository.dart`,
  `species_review_rules.dart`: the sighting goes to the dive taken on (the
  linked dive whose window holds `takenAt`), else the first dive link.
- `signature_storage_service.dart`: signatures write and read one dive link.
- `media_health_reporter.dart`, `media_health_report.dart`,
  `photo_record_reader.dart`, `photo_edit_save_service.dart` (the
  owner-unchanged guards compare `owners`), `color_correction_policy.dart`
- `held_media_export.dart`, `held_media_releaser.dart`,
  `conflict_reference.dart`, and the `sync_service.dart` held-delete guard:
  "center-only" and "trip row" read links.
- Agent access:
  - `media_document.dart` gains `owners: [{kind, id}]`, and `dive_id` stays
    as the first dive link.
  - `dive_records.dart` `mediaScope`, `site_records.dart`, `gear_records.dart`
  - `media_writes.dart`: `dive_id` adds a link, and clearing it removes the
    first dive link.
  - `dive_writes.dart`, `site_writes.dart`, `equipment_writes.dart`,
    `center_writes.dart`
- Presentation:
  - `media_library_groupers.dart`, `media_scrubber_labels.dart`,
    `media_scrubber_details.dart`
  - `photo_viewer_unlink.dart`: the unlink scopes come from the context
    owner.
  - `photo_viewer_editing.dart`, `record_media_sitting.dart`,
    `media_move_to_dive.dart`
  - the `media_viewer_*` files, `media_info_file_section.dart`,
    `media_gear_sheet.dart`, `media_species_sheet.dart`,
    `media_tagged_species_section.dart`, `people_tag_viewer_mixin.dart`
    (`_photoOwner` is the first visible dive link, else the active diver)
  - `color_adjust_panel.dart`, `apply_to_dive_action.dart`,
    `overlay_sources.dart`, `video_color_track_provider.dart`,
    `photo_edit_fields.dart`, `gear_photo_link_sheet.dart`,
    `dive_center_photos_section.dart`, the `trip_photos_sitting.dart` and
    `trip_scan_actions.dart` trip helpers, `trip_gallery_groups.dart`,
    `recorded_nearby_providers.dart`, `carry_on_providers.dart`,
    `species_review_row.dart`, `species_photos_sitting.dart`,
    `conditional_panels.dart`, `photo_marker_overlay.dart`
- Test: extend the existing tests of the enricher, species tagging and
  media writes (agent), plus each widget test that fails to compile.

- [ ] **Step 1: Write failing tests:**
  - **`a photo linked to two dives is enriched only on the dive whose window holds it`**
  - **`tagging a species on a photo linked to two dives logs the sighting on the dive it was taken on`**
  - **`tagging a photo taken outside both dives logs it on the first dive link`**
  - **`agent media read lists every owner`**
  - **`agent media write with dive_id adds a link`**
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement**, then run `flutter analyze` until it is clean
  for `lib/features/media`, `lib/core`, and each feature listed.
- [ ] **Step 4: Run** the touched test files. Expected: PASS.
- [ ] **Step 5: Commit:** `feat(media): every reader of a photo's owner reads its links`

### Task 8: Document owners through the link table

**Files:**
- `lib/features/documents/domain/entities/document.dart`. `Document.owners`
  is a `List<DocumentOwner>` (empty means Personal). `owner` becomes a getter
  for the first link, or Personal. Add `copyWith(owners:)` and props.
- Create: `lib/features/documents/data/repositories/document_owner_link_repository.dart`
  with `ownersOf`, `ownersOfMany`, `link`, `unlink`, `unlinkAllOf`,
  `static ownedBySql(DocumentOwnerKind)` and `static hasAnyOwnerSql()`,
  shaped as in Task 3.
- `document_row_mapper.dart`. Delete `ownerOfRow`. `documentCompanion` no
  longer writes owners. Keep `kDocumentOwnerColumns` as the kind → link
  column map.
- `document_repository.dart`:
  - `getForOwner` uses `ownedBySql`; Personal is `NOT hasAnyOwnerSql`.
  - `_entries` builds one owner label per link (a `GROUP_CONCAT` subquery
    for the list label, or a list loaded with `ownersOfMany`).
  - `save(doc, pages)` writes `owners` as links in the same transaction.
  - `deleteForOwner(s)` removes that owner's links. It deletes and
    tombstones only the documents left with no link that were owned before
    (today's outcome for singly owned documents).
  - `reassignOwner`, `restoreOwners`, `_ownersOf`, `_setOwners` and
    `captureForOwners` work on links.
  - `setOwner(kind, ids, ownerId)` becomes
    `linkOwner(DocumentOwner owner, Iterable<String> documentIds)` plus
    `unlinkOwner(...)`, never clearing other links.
  - `setDiveOwner` and `cardImagesFor` follow.
- `record_document_links_sitting.dart`: held attach and detach call
  `linkOwner` and `unlinkOwner`.
- `document_edit_fields.dart`: `documentOwnerField` becomes
  `documentOwnersField`. `documentOwnerLocked` stays and adds shared
  documents and certification cards.
- `document_new_sitting.dart`, `document_edit_routes.dart`: the prefilled
  owner becomes the first link.
- `equipment_file_converter.dart`, `clearance_supersession.dart`,
  `document_manifest.dart` (the "Filed under" column joins the owners with
  "; "), `document_export_flow.dart` (the record folder is the first owner;
  Personal when there is none), `documents_page.dart` (group by the first
  owner kind; the Personal filter is "no links"), `document_library_card.dart`,
  `document_detail_page.dart`, `global_search_rows.dart`,
  `document_query_entity.dart` (owner-name search and fk relations through
  links)
- Shared library: `library_document_bridge.dart` (`apply` writes one site
  link and removes others; `mayAdopt` reads the link),
  `library_document_stamper.dart`, `site_detacher.dart`,
  `library_restore_documents.dart`. The wire format and signatures are
  unchanged.
- Agent access: `document_writes.dart` (`owner_kind`/`owner_id` create the
  first link), `write_reach.dart` (`countDocuments` via links),
  `logbook_documents.dart` (adds `owners`), and each
  `deletedDocumentOwners` override.
- Owner deletes, merges and undo: `dive_repository_impl.dart`,
  `site_repository_impl.dart`, `trip_repository.dart`,
  `equipment_repository_impl.dart`, `course_repository.dart`,
  `certification_repository.dart`, `dive_center_repository.dart`,
  `buddy_repository.dart`, `buddy_merge_repository.dart`,
  `buddy_merge_snapshot.dart`, `buddy_conversion_repository.dart`,
  `dive_merge_snapshot.dart`, `dive_merge_service.dart`,
  `dive_consolidation_service.dart`, `dive_bulk_delete_service.dart`,
  `quality_repair_executor.dart`, `equipment_item_fold.dart`
- Test: extend `document_repository_test.dart` and the records-links
  sitting test, plus the merge and undo tests that fail to compile.

- [ ] **Step 1: Write failing tests:**
  - **`a document filed under two gear items lists on both`**
  - **`attaching from a second record's card keeps the first link`**
  - **`deleting one owner keeps a document that has another link`**
  - **`deleting the only owner deletes the document as today`**
  - **`a document with no links is Personal`**
  - **`a shared library document cannot take a second owner`**
  - **`undo of a buddy merge restores document links`**
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement**, then run `flutter analyze` until it is clean.
- [ ] **Step 4: Run** the touched test files. Expected: PASS.
- [ ] **Step 5: Commit:** `feat(documents): file one document under many records`

### Task 9: A duplicate document links the existing one

**Files:**
- Create: `lib/features/documents/data/services/existing_document_matcher.dart`
- Modify: the new-document page's page-add path (`document_page_add.dart`
  and `document_detail_page_creating.dart`) and `DocumentEditSaveService.create`
- New ARB key: `documents_linkedExisting` ("Already in your library: linked")
- Test: `test/features/documents/data/services/existing_document_matcher_test.dart`
  and extend the new-document page test.

**Interfaces:**
- `Future<Document?> matchPages(List<Uint8List> pageBytes, {required String diverId})`
  returns the oldest of the diver's own (not shared) documents whose pages
  are byte-identical, in order. It compares a SHA-256 of each page with
  `crypto`, computed on read. Nothing is stored.

Behaviour: when a new document is created from a record (an owner is
prefilled or fixed), its first added page is checked. On a match, the
existing document is linked to that record (inside the open sitting when
the owner is fixed), the new-document page closes, and the snackbar shows
`documents_linkedExisting`.

- [ ] **Step 1: Write failing tests:**
  - **`identical pages match the oldest document`**
  - **`a different page order does not match`**
  - **`a shared library document never matches`**
  - **`adding an already-filed PDF from a gear card links it and closes the page`**
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run.** Expected: PASS.
- [ ] **Step 5: Commit:** `feat(documents): adding a document already in the library links it`

### Task 10: "Attached to" chips on photos and documents

**Files:**
- Create: `lib/shared/widgets/owner_chips/owner_chip_list.dart`. It is
  l10n-free and takes strings:
  - `OwnerChipList({required List<OwnerChipData> chips, required String addLabel, VoidCallback? onAdd, bool locked = false})`
  - `OwnerChipData({required IconData icon, required String label, VoidCallback? onTap, VoidCallback? onRemove, required String removeTooltip})`
  - Chips wrap (`Wrap`); styling comes from the theme and the spacing
    tokens.
- Create: `lib/features/media/presentation/widgets/media_info_attached_section.dart`.
  It is a card titled "Attached to" (`media_info_attachedTo`), placed in
  `media_info_panel.dart` above Tags. It shows:
  - one chip per link, with the owner icon and label from the documents
    owner-label provider, mapped from `MediaOwnerKind`
  - tap opens the owner route
  - remove calls `MediaOwnerLinkRepository.unlink`; on the last link it
    shows `viewer_unlink_confirm.dart`, then runs the existing unlink
    service
  - Add opens the picker limited to dive, site, trip (only when there is no
    dive link), gear and center, excluding current owners
  - locked items show the list without Add or remove
  - chips list only owners the viewer can see: an owner whose label
    provider answers null for the active diver is left out, and so is a
    hidden trip
  - the picker offers only the active diver's records, as the documents
    picker does today
- Modify: `document_owner_picker_sheet.dart`. Generalize it to
  `showDocumentOwnerPicker(context, {Set<DocumentOwnerKind> kinds = <all but personal>, Set<DocumentOwner> exclude = const {}})`.
- Modify: `document_owner_field.dart`. It becomes `DocumentOwnersField`: an
  `OwnerChipList` for the edit card, with Personal as a single non-removable
  chip when the list is empty.
- Modify: `document_details_panel.dart`. The "Filed under" row lists every
  owner; each owner is tappable.
- ARB (all 11 locales): `media_info_attachedTo`, `media_info_attachedTo_add`,
  `media_info_attachedTo_remove` ("Remove from {owner}"),
  `documents_owners_add`.
- Test:
  - `test/shared/widgets/owner_chips/owner_chip_list_test.dart`
  - `test/features/media/presentation/widgets/media_info_attached_section_test.dart`
  - extend `document_owner_field_test.dart`, `document_details_panel_test.dart`
    and `document_owner_picker_sheet_test.dart`

- [ ] **Step 1: Write failing tests:**
  - **`30 owners wrap without overflow at 390 and 1280 wide`**
    (Review Focus 1)
  - **`removing a chip unlinks only that owner`**
  - **`removing the last chip on a photo asks first`**
  - **`a signature shows its dive without Add or remove`**
  - **`Add excludes owners already linked`**
  - **`Add offers no trip when the photo has a dive link`**
  - **`Filed under lists both gear items and each opens its record`**
  - **`a certification card shows its certification locked`**
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement**, then `flutter gen-l10n` (or the project's l10n
  build) and check the generated l10n is current.
- [ ] **Step 4: Run** the touched test files. Expected: PASS.
- [ ] **Step 5: Commit:** `feat(media): attach a photo or document to more records from its Attached to list`

### Task 11: Wrap-up checks and screenshots

- [ ] Run `dart format .` and `flutter analyze` (both clean). Run every test
  file this PR wrote or changed, by path, never a folder.
- [ ] Take the "after" shots with the throwaway golden kept in the
  scratchpad (`tmp5272_shots_test.dart`). Copy it into
  `test/features/media/presentation/widgets/` and add these cases:
  - the photo on 30 sites at 390 and 900 wide
  - the document filed under two gear items
  - dark mode for the chip list

  Run it with `--update-goldens`, copy the PNGs to the scratchpad, then
  delete the test, `tmp5272_goldens/` and `failures/` before committing.
- [ ] Commit any formatting fixes: `chore: format`.
