# Photos on a Trip Itself Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline in this session. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Let a photo or video belong to a trip directly (no dive), reach it through the trip Scan and an Add photos action, and show it everywhere the trip's photos show.

**Architecture:** A nullable `media.trip_id` (schema v416) is the photo's home, beside `dive_id`, `site_id` and `equipment_id`. Every "is this row linked" check learns the new column; trip deletion joins the shared media cascade (`planMediaCascade`); the trip reads add `trip_id` rows; the gallery becomes an ordered list of dive groups and trip-day groups.

**Tech Stack:** Flutter, Drift (SQLite), Riverpod, the app's HLC sync.

**Spec:** `docs/design/specs/2026-12-05-trip-photos-design.md`

## Global Constraints

- Schema rung **v416** (412 is claimed by open PR #5326; main is at 415). The floor (`minimumCompatibleSchemaVersion`, 411) does not move.
- Tables live in `lib/core/database/tables/`, rung helpers in `lib/core/database/migrations/helpers/`, the ladder entry in `ladder/rungs_v340_onward.dart`; `database.dart` gets only the version constant and the `migrationVersions` entry.
- A row with `trip_id` set has `dive_id` null. Writers enforce it.
- Trip rows are not diver-scoped (spec decision 5). Dive rows keep their existing diver filter.
- Never copy a photo into app storage; never touch an original file.
- `trip_repository.dart` (825 lines) and `media_repository.dart` (3535) are already over 800 lines: new logic goes in new files, with only call sites added to them. `media_item.dart` must stay under 800.
- UI values come from `docs/developer/ui-conventions.md` APIs (Spacing, Radii, theme colours), never literals.
- New l10n keys go in `app_en.arb` and, per the repo's l10n process, every locale; run `flutter gen-l10n`.
- Paths in tests via `p.join`, temp space via `Directory.systemTemp`.
- Local runs: only the test files written or changed, by path. Never a folder.
- No em-dashes anywhere (code, comments, copy, commits).

## Review Focus

1. **An older build next to a new one (mixed-version sync):** a trip row synced to a peer below v416 must not be swept and its delete must not come back. Task 2 pins it.
2. **A trip with no dives but trip photos:** the card, gallery and Overview must show them; today an empty dive list returns empty everywhere. Tasks 4 and 5 pin it.
3. **Deleting a side trip with its own photos:** they must move to the parent, not die. Task 3 pins it.
4. **A trip photo also carrying a site (GPS-placed):** deleting the trip keeps the row (site link), deleting the site keeps it (trip link). Task 3 pins it.
5. **A second Scan after the dive was logged:** a trip row inside a dive's window is offered as a move and not as a duplicate add. Task 7 pins it.

Spec deviation, decided here: the domain never has a null `takenAt` (the mapper falls back to `createdAt`, `media_row_mapper.dart` `_defaultTakenAt`), so the spec's "Undated" group cannot occur. A trip row with no capture time files under its `createdAt` day, the app's existing convention.

---

### Task 1: The `trip_id` column, entity field and mapper

**Files:**
- Modify: `lib/core/database/tables/media_tables.dart` (add `tripId` after `equipmentId`, inside the coverage-ignore block)
- Modify: `lib/core/database/migrations/helpers/media_migrations.dart` (add `_assertMediaTripIdColumn`)
- Modify: `lib/core/database/migrations/ladder/rungs_v340_onward.dart` (v416 rung)
- Modify: `lib/core/database/migrations/before_open_child_columns.dart` (v416 backstop; `before_open.dart` is at the 800-line guard)
- Modify: `lib/core/database/performance_indexes.dart` (`idx_media_trip_id`)
- Modify: `lib/core/database/database.dart` (`currentSchemaVersion = 416`, `416` in `migrationVersions` with a comment)
- Modify: `lib/features/media/domain/entities/media_item.dart` (`tripId` field, constructor, `copyWith` with the `_undefined` sentinel, `props`)
- Modify: `lib/features/media/data/repositories/media_row_mapper.dart` (`mediaItemFromRow`, `galleryLinkColumns`, `galleryLinkFromRow`)
- Modify: `lib/features/media/data/repositories/media_repository.dart` (`createMedia` and `updateMedia` companions write `tripId: Value(item.tripId)`)
- Test: `test/core/database/migration_v416_media_trip_id_test.dart`
- Test: `test/features/media/data/repositories/media_row_mapper_trip_test.dart`

**Interfaces:**
- Produces: `MediaItem.tripId` (`String?`); `MediaItem.copyWith(tripId: ...)`; Drift `MediaData.tripId`, `$MediaTable.tripId`; `MediaCompanion(tripId: ...)`.

- [ ] **Step 1: Write the migration test** modelled on `migration_v415_map_overlays_test.dart`: a `media` table without `trip_id` at `PRAGMA user_version = 415`, opened by `AppDatabase`.
  - `'v416 is in the ladder and keeps the floor'`: `migrationVersions` contains 416, `minimumCompatibleSchemaVersion` is not 416.
  - `'upgrading from v415 adds a null trip_id'`: `SELECT trip_id FROM media` returns null for the seeded row.
  - `'the index exists'`: `SELECT name FROM sqlite_master WHERE name = 'idx_media_trip_id'` has one row.
  - `'a database already carrying the column keeps its values'`.
- [ ] **Step 2: Run it, expect FAIL** (`flutter test test/core/database/migration_v416_media_trip_id_test.dart`).
- [ ] **Step 3: Implement.** Column: `TextColumn get tripId => text().nullable().references(Trips, #id, onDelete: KeyAction.setNull)();` (import `trip_tables.dart`). Helper `_assertMediaTripIdColumn()` mirrors `_assertMediaEquipmentIdColumn` (self-guards on `PRAGMA table_info('media')`, plain `ALTER TABLE media ADD COLUMN trip_id TEXT`, then the index). Rung comment: "v416 (issue #1746): media.trip_id, a photo's home on a trip. Nullable, no backfill; re-asserted in beforeOpen. The floor does not move." Run `dart run build_runner build --delete-conflicting-outputs` in the background (never `--build-filter`).
- [ ] **Step 4: Write the mapper test**: a `MediaData` with `tripId: 't1'` maps to `MediaItem.tripId == 't1'`; `createMedia` of an item with `tripId` reads back with it; `copyWith(tripId: null)` clears it.
- [ ] **Step 5: Run both tests, expect PASS.** Run `flutter analyze`.
- [ ] **Step 6: Commit** `feat(media): store a photo's trip on the media row`.

### Task 2: A trip link counts as a link (sweep, held media, sync)

**Files:**
- Modify: `lib/features/media/data/repositories/media_repository.dart` (orphan sweep clause near line 1895, `isLinkedToLogbook`, and any other `dive_id IS NULL AND site_id IS NULL AND equipment_id IS NULL` clause; grep for them)
- Modify: `lib/features/media/data/repositories/media_library_rows.dart` (the unlinked/gear-only predicates)
- Modify: `lib/features/media/data/repositories/media_gear_repository.dart:41` (gear-only rows exclude trip rows)
- Modify: `lib/core/services/sync/held_media_export.dart`
- Modify: `lib/core/services/sync/held_media_releaser.dart`
- Modify: `lib/core/services/sync/sync_service.dart` (the `isDeliberateHeldMediaDelete` call site, if its signature changes)
- Modify: `lib/core/services/nearby/nearby_sync_protocol.dart:493`
- Modify: `lib/core/services/sync/conflict_reference.dart` (`'tripId': 'trip'`, using the entity name the map already uses for trips)
- Test: `test/core/services/sync/held_media_export_trip_test.dart`
- Test: `test/features/media/data/repositories/media_orphan_sweep_trip_test.dart`

**Interfaces:**
- Produces: `const int heldTripMediaSchemaVersion = 416;` in `held_media_export.dart`. `bool isHeldTripMediaRow(Map<String, dynamic> row)` (true when `row['tripId'] != null`). `holdUnplacedKeptMedia` (the existing reader, whatever its name) also holds trip rows when the peer is below 416; `isDeliberateHeldMediaDelete(String? hlc, Map<String, int> writerSchemas, {bool tripRow = false})` compares against 416 for a trip row.

- [ ] **Step 1: Write the failing tests.**
  - `'the orphan sweep never takes a trip row'`: a row with only `trip_id` set and `retain_in_library = 0` is absent from `getSweepableOrphanIds()`.
  - `'a trip row is held from a peer below v416'`: the export's held ids include the trip row when the peer schema is 415, and exclude it at 416.
  - `'a kept row is still held from a peer below v401'` (regression).
  - `'a delete of a trip row from a v415 writer is not deliberate'` and `'from a v416 writer it is'`.
  - `'the releaser counts a trip as a place'`.
- [ ] **Step 2: Run, expect FAIL.**
- [ ] **Step 3: Implement** by adding `trip_id IS NULL` / `m.tripId.isNull()` / `row['tripId'] == null` beside every `equipment_id` check that means "has no place", and the second threshold beside `heldMediaSchemaVersion`. Read each call site of `heldMediaSchemaVersion` and pass the row kind through.
- [ ] **Step 4: Run, expect PASS.** `flutter analyze`.
- [ ] **Step 5: Commit** `feat(sync): hold trip photos from builds that would sweep them`.

### Task 3: Deleting a trip, a side trip, a diver

**Files:**
- Modify: `lib/features/media/data/repositories/media_parent_cascade.dart` (`DyingMediaParents.tripIds`, `MediaSurvivor.tripId`, `mediaRowLivesOn`, `planMediaCascade` reach + `linked`, `unlinkMediaFromDeletedParents` gains `trip_id = NULLIF(trip_id, ?)`)
- Create: `lib/features/trips/data/repositories/trip_media_cascade.dart`
- Modify: `lib/features/trips/data/repositories/trip_repository.dart` (`TripRepository` takes optional `MediaRepository`/`MediaDeletionCoordinator` like `SiteRepository`; `_deleteTripInner` plans inside the transaction after `detachSideTripsForDelete`, applies after commit)
- Modify: `lib/features/trips/data/repositories/side_trip_links.dart` (a dying side trip's media move to the parent with stamps)
- Modify: `lib/features/divers/data/repositories/diver_repository.dart` (`_dyingMediaParents` adds the diver's trips)
- Modify: `lib/features/media/data/repositories/media_repository.dart` (`partitionMediaForDiveDeletion`, `partitionMediaForSiteDeletion`, `partitionMediaForEquipmentDeletion` keep a row with `tripId != null`)
- Modify: `test/architecture/agent_write_coverage_exempt.dart` (register `trip_media_cascade.dart` writes as deletion cleanup, like `unlinkMediaFromDeletedParents`)
- Test: `test/features/trips/data/repositories/trip_media_cascade_test.dart`
- Test: `test/features/media/data/repositories/media_parent_cascade_trip_test.dart`

**Interfaces:**
- Produces: `Future<MediaCascadePlan> planTripMediaCascade(AppDatabase db, List<String> tripIds)`; `Future<void> applyTripMediaCascade({required AppDatabase db, required SyncRepository sync, required MediaDeletionCoordinator coordinator, required MediaCascadePlan plan})` (unlink survivors, `recheckDoomed`, delete doomed in `mediaCascadeIdChunk` batches with `keepIf: mediaRowLivesOn`; failures logged, not rethrown, as `DiverRepository._applyMediaCascade` does). `Future<int> countTripOnlyMedia(AppDatabase db, String tripId)` for the delete confirmation (Task 10): the rows the plan would doom.

- [ ] **Step 1: Write the failing tests.**
  - `'deleting a trip deletes its trip-only photos'`: row with only `trip_id`; after `deleteTrip`, the row is gone and a blob-delete intent was queued (fake coordinator records the ids).
  - `'a trip photo with a site survives with trip_id cleared and a pending mark'`.
  - `'a kept trip photo survives'` (`retain_in_library = 1`).
  - `'deleting a side trip moves its photos to the parent'`: row on side trip C (parent P); delete C; row has `trip_id = P`, marked pending, not deleted.
  - `'deleting a trip and its side trip together deletes both trips photos'`.
  - `'deleting a site keeps a photo still on a trip'`, likewise for dive and gear partitions.
  - `'deleting a diver takes their trips photos'`.
  - `'countTripOnlyMedia counts only rows the delete would remove'`.
- [ ] **Step 2: Run, expect FAIL.**
- [ ] **Step 3: Implement.** In `detachSideTripsForDelete`, for a side trip whose parent survives, `UPDATE media SET trip_id = ?parent, updated_at = ? WHERE trip_id = ?side` then `markRecordPending('media', id)` per row, in the same loop as the dives.
- [ ] **Step 4: Run, expect PASS.** `flutter analyze`.
- [ ] **Step 5: Commit** `feat(trips): a trip's photos go with it, a side trip's move to its parent`.

### Task 4: Trip reads include the trip's own rows

**Files:**
- Modify: `lib/features/trips/domain/entities/trip_media_preview.dart`
- Modify: `lib/features/trips/data/repositories/trip_media_repository.dart`
- Modify: `lib/features/trips/presentation/providers/trip_media_providers.dart`
- Test: `test/features/trips/data/repositories/trip_media_repository_trip_rows_test.dart`
- Test: `test/features/trips/domain/entities/trip_media_preview_test.dart` (extend if it exists)

**Interfaces:**
- Produces: `TripMediaPreview.byDay` (`Map<DateTime, DiveMediaPreview>`, trip-own rows keyed by `DateTime.utc(y, m, d)` of the wall-clock `takenAt`); `mediaCount` and `earliest` include `byDay`. `TripMediaRepository.getMediaForTrip` returns dive rows and trip rows together (a trip row has `diveId == null`, `tripId != null`). `getPreview` ranks trip rows `PARTITION BY date(taken_at / 1000, 'unixepoch')`.
- Trip-row scope SQL: `m.dive_id IS NULL AND ${tripDivesScopeSql('m', '?1')}`; the `diverId` clause applies to dive rows only.

- [ ] **Step 1: Write the failing tests.**
  - `'getMediaForTrip returns trip rows and dive rows in time order'`.
  - `'a side trips own rows show in the parent'`.
  - `'trip rows are returned whatever diverId is passed'` (decision 5).
  - `'getPreview caps trip rows per day at tripMediaPreviewLimit and counts all'`.
  - `'a trip with no dives still previews its trip rows'`: `tripMediaPreviewProvider` and `mediaForTripProvider` no longer return empty on `diveIds.isEmpty` (provider test with a fake repository).
- [ ] **Step 2: Run, expect FAIL.**
- [ ] **Step 3: Implement.** Keep the window-function shape: ids and ranking columns only, full rows joined back.
- [ ] **Step 4: Run, expect PASS** plus the existing `trip_media_repository` and `trip_photo_section` tests by path.
- [ ] **Step 5: Commit** `feat(trips): trip reads include photos on the trip itself`.

### Task 5: Gallery woven by time

**Files:**
- Create: `lib/features/trips/domain/entities/trip_gallery_group.dart`
- Create: `lib/features/trips/domain/services/trip_gallery_groups.dart`
- Create: `lib/features/trips/presentation/widgets/trip_gallery_day_header.dart`
- Modify: `lib/features/trips/presentation/providers/trip_media_providers.dart` (`mediaForTripProvider` returns `List<TripGalleryGroup>`; `flatMediaListForTripProvider` flattens it)
- Modify: `lib/features/trips/presentation/widgets/trip_gallery_justified_view.dart` (header cell per group kind; collapse keyed by group key)
- Modify: `lib/features/trips/presentation/pages/trip_gallery_page.dart` (type change)
- Modify: every other reader of `mediaForTripProvider` (grep; the scan dedupe reads the repository, not this)
- Test: `test/features/trips/domain/services/trip_gallery_groups_test.dart`
- Test: `test/features/trips/presentation/pages/trip_gallery_page_test.dart` (update to the new type, add a woven case)

**Interfaces:**
- Produces:
  ```dart
  sealed class TripGalleryGroup { List<MediaItem> get items; String get key; }
  final class DiveGalleryGroup extends TripGalleryGroup { final Dive dive; ... } // key 'dive:<id>'
  final class TripDayGalleryGroup extends TripGalleryGroup { final DateTime day; ... } // key 'day:<yyyy-mm-dd>:<n>'
  List<TripGalleryGroup> buildTripGalleryGroups({required List<Dive> dives, required List<MediaItem> items});
  ```
- Rule: dive rows group under their dive; trip rows sorted by `compareMediaChronologically` split into runs, a run ending where a dive's `effectiveEntryTime` falls between two consecutive trip rows; each run is a `TripDayGalleryGroup` for its first item's day, and a run crossing midnight splits at the day. Groups order by their first item's time, a dive group by its `effectiveEntryTime`. Dives with no media get no group.

- [ ] **Step 1: Write the failing tests.**
  - `'trip rows between two dives form one group between them'`.
  - `'breakfast before dive 1 and dinner after dive 2 on one day are two groups'`.
  - `'a run crossing midnight splits into two day groups'`.
  - `'a trip with only trip rows is all day groups'`.
  - `'an empty trip is no groups'`.
  - Page: `'shows a day header for trip photos between dive headers'` (finds `Sun, Apr 12`-style text from the existing date formatter and the dive headers in order).
- [ ] **Step 2: Run, expect FAIL.**
- [ ] **Step 3: Implement.** The day header reads like the dive header (`TripGalleryDiveHeader`), titled with the localised full date and a photo count, using the same extent so `headerExtents` stays one value.
- [ ] **Step 4: Run, expect PASS.**
- [ ] **Step 5: Commit** `feat(trips): weave the trip's own photos between its dives in the gallery`.

### Task 6: Overview day cards

**Files:**
- Modify: `lib/features/trips/domain/services/trip_story_builder.dart` (`buildTripStory(..., Map<DateTime, DiveMediaPreview> tripMediaByDay = const {})`, merged into each day's media and counts)
- Modify: `lib/features/trips/presentation/providers/trip_story_providers.dart` and `lib/features/trips/presentation/pages/trip_detail_page_creating.dart` (pass `preview.byDay`)
- Test: `test/features/trips/domain/services/trip_story_builder_test.dart` (add cases)

- [ ] **Step 1: Failing tests:** `'a day with only trip photos shows them'`; `'a days trip and dive photos merge in time order and counts add'`.
- [ ] **Step 2: Run, expect FAIL.** **Step 3: Implement.** **Step 4: Run, expect PASS.**
- [ ] **Step 5: Commit** `feat(trips): Overview day cards show the day's trip photos`.

### Task 7: The Scan keeps off-dive photos and offers moves

**Files:**
- Modify: `lib/features/media/data/services/trip_media_scanner.dart` (`scanGalleryForTrip` accepts an empty `dives`; `ScanResult.movable`, trip rows now inside a dive's window)
- Modify: `lib/features/media/presentation/widgets/scan_results_dialog.dart` (off-dive group with checkbox; movable group per dive; warning removed)
- Modify: `lib/features/trips/presentation/helpers/trip_scan_actions.dart` (`chooseTripPhotos` returns `TripPhotoChoice?`; no "add dives first" stop)
- Modify: `lib/features/media/data/services/media_import_service.dart` (`prepareForTrip`)
- Modify: `lib/features/media/presentation/editing/record_media_sitting.dart` (`SittingMedia.movedToDive`, `SittingMediaWriters.moveToDive`, `moveMediaToDiveInSitting`, commit step and shown copy, mirroring `categories`; `forTrip` gets `moveToDive` and an `unlinkFrom` that clears `trip_id`)
- Modify: `lib/features/trips/presentation/helpers/trip_scan_in_sitting.dart` (hold trip rows and moves)
- Modify: `lib/features/trips/presentation/editing/trip_photos_sitting.dart` (held trip rows count as the trip's)
- Modify: `lib/features/media/data/repositories/media_repository.dart` call site only: `moveTripMediaToDive` lives in a new `lib/features/media/data/repositories/media_trip_links.dart`
- Modify: `test/architecture/agent_write_coverage_*.dart` as the guard requires for `moveTripMediaToDive` and `unlinkFromTrip`
- Test: `test/features/media/data/services/trip_media_scanner_trip_rows_test.dart`
- Test: `test/features/media/presentation/widgets/scan_results_dialog_test.dart` (create or extend)
- Test: `test/features/trips/presentation/helpers/trip_scan_in_sitting_test.dart` (extend)
- Test: `test/features/media/data/repositories/media_trip_links_test.dart`

**Interfaces:**
- Produces:
  - `class TripPhotoChoice { final Map<Dive, List<AssetInfo>> toDives; final List<AssetInfo> toTrip; final Map<String, Dive> moves; }` (moves: trip media id to dive).
  - `ScanResult.movable` (`Map<Dive, List<MediaItem>>`, default empty).
  - `ScanDialogResult.tripPhotos` (`List<AssetInfo>`), `ScanDialogResult.moves` (`Map<String, Dive>`).
  - `Future<List<PreparedMedia>> MediaImportService.prepareForTrip({required List<AssetInfo> selectedAssets, required String tripId, Set<String> ignoringMediaIds = const {}})`: rows with `tripId` set, `diveId` null; dedupe against the trip's whole media (`TripMediaRepository.getMediaForTrip`, dive rows included).
  - `Future<void> moveTripMediaToDive(AppDatabase db, SyncRepository sync, Map<String, String> diveByMediaId)` (sets `dive_id`, clears `trip_id`, stamps, marks pending; only rows whose `trip_id` is still set) and `Future<void> unlinkFromTrip(List<String> ids)` on `MediaUnlinkService` (clears `trip_id`; a row with no other link is deleted as the other unlinks do).
- Off-dive group checkbox default: ticked when the trip has dives, unticked when it has none (designer's call). Movable groups ticked.

- [ ] **Step 1: Failing tests.**
  - Scanner: `'a trip with no dives puts every photo in unmatched'`; `'a stored trip row inside a dives window is movable, not new'`; `'a stored trip row outside every window is filtered as linked'`.
  - Dialog: `'off-dive photos are a ticked group and the warning is gone'`; `'with no dives the off-dive group starts unticked'`; `'confirming returns tripPhotos and moves'`; `'the link button counts dive, trip and moved photos'`.
  - Sitting: `'scan holds trip rows with tripId and no diveId'`; `'a held move shows the photo on its dive until Save and writes at Save'`.
  - Repository: `'moveTripMediaToDive sets the dive, clears the trip, marks pending'`; `'a row whose trip was cleared meanwhile is left alone'`.
- [ ] **Step 2: Run, expect FAIL.** **Step 3: Implement.** **Step 4: Run, expect PASS.**
- [ ] **Step 5: Commit** `feat(trips): the Scan keeps off-dive photos on the trip and moves stranded ones to their dive`.

### Task 8: Add photos and desktop drop

**Files:**
- Modify: `lib/features/media/domain/value_objects/media_attach_target.dart` (`final class TripAttachTarget extends MediaAttachTarget { final String tripId; }`, `ownsEveryFile` true)
- Modify: every exhaustive switch the analyzer flags (`files_tab_providers.dart`, `files_tab_staging.dart`, `files_tab.dart`, `file_review_pane.dart`, `url_tab.dart`, `keep_sheet.dart`, `network_import_targets.dart`, `scratch_keeper.dart`, `media_import_view.dart`, `media_import_review_page.dart`, `media_drop_import.dart`, `species_photo_import_helper.dart`): a trip target writes rows with `tripId`, like a site target writes `siteId`
- Create: `lib/features/trips/presentation/helpers/trip_media_import_helper.dart` (`TripMediaImportHelper.importPhotosForTrip`, mirroring `SiteMediaImportHelper`, hold-only: the trip page always edits in a sitting)
- Modify: `lib/features/trips/presentation/widgets/trip_photo_section.dart` (`onAddPressed` icon `Icons.add_photo_alternate_outlined` before Scan; the empty state gains an Add photos button beside Scan)
- Modify: `lib/features/trips/presentation/widgets/trip_photos_tab.dart` (wire `onAddPressed` through `run(...)`, which unlocks like Scan does)
- Modify: `lib/features/trips/presentation/pages/trip_gallery_page.dart` (Add photos action beside Scan while a sitting is open)
- Modify: `lib/features/media/presentation/helpers/media_drop_destination.dart` (a trip detail on screen is a destination, `TripAttachTarget`)
- Test: `test/features/media/domain/value_objects/media_attach_target_test.dart` (extend)
- Test: `test/features/trips/presentation/helpers/trip_media_import_helper_test.dart`
- Test: `test/features/trips/presentation/widgets/trip_photo_section_test.dart` (extend)
- Test: `test/features/media/presentation/helpers/media_drop_destination_test.dart` (extend)

**Interfaces:**
- Consumes: `prepareForTrip` (Task 7).
- Produces: `TripPhotoSection.onAddPressed` (`VoidCallback?`); `Future<bool> TripMediaImportHelper.importPhotosForTrip({required BuildContext context, required WidgetRef ref, required String tripId, required MediaHoldSink onHold, List<String>? initialFilePaths})`; `TripMediaImportHelper.holdSelectedAssets(...)` (the testable half).

Designer's call: Add photos behaves like Scan does today: always visible, a tap on a locked trip unlocks it first (`TripCardSlotsScope.unlockAt`). The spec said "only while unlocked"; this matches the shipped Scan instead.

- [ ] **Step 1: Failing tests:** `'TripAttachTarget owns every file'`; `'holdSelectedAssets holds rows for the trip and skips photos already on it'`; `'the Photos card shows Add photos and calls it'`; `'an empty trip offers Add photos'`; `'a trip page on screen is the drop destination'`; Files tab: `'a trip target writes tripId rows'`.
- [ ] **Step 2: Run, expect FAIL.** **Step 3: Implement.** **Step 4: Run, expect PASS.**
- [ ] **Step 5: Commit** `feat(trips): add photos to a trip from the picker or by dropping them`.

### Task 9: Media library knows trips

**Files:**
- Modify: `lib/features/media/domain/entities/media_library_filter.dart` (`MediaAttachmentKind { dive, trip, site, equipment, unlinked }`; check the smart-album parser tolerates an unknown name, adding a skip if it throws)
- Modify: `lib/features/media/data/repositories/media_library_repository.dart` (`_attachedToFacet`: `trip => noDive & m.tripId.isNotNull()`, site/equipment/unlinked gain `& m.tripId.isNull()`; `filter.tripId` matches dive rows on the trip and `m.trip_id` rows; `_diverScope` keeps trip rows diver-global)
- Modify: `lib/features/media/data/repositories/media_library_group_order.dart` (trip rank between dive and site)
- Modify: `lib/features/media/presentation/widgets/media_library_groupers.dart` (`TripGroupHeader({required String tripId, String? tripName})`, `_GroupKind.trip`)
- Modify: `lib/features/media/presentation/widgets/media_library_grouped_list.dart` (header spec, icon `Icons.luggage_outlined` or the trips feature's icon)
- Modify: `lib/features/media/presentation/helpers/media_attachment_labels.dart` (`media_library_filter_attachedTrip`)
- Modify: wherever the site header's name is read for a row (follow `siteName` to its join) to read the trip name the same way
- Test: `test/features/media/data/repositories/media_library_repository_trip_test.dart`
- Test: `test/features/media/presentation/widgets/media_library_groupers_test.dart` (extend)
- Test: `test/features/media/presentation/widgets/media_library_filter_labels_test.dart` (extend)

- [ ] **Step 1: Failing tests:** `'Attached to Trip returns trip rows only'`; `'Not linked no longer returns trip rows'`; `'the trip filter returns the trips own rows'`; `'By dive groups trip rows under the trip name'`; `'a smart album naming an unknown kind loads'`.
- [ ] **Step 2: Run, expect FAIL.** **Step 3: Implement.** **Step 4: Run, expect PASS.**
- [ ] **Step 5: Commit** `feat(media): a Trip filter and trip groups in the Media library`.

### Task 10: Delete confirmation, viewer unlink, agent document

**Files:**
- Modify: `lib/features/trips/presentation/pages/trip_detail_page_menu.dart` (and `trip_list_content.dart` if it confirms deletes too): when `countTripOnlyMedia > 0`, the confirmation adds `trips_delete_photosNote(count)`
- Modify: `lib/features/media/presentation/editing/photo_viewer_unlink.dart` (a trip photo's Unlink clears `trip_id` through `unlinkFromTrip`)
- Modify: `lib/features/agent_access/data/documents/media_document.dart` (`tripId`, read-only)
- Test: the existing tests for each file, extended: `'delete confirmation names the trip photo count'`, `'no note when the trip has no photos of its own'`, `'unlinking a trip photo clears its trip'`, `'the media document carries tripId'`

- [ ] **Steps 1-5** as above; commit `feat(trips): say how many photos go with a deleted trip`.

### Task 11: Copy, format, after screenshots

- [ ] **Step 1:** New keys (English, then every locale per `docs/developer/` l10n process): `trips_photos_tooltip_add`, `trips_photos_empty_addButton`, `media_scanResults_offDiveGroup(count)`, `media_scanResults_offDiveSubtitle`, `media_scanResults_moveGroup(count)`, `trips_gallery_dayGroup(count)` if the header needs it, `media_library_filter_attachedTrip`, `trips_delete_photosNote(count)`. Remove `media_scanResults_unmatchedWarning` from every locale if nothing reads it. `flutter gen-l10n`.
- [ ] **Step 2:** `dart format .`, `flutter analyze`, the test files changed in this plan by path.
- [ ] **Step 3:** After screenshots with the throwaway golden harness (`test/_pr_shots/`, uncommitted): Photos card (with trip photos, and the empty state), gallery woven (desktop and phone), Scan dialog with the off-dive and move groups, Media library Attached to chips, delete confirmation; light and dark.
- [ ] **Step 4:** Delete `test/_pr_shots/` before pushing.
