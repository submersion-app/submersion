# Species covers from a folder Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans
> to implement this plan task by task, inline in the session. Steps use checkbox
> (`- [ ]`) syntax for tracking.

**Goal:** Set many species covers from a folder of pictures after a review, and
let an agent choose or clear a species' cover.

**Architecture:** A pure matcher turns file paths and species into matches. A
notifier scans the folder, builds the review rows and applies them one by one
through `SpeciesCoverAdopter`, which gains a file path. A `species_covers` agent
record reads and writes through the existing `SpeciesCoverRepository`.

**Tech Stack:** Flutter, Riverpod, Drift, go_router, file_picker.

**Spec:** `docs/design/specs/2026-12-25-species-covers-from-folder-design.md`

## Global Constraints

- No database change. No illustration flag, credit, licence or source field.
- Folder import on desktop only (`hasDesktopWindow()`), absent in view-only mode,
  sealed in demo mode (`DemoSealedFeature.mediaImport`).
- Nothing is written before the diver confirms.
- Pictures are linked in place through `LocalFileHandleFactory`, never copied.
- Strings in all 12 locales. No emojis. No em-dashes in anything written.
- Spacing, colours and type from `docs/developer/ui-conventions.md`.
- Paths are built with `p.join`; tests use `Directory.systemTemp`.
- Run only the test files named here, by path. The pre-push hook does the rest.

## Review Focus

1. A number glued to the name (`octopus vulgaris2.jpg`) still matches. Task 1.
2. The same folder run twice: every species starts unticked, and ticking one
   again reuses its media row rather than adding a second. Tasks 2 and 3.
3. A file moved or deleted between the review and Set: that file is named as
   failed, its species keeps its old cover, and the rest are set. Task 3.
4. A folder that cannot be read: the page says so and offers another folder,
   rather than claiming there are no photos. Task 3.
5. The active diver changes while the page is open: covers go to the diver the
   review was made for, never to the other one. Task 3.

## Files

| File | Responsibility |
| --- | --- |
| Create `lib/features/marine_life/domain/species_file_matcher.dart` | File names to species, pure |
| Create `lib/features/marine_life/domain/species_cover_folder_plan.dart` | Review rows and what starts ticked, pure |
| Create `lib/features/marine_life/presentation/providers/species_cover_folder_providers.dart` | Scan, choices, apply |
| Create `lib/features/marine_life/presentation/pages/species_cover_folder_page.dart` | The review page |
| Create `lib/features/marine_life/presentation/widgets/species_cover_folder_row.dart` | One row, with its thumbnails |
| Modify `local_file_link_service.dart`, `species_cover_adopter.dart`, `species_cover_providers.dart` | Linking and adopting a file |
| Modify `species_page.dart`, `app_router.dart`, `view_only_routes.dart` | Menu entry and route |
| Create `lib/features/agent_access/data/writes/families/species_cover_writes.dart` | Agent writes |
| Modify `species_cover_repository.dart`, `record_repositories.dart`, `training_records.dart`, `training_documents.dart` | Agent reads |
| Modify `write_catalog.dart`, `agent_write_services.dart`, `agent_access_providers.dart` | Wiring the write and its upload |

---

### Task 1: Match file names to species

**Files:** Create `lib/features/marine_life/domain/species_file_matcher.dart`.
Test `test/features/marine_life/domain/species_file_matcher_test.dart`.

**Produces:**

```dart
class SpeciesFileMatches {
  final Map<String, List<String>> filesBySpecies; // species id, sorted paths
  final List<String> unmatched; // sorted paths
}
SpeciesFileMatches matchFilesToSpecies(
  Iterable<String> paths,
  Iterable<Species> species,
);
```

Words are runs of letters (`\p{L}+`), lower-cased, in both the file's base name
and the scientific name, so digits and punctuation both separate. A name matches
when its words appear in a row. Most words wins, then the earliest. Index names
by first word so 5,000 files against 725 species stays linear. Twins: built-in
first, then list order.

- [ ] **Step 1: Write the failing tests**, one per line below, each asserting the
  whole result:
  - `Octopus vulgaris.jpg`, `OCTOPUS_VULGARIS.JPG`,
    `adobe_rhinomuraena-quaesita_2.jpg` and `123.octopus.vulgaris.png` match
  - `octopus vulgaris2.jpg` matches
  - `Octopus vulgarisimus.jpg`, `Octopus.jpg` and `vulgaris octopus.jpg` do not
  - `Trachemys scripta elegans.jpg` goes to the subspecies when both exist
  - `Amphiprion ocellaris on Heteractis magnifica.jpg` goes to
    `Amphiprion ocellaris`
  - a group, and a species with a null or blank scientific name, never match
  - a custom twin loses to the built-in one, whichever comes first in the list
  - two files for one species come back sorted by file name
  - only the file name counts: `Octopus vulgaris/IMG_1.jpg` does not match
- [ ] **Step 2:** `flutter test test/features/marine_life/domain/species_file_matcher_test.dart`. Expected: fails to compile.
- [ ] **Step 3:** Implement `matchFilesToSpecies`.
- [ ] **Step 4:** Same command. Expected: all pass.
- [ ] **Step 5:** Commit `feat(marine-life): match picture files to species by scientific name`.

### Task 2: Adopt a file as a cover

**Files:** Modify `lib/features/media/data/services/local_file_link_service.dart`,
`lib/features/marine_life/data/services/species_cover_adopter.dart`,
`lib/features/marine_life/presentation/providers/species_cover_providers.dart`.
Test `test/features/media/data/services/local_file_link_service_test.dart` and
`test/features/marine_life/data/services/species_cover_adopter_test.dart`.

**Produces:**

```dart
// LocalFileLinkService. Never calls onMediaCreated: a row kept with no place
// is not uploadable until it is a cover.
Future<MediaItem> linkFileUnplaced(String path);

// SpeciesCoverAdopter, with a new required constructor argument
// `Future<MediaItem> Function(String path) linkFile`.
Future<String> adoptFile({
  required String diverId,
  required String speciesId,
  required String path,
});
```

`adopt` and `adoptFile` share one private method for reuse, tag, cover and queue;
only the import differs. `speciesCoverAdopterProvider` passes
`localFileLinkServiceProvider`'s `linkFileUnplaced`.

- [ ] **Step 1: Write the failing link tests:** the row is a `localFile` photo
  with `retainInLibrary` true, no owner, and the handle's `localPath` and
  `bookmarkRef`; `onMediaCreated` is not called; a missing file throws
  `FileSystemException`; demo mode refuses.
- [ ] **Step 2: Write the failing adopter tests:** a new file is linked, tagged,
  made the cover and queued once; the stored row keeps its `bookmarkRef`;
  adopting the same path twice leaves one media row; a file already on the
  diver's dive is reused and that dive gains the sighting its tag logs; a failing
  link or tag leaves the old cover and queues nothing.
- [ ] **Step 3:** Run both files by path. Expected: fail to compile.
- [ ] **Step 4:** Implement both methods and the provider.
- [ ] **Step 5:** Run both files, plus
  `test/features/marine_life/presentation/providers/species_cover_providers_test.dart`,
  `test/features/marine_life/presentation/editing/species_cover_sitting_test.dart`
  and `test/features/marine_life/presentation/pages/species_detail_page_cover_test.dart`.
  Expected: all pass.
- [ ] **Step 6:** Commit `feat(marine-life): adopt a file on disk as a species cover`.

### Task 3: Review rows, choices and applying

**Files:** Create `species_cover_folder_plan.dart` and
`species_cover_folder_providers.dart` (paths above).
Test `test/features/marine_life/domain/species_cover_folder_plan_test.dart` and
`test/features/marine_life/presentation/providers/species_cover_folder_providers_test.dart`.

**Consumes:** Tasks 1 and 2, `scanFolderForMediaFiles`,
`speciesPicturesProvider`, `speciesPicturesCompleteProvider`.

**Produces:**

```dart
class FolderCoverRow {
  final Species species;
  final List<String> files;
  final String chosen; // one of files
  final bool ticked;
  final SpeciesPicture? current; // null: none, or not known
  FolderCoverRow copyWith({String? chosen, bool? ticked});
}
class FolderCoverPlan {
  final List<FolderCoverRow> ready;   // no known picture
  final List<FolderCoverRow> covered; // has a picture
  final List<String> unmatched;
  final int photoCount;
  int get tickedCount;
}
FolderCoverPlan buildFolderCoverPlan({
  required SpeciesFileMatches matches,
  required List<Species> species,
  required Map<String, SpeciesPicture> pictures,
  required bool picturesComplete,
  required int photoCount,
});

sealed class FolderCoverState {}
class FolderCoverScanning extends FolderCoverState {}
class FolderCoverUnreadable extends FolderCoverState {}
class FolderCoverReview extends FolderCoverState { FolderCoverPlan plan; }
class FolderCoverSetting extends FolderCoverState { int done; int total; }
class FolderCoverDone extends FolderCoverState {
  int set;
  Map<String, String> failures; // path to reason
}

// Auto-disposed, keyed by folder path.
final speciesCoverFolderProvider;
// On its notifier:
void toggle(String speciesId);
void toggleSection({required bool covered, required bool ticked});
void choose(String speciesId, String path);
Future<void> apply();

// Seam over compute(scanFolderForMediaFiles, path).
final folderPhotoScannerProvider = Provider<Future<List<String>> Function(String)>;
```

Rows sort by scientific name. The notifier reads the current diver once, when it
builds the review, and applies for that diver. `apply` checks `ref.mounted`
before each cover, so leaving stops after the current one.

- [ ] **Step 1: Write the failing plan tests:** no picture starts ticked in
  `ready`; a chosen cover, a crop and a tagged photo each start unticked in
  `covered` with `current` set; with `picturesComplete` false a species missing
  from `pictures` is in `ready` but unticked; the first file is chosen.
- [ ] **Step 2: Write the failing notifier tests**, with a fake adopter and
  scanner: videos are dropped before matching; the scan writes nothing; `apply`
  sets only ticked rows, with the chosen file; one throwing file is in `failures`
  and the rest are set; a scanner throwing `FileSystemException` gives
  `FolderCoverUnreadable`; changing the current diver after the review still
  applies for the first one; disposing during `apply` stops after the current
  cover; with no current diver the provider ends in an error and writes nothing.
- [ ] **Step 3:** Run both files. Expected: fail to compile.
- [ ] **Step 4:** Implement both files.
- [ ] **Step 5:** Run both files. Expected: all pass.
- [ ] **Step 6:** Commit `feat(marine-life): plan and apply species covers from a folder`.

### Task 4: The page, its route and its menu entry

**Files:** Create the page and row widget; modify `species_page.dart`,
`lib/core/router/app_router.dart`, `lib/core/router/view_only_routes.dart` and
the 12 files in `lib/l10n/arb/app_*.arb`, then `flutter gen-l10n`.
Test `test/features/marine_life/presentation/pages/species_cover_folder_page_test.dart`,
`test/features/marine_life/presentation/pages/species_page_test.dart` and
`test/core/router/view_only_routes_test.dart`.

**Consumes:** Task 3.

**Produces:** `SpeciesCoverFolderPage({String? folder})`, route
`/species/covers-from-folder` (name `speciesCoversFromFolder`, declared before
`:speciesId`, folder in `extra`), and
`speciesCoverFolderPickerProvider: Provider<Future<String?> Function()>` over
`FilePicker.getDirectoryPath`. With no folder the page offers the picker.

English strings, all under `marineLife_coverFolder_`:

| Key | Text |
| --- | --- |
| `menu`, `title` | Covers from a folder |
| `ready` | Ready to set ({count}) |
| `covered` | Already have a picture ({count}) |
| `unmatched` | Matched no species ({count}) |
| `set` | Set {count} covers (plural) |
| `setting` | Setting {done} of {total} |
| `done` | {count} covers set (plural) |
| `failed` | {count} files could not be used (plural) |
| `noPhotos` | No photos in this folder |
| `unreadable` | This folder could not be read |
| `noMatch` | No file name holds a species' scientific name |
| `rule` | Put the scientific name in the file name, for example Octopus vulgaris.jpg |
| `choose` | Choose a folder |
| `another` | Choose another folder |
| `current`, `replacement` | Current picture, New picture (screen reader labels) |

Rows are built by a sliver list. Thumbnails use `Image.file` with `cacheWidth`,
as `FileReviewCard` does, and fall back to an icon. The present picture is a
`SpeciesPictureView`. The set button is disabled at zero ticked.

- [ ] **Step 1: Write the failing page tests:** both sections and their counts;
  ticking changes the button's count; a section's checkbox ticks all its rows;
  picking another thumbnail changes the file name shown; nothing reaches the
  adopter before the button; progress, then the done state with a failed file's
  name and reason; the no-photos, unreadable and no-match states; no overflow at
  360 and 1200 wide, and at text scale 2; with 700 rows, fewer than 50 row
  widgets are built.
- [ ] **Step 2: Write the failing entry tests:** the menu item shows on desktop,
  not on Android or iOS and not in view-only mode; cancelling the dialog pushes
  nothing; demo mode shows the seal note and opens no dialog; the route is
  sealed for a view-only browser.
- [ ] **Step 3:** Run the three files. Expected: the new tests fail.
- [ ] **Step 4:** Implement the page, row, route, menu entry and strings.
- [ ] **Step 5:** Run the three files. Expected: all pass.
- [ ] **Step 6:** Commit `feat(marine-life): review and set species covers from a folder`.

### Task 5: The agent's `species_covers` record

**Files:** Create `species_cover_writes.dart`; modify the agent files listed
above, `test/features/agent_access/data/records/record_catalog_guard_test.dart`
(drop `species_covers` from `_unexposedTables`) and
`test/architecture/agent_write_coverage_covered.dart`.
Test `test/features/agent_access/data/writes/species_cover_writes_test.dart` and
`test/features/agent_access/data/records/training_records_test.dart`.

**Consumes:** `SpeciesCoverRepository`, `speciesCoverId`,
`SpeciesCoverAdopter.queueIfNewlyEligible`.

**Produces:**

```dart
// SpeciesCoverRepository
Future<Map<String, SpeciesCoverRecord>> recordsByIds(List<String> ids);
Future<bool> mayStandFor({
  required String diverId,
  required String speciesId,
  required String mediaId,
}); // a photo, tagged with the species, in the diver's scope

typedef CoverUploadQueue = Future<void> Function(String mediaId);
class SpeciesCoverWrites extends WritableEntry {
  SpeciesCoverWrites(RecordRepositories r, {CoverUploadQueue? queueUpload});
}
```

The record uses scope `owned()`, and its document is `id`, `species_id`,
`species_name`, `media_id`, `identification_id`. `species_id` and `media_id` are
reference codecs; `species_id` is create-only; `media_id` is nullable.
`mayStandFor` shares its scope SQL with the gallery repository's cover read, so
the two cannot drift.

- [ ] **Step 1: Write the failing tests:** create sets the cover and returns
  `speciesCoverId(diver, species)`; update changes it and drops a crop; null
  clears it and keeps the row; an untagged photo, a video, and another diver's
  dive photo are each refused with the rule in the message; create with a null
  photo is refused; create over an existing row is refused and names its id;
  delete is refused with "set media_id to null"; another diver's cover is neither
  listed nor writable; `queueUpload` runs once per newly chosen photo, only after
  the commit, and never for a clear; reverting a create then choosing again
  leaves a live row, a pending sync record and no tombstone for the id.
- [ ] **Step 2:** Run both files and the guard file. Expected: the new tests fail.
- [ ] **Step 3:** Implement the reads, the writes and the wiring. If the tombstone
  assertion fails, clear the id's deletion record in
  `SpeciesCoverRepository._writeNow`, through the sync repository's own method.
- [ ] **Step 4:** Run both files, the guard file and
  `test/architecture/agent_write_coverage_test.dart`. Expected: all pass.
- [ ] **Step 5:** Commit `feat(agent-access): let an agent choose a species cover`.

### Task 6: Docs, screenshots and the whole-branch checks

**Files:** Modify `docs/user/marine-life-and-photos.md` and
`docs/developer/agent-access.md`.

- [ ] **Step 1:** User doc: a short "Covers from a folder" section under The
  Species page (where it is, the naming rule, what starts ticked, desktop only,
  covers reach phones through cloud copies).
- [ ] **Step 2:** Developer doc: `species_covers` beside the cover paragraph, with
  its tag rule and why a delete is refused.
- [ ] **Step 3:** `python3.14 scripts/checks/check_docs_links.py`. Expected: ok.
- [ ] **Step 4:** Screenshots by headless widget render, as #5774's were: the
  Species menu before and after, and the review page in light, dark, narrow and
  wide, plus the done state. Never a dev build against the real logbook.
- [ ] **Step 5:** `dart format .` then `flutter analyze`. Expected: no changes
  and no issues.
- [ ] **Step 6:** Commit `docs(marine-life): species covers from a folder`.
