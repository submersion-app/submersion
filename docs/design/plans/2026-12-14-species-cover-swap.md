# Species Cover Swap Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline in this session. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A visible "Change cover" chip on the species page hero opens a sheet that swaps the cover to any strip tile, to a picture from the photo library or a file, or back to the automatic pick; a cover picked from outside reaches cloud copies.

**Architecture:** The cover stays in `species_covers` (`SpeciesCoverRepository`). A picture from outside is imported as a library-kept row (`MediaImportService.importPhotosUnplaced`), tagged (`SpeciesTaggingService.tagPhoto`) and set as the cover by a new `SpeciesCoverAdopter`. `MediaRepository._uploadEligible` widens to rows that are a live species cover. The strip's tile ordering and thumbnail move to shared code that the strip and the new sheet both use.

**Tech Stack:** Flutter, Riverpod, Drift (SQLite), flutter_test.

**Spec:** `docs/design/specs/2026-12-14-species-cover-swap-design.md` (issue #5771, refs #5694)

## Global Constraints

- No schema change; no new table or column.
- Media is links only: never copy a picture into app storage.
- No credits, licence or illustration flag.
- Colours, spacing and radii from `docs/developer/ui-conventions.md` APIs (`Spacing.sN`, `Radii.rN`, `colorScheme` roles); no literals.
- Every new string in all 12 ARBs (`lib/l10n/arb/app_{ar,de,en,es,fr,he,hu,it,ja,nl,pt,zh}.arb`), inserted next to `marineLife_speciesDetail_useAsCover` in each file's marine life group.
- Only photos that are a species cover become upload-eligible; a merely tagged unplaced photo does not.
- Run only the test files written or changed, by path.

## Review Focus

1. A picked picture already on a dive: reuse that row (tag it, cover it), never a second row. Test in Task 2.
2. A picked picture already kept with no place (picked twice): reuse it. Test in Task 2.
3. Import succeeds but tagging fails: the old cover stays, the error reaches `saveWithFeedback`. Test in Task 2.
4. Many tiles (a species with 300 crops): the sheet scrolls and its actions stay reachable. Test in Task 3.
5. Species with no picture at all: the chip still shows and the sheet offers only the two actions (no "Let the app choose"). Test in Task 4.

---

### Task 1: Covers are upload-eligible

**Files:**
- Modify: `lib/features/media/data/repositories/media_repository.dart` (`_uploadEligible`, near line 3315)
- Test: `test/features/media/data/media_repository_species_cover_upload_test.dart` (new; setup copied from `media_repository_backfill_scope_test.dart`)

**Interfaces:**
- Produces: `static Expression<bool> isSpeciesCover($MediaTable m)` on `MediaRepository`: `EXISTS (SELECT 1 FROM species_covers sc WHERE sc.media_id = "<alias>".id)`.
- `_uploadEligible` becomes `(isLinkedToLogbook(m) | isSpeciesCover(m)) & <origin rule> & <type rules>`, unchanged otherwise. The doc comments on `_uploadEligible` and `getBackfillCandidateIds` say a species cover is the one owner-less row uploaded.

- [ ] **Step 1: Write the failing tests**
  - `'an unplaced photo that is a species cover is a backfill candidate'`: create an unplaced row (`retainInLibrary: true`, no owner), insert a `species_covers` row naming it (diver `d1`, species `s1`, `media_id` = its id); expect `getBackfillCandidateIds()` contains it and `countUploadProgress().total == 1`.
  - `'an unplaced photo only tagged with a species is not a candidate'`: same row plus a `media_species` tag, no cover; expect not contained.
  - `'a cleared cover (null media) makes nothing eligible'`: a cover row with `media_id` null; expect empty.
- [ ] **Step 2: Run, expect the first test to FAIL**
  `flutter test test/features/media/data/media_repository_species_cover_upload_test.dart`
- [ ] **Step 3: Add `isSpeciesCover` and widen `_uploadEligible`**
- [ ] **Step 4: Run the new test plus `test/features/media/data/media_repository_backfill_scope_test.dart` and `test/features/media/data/media_repository_upload_progress_test.dart`; expect PASS**
- [ ] **Step 5: Commit** `feat(media): upload a photo that is a species cover`

### Task 2: SpeciesCoverAdopter

**Files:**
- Modify: `lib/features/media/data/repositories/media_repository.dart`: add `Future<String?> findUnplacedMatch({String? platformAssetId, String? localPath})`, the oldest live row with `retain_in_library = 1`, no owner link, and either identity equal; null when both identities are null or empty.
- Create: `lib/features/marine_life/data/services/species_cover_adopter.dart`
- Create: `lib/features/marine_life/presentation/providers/species_cover_providers.dart`: add `speciesCoverAdopterProvider`.
- Test: `test/features/marine_life/data/services/species_cover_adopter_test.dart` (real test database via `setUpTestDatabase`, real repositories, a recording `onMediaCreated`/enqueue)

**Interfaces:**
- Produces:
  ```dart
  class SpeciesCoverAdopter {
    SpeciesCoverAdopter({
      required MediaImportService imports,
      required MediaRepository media,
      required ExistingMediaMatcher matcher,
      required SpeciesTaggingService tagging,
      required SpeciesCoverRepository covers,
      required void Function(String mediaId) enqueueUpload,
    });
    /// Makes [asset] the cover of [speciesId] for [diverId]; returns its media id.
    Future<String> adopt({required String diverId, required String speciesId, required AssetInfo asset});
  }
  final speciesCoverAdopterProvider = Provider<SpeciesCoverAdopter>(...);
  ```
- Identity of an asset: `localPath = asset.filePath` when non-empty (desktop), else `platformAssetId = asset.id` (as `MediaImportService._createMediaItemFromAsset` decides).
- Order: `matcher.match(..., diverId)` ?? `media.findUnplacedMatch(...)` ?? the single row `imports.importPhotosUnplaced(selectedAssets: [asset])` writes (`imported.single.id`; a non-empty `failures` throws `StateError` with its message). Then `tagging.tagPhoto`, then `covers.setCover(mediaId: id)` (no identification), then `enqueueUpload(id)` when the row was reused (a new row is enqueued by the import's `onMediaCreated`).

- [ ] **Step 1: Write the failing tests**
  - `'a new picture is kept with no place, tagged and made the cover'`: expect one new media row with `retainInLibrary`, a `media_species` row for the species, `covers.coversFor(d1)[s1]!.mediaId == id`.
  - `'a picture already on the diver's dive is reused'`: pre-create the row on a dive of diver d1 with the same `platformAssetId`; expect the returned id equals it and the media row count is unchanged.
  - `'a picture already kept with no place is reused'`: pre-create an unplaced row with the same `localPath`; same expectations, and `enqueueUpload` received the id.
  - `'when tagging fails the cover is unchanged'`: a tagging fake that throws; set a prior cover `m0` first; expect `adopt` throws and `coversFor(d1)[s1]!.mediaId == 'm0'`.
  - `findUnplacedMatch` tests: `'ignores a row with an owner'`, `'returns null with no identity'`.
- [ ] **Step 2: Run, expect FAIL** `flutter test test/features/marine_life/data/services/species_cover_adopter_test.dart`
- [ ] **Step 3: Implement `findUnplacedMatch`, `SpeciesCoverAdopter`, `speciesCoverAdopterProvider`** (provider reads `mediaImportServiceProvider`, `mediaRepositoryProvider`, `speciesTaggingServiceProvider`, `speciesCoverRepositoryProvider`, `mediaStoreEnqueueProvider`, and builds `ExistingMediaMatcher(DatabaseService.instance.database)`).
- [ ] **Step 4: Run, expect PASS**
- [ ] **Step 5: Commit** `feat(marine-life): adopt a picture from outside as a species cover`

### Task 3: Shared strip tiles and the cover sheet

**Files:**
- Create: `lib/features/marine_life/presentation/widgets/species_strip_tiles.dart`: `SpeciesStripEntry` (public form of `_StripEntry`), `List<SpeciesStripEntry> speciesStripEntries({required List<SpeciesCrop> crops, required List<MediaItem> uncropped, String? coverMediaId, String? coverIdentificationId})` (the cover first, the rest in order, cover test exactly as `SpeciesCropStrip._isCover` today), and `SpeciesStripThumb` (the tile's picture: crop or photo, video badge, cover star), sized by its parent.
- Modify: `lib/features/marine_life/presentation/widgets/species_crop_strip.dart`: use them; behaviour unchanged.
- Create: `lib/features/marine_life/presentation/widgets/species_cover_sheet.dart`
- Modify: the 12 ARBs, then `flutter gen-l10n`.
- Test: `test/features/marine_life/presentation/widgets/species_cover_sheet_test.dart`; `species_crop_strip_test.dart` must still pass unchanged.

**Interfaces:**
- Produces:
  ```dart
  sealed class SpeciesCoverChoice {}
  class CoverFromTile extends SpeciesCoverChoice { final String mediaId; final String? identificationId; }
  class CoverFromOutside extends SpeciesCoverChoice {}
  class CoverAutomatic extends SpeciesCoverChoice {}
  Future<SpeciesCoverChoice?> showSpeciesCoverSheet(BuildContext context, {required List<SpeciesStripEntry> entries, required List<MediaItem> media, required bool hasCover});
  ```
- Sheet: `showModalBottomSheet(isScrollControlled: true, showDragHandle: true, useSafeArea: true)`; title `marineLife_coverSheet_title`; a `Wrap` of tiles sized by the strip's `kSpeciesStripTile` inside a `Flexible` + `SingleChildScrollView`, the cover outlined with `colorScheme.primary`; then `ListTile`s `marineLife_coverSheet_fromOutside` (`Icons.add_photo_alternate_outlined`) and, when `hasCover`, `marineLife_coverSheet_automatic` (`Icons.auto_awesome_outlined`). Keys: `species_cover_sheet_tile_<entry.key>`, `species_cover_sheet_outside`, `species_cover_sheet_automatic`.
- New strings (en): `marineLife_speciesDetail_changeCover` "Change cover", `marineLife_coverSheet_title` "Choose a cover", `marineLife_coverSheet_fromOutside` "From your photos or files", `marineLife_coverSheet_automatic` "Let the app choose".

- [ ] **Step 1: Write the failing tests**
  - `'tapping a tile returns it'`: entries for a crop `i1` (media `m_i1`) and photo `p2`; tap `species_cover_sheet_tile_p2`; expect `CoverFromTile(mediaId: 'p2', identificationId: null)`.
  - `'a crop tile returns its identification'`: expect `CoverFromTile('m_i1', 'i1')`.
  - `'outside and automatic return their choices'`.
  - `'no cover: no Let the app choose'`.
  - `'300 tiles scroll and the actions stay on screen'`: at 430x932, expect `species_cover_sheet_outside` hit-testable without scrolling.
- [ ] **Step 2: Run, expect FAIL** `flutter test test/features/marine_life/presentation/widgets/species_cover_sheet_test.dart`
- [ ] **Step 3: Implement the shared tiles, refactor the strip, add the sheet and strings**
- [ ] **Step 4: Run the sheet test and `test/features/marine_life/presentation/widgets/species_crop_strip_test.dart`; expect PASS**
- [ ] **Step 5: Commit** `feat(marine-life): a sheet to choose a species cover`

### Task 4: The hero chip and the page wiring

**Files:**
- Modify: `lib/features/marine_life/presentation/pages/species_detail_page_layout.dart` (`_heroFor` Stack; a `_changeCover(Species)` handler)
- Modify: `lib/features/marine_life/presentation/providers/species_cover_providers.dart`: `speciesCoverPickerProvider = Provider<Future<List<AssetInfo>?> Function(BuildContext)>` whose default calls `showPhotoPicker(context: c, diveStartTime: MediaImportView.libraryWindowStart, diveEndTime: DateTime.now().add(const Duration(days: 1)), buffer: Duration.zero, galleryOnly: true)`.
- Test: `test/features/marine_life/presentation/pages/species_detail_page_cover_test.dart` (uses `pumpSpeciesPage` with `speciesMedia`; overrides `speciesCoverRepositoryProvider` with a recording fake, `speciesCoverPickerProvider`, `speciesCoverAdopterProvider`)

**Interfaces:**
- Consumes: `showSpeciesCoverSheet`, `speciesStripEntries` (Task 3); `speciesCoverAdopterProvider` (Task 2).
- Chip: `ActionChip` keyed `species_change_cover`, avatar `Icons.photo_library_outlined`, label `marineLife_speciesDetail_changeCover`, background `colorScheme.surface` at 0.8 alpha like the pencil's disc, at `PositionedDirectional(top: Spacing.s8, start: Spacing.s8)`. Shown when `!isCreating` and a current diver exists, whatever the picture.
- Choice handling, each inside `saveWithFeedback`: `CoverFromTile` -> `setCover`; `CoverAutomatic` -> `clearCover`; `CoverFromOutside` -> picker, then `adopt(asset: <first pick with !isVideo>)` when there is one (the first photo picked becomes the cover; the picker is multi-select and the rest are ignored; demo mode is refused by `showPhotoPicker` itself).

- [ ] **Step 1: Write the failing tests**
  - `'the chip shows on a locked page and opens the sheet'`.
  - `'choosing a tile sets the cover'`: expect the fake recorded `setCover(mediaId: 'good')`.
  - `'Let the app choose clears the cover'` (with a prior cover in `speciesCoversProvider`).
  - `'From your photos or files adopts the first photo picked'`: picker returns a video then two photos; expect `adopt` once with the first photo.
  - `'a cancelled pick changes nothing'`.
  - `'no picture: the chip still shows and Find photos stays'`.
  - `'no chip on a new species'` (`pumpNewSpeciesPage`).
- [ ] **Step 2: Run, expect FAIL** `flutter test test/features/marine_life/presentation/pages/species_detail_page_cover_test.dart`
- [ ] **Step 3: Implement the chip, the handler and the picker provider**
- [ ] **Step 4: Run it plus `species_detail_page_layout_test.dart` and `species_detail_page_unlock_test.dart`; expect PASS**
- [ ] **Step 5: `dart format .`, `flutter analyze`, commit** `feat(marine-life): change a species cover from its page`

### Task 5: Screenshots and wrap-up

- [ ] After shots with the throwaway golden (never committed): phone and desktop page with the chip, the open sheet (light and dark, phone).
- [ ] Spec: record the picker detail (gallery-only picker over the whole library; first pick becomes the cover).

## Changed after review

The tasks above are the plan as executed; code review on PR #5774 then
changed the adopter and the upload rule. The code is the reference:

- `SpeciesCoverAdopter` takes `matcher` as a function (built per pick), plus
  `linkedGalleryAssets` and `storeScope`, and has `useTile` for the strip
  and the sheet's tiles.
- Queueing asks `MediaRepository.isUploadCandidate`, the backfill's own rule
  read against the attached store, and only after the cover is written; an
  import for a cover queues nothing itself.
- A cover counts for cloud copies only as a photo that still carries the
  species' tag (`isSpeciesCover`), and store switches count such covers as
  held only in the old store.
