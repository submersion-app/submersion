# Cover photos for sites, dives and trips Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans
> to implement this plan task-by-task, inline in one session. Steps use
> checkbox (`- [ ]`) syntax for tracking.

**Goal:** A diver chooses one photo as the cover of a site, a dive or a trip;
it shows as a band in the header card and behind the detailed list card.

**Architecture:** A nullable `cover_media_id` column on `dive_sites`, `dives`
and `trips` (the `equipment.cover_media_id` pattern). One
`CoverPhotoRepository` owns the qualifying rule, the writes, the batched list
reads and clearing on unlink. Each page's editing sitting holds a cover
`EditField`; its save service writes it through the repository. A shared
`CoverBand` widget draws the band on all three pages.

**Tech Stack:** Flutter, Riverpod, Drift (SQLite), the record editing
framework (`EditField`, `EditSession`, `writeRecordSitting`).

**Spec:** `docs/design/specs/2026-12-06-cover-photos-design.md`

## Global Constraints

- Only a chosen cover: never a fallback photo. No cover means every page and
  card renders exactly as before.
- Photos only (`MediaType.photo`); never a video or document.
- Detailed list layout only; compact, dense and table rows unchanged.
- A cover changes only inside an unlocked sitting and is saved with Save.
- Library sites (`sharedLibraryId != null`): device-only cover, never marked
  pending, never in `SiteDocument`.
- Schema rung **421** (418 and 420 are claimed by open PRs, 419 is on main).
  Re-check against open PRs before the first push.
  As built: main took 420 and 421 before the first push and open work
  claimed 422, so the rung shipped as **423**, its test as
  `test/core/database/migration_v423_cover_media_test.dart`. Wherever this
  plan says 421 for the cover columns, read 423. The ARBs number 12, not 11.
- No em-dash characters anywhere; UI copy from `l10n` in all 11 ARBs;
  colours, spacing and radii from `docs/developer/ui-conventions.md`.
- Run only the test files written or changed, by path (never a folder).

## Review Focus

1. **Cover photo unlinked inside the same sitting that set it:** Save must
   not throw. The held cover clears when its photo is unlinked (Task 6).
2. **Dive moved to another site or trip:** the old site's/trip's cover reads
   as none, with no write (Task 3 test `cover follows the dive's current
   site and trip`).
3. **15,000 dives:** list covers come from one query per entity kind, never
   per row (Task 5 test asserts a single repository call per refresh).
4. **Inbound library document on a library site keeps the device's cover**
   (Task 12).
5. **Very long names and portrait/panorama photos in the band:** one line,
   ellipsised, `BoxFit.cover` (Task 7 widget test at 320 px width).

---

### Task 1: Schema columns and rung 421

**Files:**
- Modify: `lib/core/database/tables/site_tables.dart` (`DiveSites`),
  `lib/core/database/tables/dive_tables.dart` (`Dives`),
  `lib/core/database/tables/trip_tables.dart` (`Trips`):
  `TextColumn get coverMediaId => text().nullable()();` with a doc comment
  naming #2023 and "no FK; a reader treats an id that fails the rule as none".
- Create: `lib/core/database/migrations/helpers/cover_photo_migrations.dart`
  (a `part of` file), plus its `part` line in
  `lib/core/database/migrations/app_database_migrations.dart`.
- Modify: `lib/core/database/migrations/ladder/rungs_v340_onward.dart`,
  `lib/core/database/migrations/before_open_child_columns.dart`,
  `lib/core/database/database.dart` (`currentSchemaVersion = 421`, add `421`
  to `migrationVersions` with a comment).
- Test: `test/core/database/migration_v421_cover_media_test.dart`

**Interfaces:**
- Produces: column `cover_media_id` on the three tables; Drift field
  `coverMediaId` on `DiveSite`/`Dive`/`Trip` data classes and companions.

- [ ] **Step 1: Write the failing test** modelled on
  `migration_v417_media_dive_center_test.dart`: `v421 is in the ladder and
  keeps the floor` (`migrationVersions` contains 421,
  `minimumCompatibleSchemaVersion` is not 421); `upgrading from v420 adds
  cover_media_id to dive_sites, dives and trips` (in-memory DB at
  `user_version = 420` with minimal tables, one row each, column present and
  null); `a database already carrying the columns keeps its values`.
- [ ] **Step 2: Run** `flutter test test/core/database/migration_v421_cover_media_test.dart`; expect FAIL.
- [ ] **Step 3: Implement** `Future<void> _assertCoverMediaColumns()` in the
  new part file: for each of the three tables, `PRAGMA table_info`, return
  for a missing table, `ALTER TABLE <t> ADD COLUMN cover_media_id TEXT` when
  absent. Call it from the rung (`if (from < 421)`, then `reportProgress`)
  and from `before_open_child_columns.dart` with a v421 comment.
- [ ] **Step 4:** Run `dart run build_runner build --delete-conflicting-outputs`
  (unfiltered, never `--build-filter`), then
  `dart run tool/generate_sql_column_notes.dart`.
- [ ] **Step 5: Run** the test; expect PASS. Run `flutter analyze`.
- [ ] **Step 6: Commit** `feat(media): cover_media_id columns on sites, dives and trips (v421)`.

### Task 2: Entities, mappers and the dives census

**Files:**
- Modify: `lib/features/dive_sites/domain/entities/dive_site.dart`,
  `lib/features/dive_log/domain/entities/dive.dart`,
  `lib/features/trips/domain/entities/trip.dart`: field
  `final String? coverMediaId;`, constructor, `copyWith`, `props`.
- Modify: each entity's row mappers (site repository, both mappers in
  `dive_repository_impl.dart`, trip repository) to read `row.coverMediaId`.
  General update paths (`updateSite`, `updateDive`, `updateTrip`) keep
  writing explicit companions WITHOUT the column; `createDive`/`createSite`/
  `createTrip` leave it null.
- Modify census lists the tests enforce (walk the dives column checklist):
  `dive_consolidation_field_fill.dart` (`consolidationUnfilledColumns`:
  the target keeps its own cover), `dive_mirror_fields.dart`
  (`kUnmirroredDiveFields`), human/measured lists, the hand-built `Dive(...)`
  in `dive_consolidation_field_fill_test.dart`, UDDF plumbing (left out of
  UDDF: a Submersion-only soft link; add it to whatever exclusion list the
  UDDF coverage test reads), services copying a dive row with
  `toCompanion(false)` (split: the new dive gets `coverMediaId: Value(null)`;
  uncombine likewise).
- Test: existing entity tests plus
  `test/features/dive_log/domain/entities/dive_cover_media_test.dart`.

**Interfaces:**
- Produces: `DiveSite.coverMediaId`, `Dive.coverMediaId`, `Trip.coverMediaId`
  (`String?`), round-tripped by `getSiteById`, `getDiveById`, `getTripById`.

- [ ] **Step 1: Write failing tests**: `copyWith keeps and replaces
  coverMediaId` for each entity; `getDiveById reads cover_media_id` (row
  written with a raw `UPDATE`); `updateDive does not touch cover_media_id`
  (set column raw, `updateDive(dive.copyWith(notes: 'x'))`, column unchanged);
  same pair for site and trip; `splitting a dive leaves the new dive without
  a cover`.
- [ ] **Step 2: Run** those files; expect FAIL.
- [ ] **Step 3: Implement** fields and mappers as listed.
- [ ] **Step 4: Run** the new tests plus `dive_consolidation_field_fill_test.dart`,
  the mirror/human field census tests, the UDDF coverage test and
  `agent_write_coverage_test` by path; fix each census they name.
- [ ] **Step 5: Commit** `feat(media): coverMediaId on DiveSite, Dive and Trip`.

### Task 3: CoverPhotoRepository (rule, writes, batch reads)

**Files:**
- Create: `lib/features/media/domain/cover_owner.dart`
- Create: `lib/features/media/data/repositories/cover_photo_repository.dart`
- Test: `test/features/media/data/repositories/cover_photo_repository_test.dart`

**Interfaces:**
- Produces:
  - `enum CoverOwner { site, dive, trip }` with `String get table`
    (`dive_sites`, `dives`, `trips`) and `String get syncEntityType`
    (the entity type string each table already uses with
    `markRecordPending`; read it from that table's repository).
  - `class CoverPhotoRepository` with an injectable `AppDatabase`/
    `SyncRepository` like `GearPhotoRepository`:
    - `Future<MediaItem?> coverFor(CoverOwner owner, String ownerId, String? mediaId)`:
      null for a null id or one failing the rule.
    - `Future<List<MediaItem>> candidates(CoverOwner owner, String ownerId)`:
      every photo passing the rule, newest `takenAt` first.
    - `Future<void> setCover(CoverOwner owner, String ownerId, String? mediaId)`:
      `ArgumentError` for a failing id, `StateError` for a missing row,
      writes the column and `updated_at`, `markRecordPending` unless the
      owner is a site with `shared_library_id` set, then
      `SyncEventBus.notifyLocalChange()`.
    - `Future<Map<String, String>> validCovers(CoverOwner owner)`: ownerId
      to mediaId for every row whose cover passes the rule, in ONE SQL query
      per call.
    - `Future<void> clearCoversNaming(Iterable<String> mediaIds)`: every
      site, dive and trip whose cover is one of them gets `setCover(.., null)`
      (chunked with `seriesIdChunks`).
    - `Stream<void> watchChanges()`: ticks on `media`, `dives`,
      `dive_sites`, `trips` table updates.
- The rule (SQL and Dart must agree; `validCovers` and `coverFor` share one
  `WHERE` fragment per owner):
  - site: `m.file_type = 'photo' AND (m.site_id = :id OR m.dive_id IN
    (SELECT id FROM dives WHERE site_id = :id))`
  - dive: `m.file_type = 'photo' AND m.dive_id = :id`
  - trip: `m.file_type = 'photo' AND m.dive_id IN (SELECT id FROM dives WHERE
    trip_id = :id)`
  (Confirm the photo discriminator column and value against
  `media_tables.dart` and `MediaType` before writing the SQL.)

- [ ] **Step 1: Write failing tests** (in-memory DB, seeded rows):
  `site cover may be an attached photo or a photo of a dive at the site`;
  `dive cover must be the dive's own photo`; `trip cover must be a photo of
  one of its dives`; `a video or document never qualifies`;
  `setCover refuses a photo that fails the rule`; `setCover on a missing row
  throws StateError and marks nothing`; `setCover marks the record pending`;
  `setCover on a library site does not mark it pending`;
  `cover follows the dive's current site and trip` (move the dive, old
  site/trip `coverFor` is null, column still holds the id);
  `validCovers returns only covers that pass the rule`;
  `clearCoversNaming clears every owner naming the photo`;
  `candidates lists qualifying photos newest first`.
- [ ] **Step 2: Run**; expect FAIL.
- [ ] **Step 3: Implement** as specified.
- [ ] **Step 4: Run**; expect PASS. Run `agent_write_coverage_test` by path;
  register the new writer as that test requires (agent docs field
  `cover_media_id` for sites, dives, trips, like `gear_documents.dart`).
- [ ] **Step 5: Commit** `feat(media): cover photo repository for sites, dives and trips`.

### Task 4: Clear covers when their photo leaves

**Files:**
- Modify: `lib/features/media/data/services/media_unlink_service.dart`:
  inject `CoverPhotoRepository? covers`; call
  `covers.clearCoversNaming(mediaIds)` in `unlinkFromDive`, `unlinkFromSite`,
  `unlinkFromLibrary`, `unlinkEverywhere` and `_unlinkFromEquipment` (where
  rows may be deleted), next to the gear call.
- Test: `test/features/media/data/media_unlink_cover_test.dart`

- [ ] **Step 1: Failing tests**: `unlinking a dive's cover photo clears the
  dive cover`; `unlinking a site attachment that is the site cover clears
  it`; `library unlink clears site, dive and trip covers naming the photo`;
  `unlinking another photo leaves the cover`.
- [ ] **Step 2: Run**; FAIL. **Step 3: Implement.** **Step 4: Run**; PASS,
  plus `test/features/media/data/media_unlink_history_test.dart`.
- [ ] **Step 5: Commit** `feat(media): clear covers when their photo is unlinked`.

### Task 5: Providers

**Files:**
- Create: `lib/features/media/presentation/providers/cover_photo_providers.dart`
- Test: `test/features/media/presentation/providers/cover_photo_providers_test.dart`

**Interfaces:**
- Produces:
  - `coverPhotoRepositoryProvider` (`Provider<CoverPhotoRepository>`).
  - `typedef CoverRef = ({CoverOwner owner, String ownerId, String? mediaId});`
  - `coverMediaProvider` (`FutureProvider.family<MediaItem?, CoverRef>`),
    invalidated by `watchChanges()`.
  - `coverCandidatesProvider` (`FutureProvider.family<List<MediaItem>,
    ({CoverOwner owner, String ownerId})>`).
  - `coverPhotosByOwnerProvider` (`FutureProvider.family<Map<String,
    CardPhoto>, CoverOwner>`): one `validCovers` call, mapped to
    `CardPhoto(mediaId: id, focusBoxes: const [])`, invalidated by
    `watchChanges()`.
  - `coverCardPhotoProvider` (`Provider.family<CardPhoto?, ({CoverOwner
    owner, String ownerId})>`): selects one entry from
    `coverPhotosByOwnerProvider`, so a refresh that leaves it unchanged does
    not rebuild the card (the `cardPhotoForDiveProvider` pattern).

- [ ] **Step 1: Failing tests**: `coverPhotosByOwnerProvider reads all covers
  in one call` (fake repository counting calls; 3 owners watched via
  `coverCardPhotoProvider`, 1 call); `coverCardPhotoProvider is null for an
  owner with no cover`; `coverMediaProvider resolves a qualifying id`.
  Mark repository calls inside closures with `// no-tick: <reason>` where
  `provider_change_tick_test` requires it.
- [ ] **Step 2-4:** Run FAIL, implement, run PASS (plus
  `provider_change_tick_test` by path).
- [ ] **Step 5: Commit** `feat(media): cover photo providers`.

### Task 6: Edit fields and save services

**Files:**
- Modify: `lib/features/dive_sites/presentation/editing/site_plain_fields.dart`
  (`siteCoverField`, cardId `siteHeaderCardId`),
  `lib/features/dive_log/presentation/widgets/dive_detail/editing/dive_header_fields.dart`
  (`diveCoverField`, cardId `diveHeaderCardId`),
  `lib/features/trips/presentation/editing/trip_edit_fields.dart`
  (`tripCoverField`, cardId `_header`). Each:
  `EditField<X, String?>(id: 'cover', read: (e) => e.coverMediaId, write: (e, v) => e.copyWith(coverMediaId: v))`
  (use the file's existing copy helper where `copyWith` cannot null a field).
- Modify: `site_edit_save_service.dart`, `dive_edit_save_service.dart`,
  `trip_edit_save_service.dart`: inside the existing `alsoWrite` (wrap the
  caller's one as `gear_item_edit_save_service.dart` does), when
  `after.coverMediaId != before.coverMediaId`, call
  `CoverPhotoRepository.setCover(owner, id, after.coverMediaId)` AFTER the
  caller's held writes (so held unlinks land first). A held cover that no
  longer qualifies at Save is written as null, not thrown. The site
  service's `_privateOf` keeps `coverMediaId` (a reader of a library site may
  set its own device-only cover).
- Create: `lib/features/media/presentation/editing/cover_sitting.dart`:
  `void unlinkMediaClearingCover<T>(EditSession<T> session, Set<String> ids, EditField<T, String?> coverField)`:
  calls `unlinkMediaInSitting` and nulls the held cover when it is among
  `ids`. Use it in the site and dive media sections' Unlink and in
  `trip_photos_sitting.dart`.
- Test: each save service's existing test file gains the cover cases;
  `test/features/media/presentation/editing/cover_sitting_test.dart`.

- [ ] **Step 1: Failing tests**: per service `saving a changed cover writes
  it through setCover`; `saving without a cover change does not call
  setCover`; `a held cover unlinked in the same sitting saves as no cover`;
  site: `a reader of a library site may save a cover`; cover_sitting:
  `unlinking the held cover clears it`, `unlinking another photo keeps it`.
- [ ] **Step 2-4:** FAIL, implement, PASS.
- [ ] **Step 5: Commit** `feat(media): cover field in the site, dive and trip sittings`.

### Task 7: CoverBand and the chooser sheet (with l10n)

**Files:**
- Create: `lib/features/media/presentation/widgets/cover_band.dart`
- Create: `lib/features/media/presentation/widgets/cover_chooser_sheet.dart`
- Modify: `lib/l10n/arb/app_*.arb` (all 11) and regenerate l10n.
- Test: `test/features/media/presentation/widgets/cover_band_test.dart`,
  `cover_chooser_sheet_test.dart`

**Interfaces:**
- Produces:
  - `CoverBand({required MediaItem item, String? title, VoidCallback? onTap, List<Widget> actions = const []})`:
    fixed-height band (height from the UI conventions spacing scale, about
    120 logical px on phone widths, taller on desktop), `MediaItemView`
    cover-fit, a bottom scrim, `title` on one line ellipsised over the image,
    `actions` top-right. An unavailable item shows `MediaItemView`'s own
    placeholder at the same height.
  - `CoverEditActions({required bool hasCover, required VoidCallback onChoose, required VoidCallback onRemove})`:
    the unlocked "Choose cover" / "Remove cover" buttons.
  - `Future<String?> showCoverChooserSheet(BuildContext context, {required CoverOwner owner, required String ownerId, String? currentId})`:
    grid of `coverCandidatesProvider`, returns the picked id; an empty state
    when there are no photos.
- l10n keys: `media_cover_choose` "Choose cover", `media_cover_remove`
  "Remove cover", `media_cover_setAsCover` "Set as cover",
  `media_cover_chooserTitle` "Choose a cover photo",
  `media_cover_chooserEmpty` "Add photos to choose a cover",
  `media_cover_semanticLabel` "Cover photo".

- [ ] **Step 1: Failing widget tests**: `band shows the title over the
  photo`; `a long title stays on one line at 320 px` (no overflow);
  `tapping the band calls onTap`; `actions appear top-right`; chooser:
  `picking a photo returns its id`, `no photos shows the empty state`.
- [ ] **Step 2-4:** FAIL, implement, PASS.
- [ ] **Step 5: Commit** `feat(media): cover band and cover chooser`.

### Task 8: Site page

**Files:**
- Modify: `lib/features/dive_sites/presentation/widgets/site_detail_header.dart`
  (locked: `CoverBand` at the top when `coverMediaProvider` resolves, the
  name moves into the band, tap opens the photo in the viewer);
  `lib/features/dive_sites/presentation/editing/site_header_card_editor.dart`
  (unlocked: band from the session's `siteCoverField` value plus
  `CoverEditActions`; with no cover, only a "Choose cover" button row);
  `lib/features/media/presentation/widgets/site_media_section.dart`
  (`BulkAction(id: 'setCover', maxCount: 1)` while unlocked, toggling the
  held `siteCoverField`, as `equipment_photos_section.dart` does; Unlink
  uses `unlinkMediaClearingCover`). The "from dives" grid gets the same
  action only if it already has a selection bar; otherwise the chooser
  covers it.
- Test: `site_detail_header_test.dart`, the header editor's test,
  `site_media_section_test.dart`.

- [ ] **Step 1: Failing tests**: `no cover renders exactly the old header`
  (no `CoverBand` in the tree); `a cover shows the band with the name`;
  `unlocked header offers Choose cover and Remove cover`; `Set as cover
  holds the checked photo`; the three name-guard tests (density,
  navigation, dive nested nav) still pass: the name appears in the band
  instead of the text row, never twice.
- [ ] **Step 2-4:** FAIL, implement, PASS (run the three name-guard tests by path).
- [ ] **Step 5: Commit** `feat(dive-sites): cover photo band on the site page`.

### Task 9: Dive page

**Files:**
- Modify: `lib/features/dive_log/presentation/widgets/dive_hero_header.dart`
  (band above the stats, map backdrop unchanged) and
  `dive_detail/dive_detail_hero_section.dart` (session value and
  `CoverEditActions` while unlocked);
  `lib/features/media/presentation/widgets/dive_media_section.dart`
  (Set as cover bulk action, `unlinkMediaClearingCover`).
- Test: `dive_hero_header_test.dart`, `dive_media_section_test.dart`.

- [ ] **Step 1: Failing tests**: `no cover renders the old hero`; `tapping the band opens the photo`; `cover
  band sits above the stats`; `unlocked hero offers Choose cover`; `Set as
  cover holds the checked photo`.
- [ ] **Step 2-4:** FAIL, implement, PASS.
- [ ] **Step 5: Commit** `feat(dive-log): cover photo band on the dive page`.

### Task 10: Trip page

**Files:**
- Modify: `lib/features/trips/presentation/editing/trip_header_card_editor.dart`:
  `TripHeaderRows` (locked; used by both `trip_prepare_overview.dart` and
  `trip_story_trip_page.dart`, so upcoming and past trips both get the band
  in the trip's header card) and `TripHeaderCardEditor` (unlocked,
  `CoverEditActions`). The spec's "TripStoryHero" placement is realised as
  the trip header card, which is the header card in both layouts.
- Test: the trip header editor test file.

- [ ] **Step 1: Failing tests**: `no cover renders the old header rows`;
  `cover band shows the trip name`; `tapping the band opens the photo`; `unlocked header offers Choose cover`.
- [ ] **Step 2-4:** FAIL, implement, PASS.
- [ ] **Step 5: Commit** `feat(trips): cover photo band on the trip page`.

### Task 11: Detailed list cards

**Files:**
- Modify: `lib/features/dive_log/presentation/pages/dive_list_page.dart`
  (`DiveListTile`: watch `coverCardPhotoProvider((owner: CoverOwner.dive,
  ownerId: diveId))` always in the detailed layout; when non-null it wins
  over the random photo, the map and attribute colours; selection fill
  still wins over all);
  `lib/features/dive_sites/presentation/widgets/site_list_tile.dart` and
  `TripListTile` in `lib/features/trips/presentation/widgets/trip_list_content.dart`
  (a cover draws `DiveCardPhotoBackground(photo: cover, child: ...)`, else
  today's behaviour). Compact and dense tiles are not touched.
- Test: `site_list_tile_test.dart`, `trip_list_tile_layout_test.dart`, the
  dive list tile test file.

- [ ] **Step 1: Failing tests**: per tile `a cover draws the photo
  background`; `no cover keeps today's background`; dive: `the cover wins
  over the random photo when the photo setting is on` and `the cover shows
  with the photo setting off`; `compact and dense tiles never show a
  cover`.
- [ ] **Step 2-4:** FAIL, implement, PASS.
- [ ] **Step 5: Commit** `feat(media): covers behind detailed site, dive and trip cards`.

### Task 12: Library sites and conflicts

**Files:**
- Test: `test/core/services/shared_library/site_document_cover_test.dart`
- Modify (if the tests demand): `site_document_bridge.dart`,
  `lib/features/settings/presentation/conflicts/catalogue/site_trip_fields.dart`
  and `dive_log_fields.dart` (`coverMediaId` label via a new
  `settings_conflict_field_coverMediaId` key in all 11 ARBs, value kind as
  a media reference; `conflict_reference.dart` already maps the key).

- [ ] **Step 1: Failing tests**: `a site document never carries the cover`
  (`SiteDocumentBridge.build` output has no cover key); `applying a library
  document keeps the device's cover` (set column, apply a document, column
  unchanged); run `conflict_labels_complete_test.dart` and
  `conflict_field_catalogue_test.dart` by path.
- [ ] **Step 2-4:** FAIL, implement, PASS.
- [ ] **Step 5: Commit** `feat(media): device-only covers on library sites, conflict labels`.

### Task 13: Finish

- [ ] `dart format .`, `flutter analyze` (whole repo), and every test file
  this plan touched, by path.
- [ ] After screenshots with the scratchpad golden harness (cover set), same
  names as the before set with `after`.
- [ ] `git status` shows no `_tmp_cover_shots`, `goldens/` or `failures/`.
