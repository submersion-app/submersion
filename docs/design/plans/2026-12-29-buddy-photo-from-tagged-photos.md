# Buddy Photo from Tagged Photos Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, in one session. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Let a diver choose a buddy's profile photo from the photos that buddy is tagged in, with the crop opening on the buddy (issue #6282).

**Architecture:** The shared photo flow gains one optional source supplied by its caller, as contacts are, and the crop dialog gains an optional starting frame. The buddies feature supplies the grid sheet, reading media through the existing people-tag and media-bytes providers.

**Tech Stack:** Flutter, Riverpod 3, Drift (read only), flutter_test.

**Spec:** `docs/design/specs/2026-12-29-buddy-photo-from-tagged-photos-design.md`

## Global Constraints

- `lib/shared/widgets/profile_photo/` imports nothing from `features/media` or `features/buddies`.
- The diver profile and dive centre callers behave exactly as before.
- Colours, spacing and radii come from the theme APIs (`Spacing`, `Radii`, colour scheme).
- New strings go in all 12 ARB files; the generated localizations are committed.
- No schema change. No em-dashes. Run only the test files a task names.
- English copy: "Choose from Tagged Photos", "Photos of {name}", "This photo is not available on this device. Try another one."

## Review Focus

- A second tile tapped while the first still loads: the last tap wins, and one crop screen opens (Task 3).
- The grid dismissed while a photo loads: nothing opens afterwards and nothing throws (Task 3).
- A photo linked by web address: it downloads rather than reading as unavailable (Task 2).
- A diver-sized box taller than the photo's short side: the crop still covers the square with no gap (Task 1).
- The name cleared in the editor before the avatar is tapped: the grid title falls back to the saved name (Task 4).

---

### Task 1: Starting frame in the crop dialog

**Files:**
- Modify: `lib/shared/widgets/profile_photo/profile_photo_crop_geometry.dart`
- Modify: `lib/shared/widgets/profile_photo/profile_photo_crop_dialog.dart` (`showProfilePhotoCropDialog`, `_centerOnce`, `maxScale`)
- Test: `test/shared/widgets/profile_photo/profile_photo_crop_geometry_test.dart`, `profile_photo_crop_dialog_test.dart`

**Interfaces:**
- Produces: `const double profilePhotoMaxZoom = 5;`, `const double profilePhotoFrameMargin = 1.25;`
- Produces: `Matrix4 initialCropTransform({required Size viewport, required Size childSize, Rect? startFrame})`, `startFrame` normalised 0 to 1.
- Produces: `showProfilePhotoCropDialog(..., Rect? startFrame)`.

- [ ] **Step 1: Failing geometry tests.** Feed each transform back through `cropRectInSourcePixels` with viewport 300, source 4000x3000, child 400x300:
  - no frame: crop is `Rect.fromLTWH(500, 0, 3000, 3000)`
  - frame `(0.4, 0.4, 0.1, 0.2)`: 600 px tall, so the crop is 750 square, centred on (1800, 1500)
  - frame `(0.95, 0.9, 0.05, 0.1)`: crop's right is 4000 and bottom is 3000
  - frame `(0.5, 0.5, 0.02, 0.02)`: crop is 600 square (3000 / 5)
  - frame `(0.6, 0, 0.3, 1)`: crop is 3000 square, left 1000 (clamped), scale 1
  - portrait source 3000x4000, frame `(0.4, 0.1, 0.2, 0.15)`: 750 square centred on (1500, 700)
- [ ] **Step 2:** Run the file; expect a compile failure on `initialCropTransform`.
- [ ] **Step 3: Implement.** Scale is `viewport.width / (longer side of the frame in child pixels * margin)`, clamped to 1 and `profilePhotoMaxZoom`. The translation centres the frame, then clamps so the child covers the viewport. No frame means scale 1 and the photo's centre, which is today's view.
- [ ] **Step 4: Failing dialog tests.** A photo that is blue with a red block, saved untouched with `startFrame` on the block: the stored centre pixel is red; without it, blue. Repeat with EXIF orientation 6 and the frame given against the upright image.
- [ ] **Step 5:** `_centerOnce` applies `initialCropTransform`, and `maxScale` uses the constant. Run both files; expect PASS.
- [ ] **Step 6: Commit** `feat(profile-photo): open the crop on a given part of the photo`.

### Task 2: Reading a tagged photo

**Files:**
- Create: `lib/features/buddies/presentation/providers/buddy_tagged_photo_providers.dart`
- Test: `test/features/buddies/presentation/providers/buddy_tagged_photo_providers_test.dart`

**Interfaces:**
- Consumes: `mediaForBuddyProvider`, `mediaBytesProvider`, `mediaPeopleRepositoryProvider.getTagsForMedia`, `mediaSourceResolverRegistryProvider`, `networkUrlResolverProvider`, `fetchInventoryPhoto`.
- Produces: `buddyTaggedPhotosProvider(String buddyId)`: `AsyncValue<List<MediaItem>>`, `MediaType.photo` only, order kept.
- Produces: `buddyTaggedPhotoProvider(({String buddyId, MediaItem item}))`: `Future<({Uint8List bytes, Rect? startFrame})?>`, null when unreadable.

- [ ] **Step 1: Failing tests.** Videos and documents are filtered out and order is kept; bytes come with the buddy's own box and never another person's on the same photo; a tag without a box gives a null frame; a `NetworkData` source is downloaded; an unreadable source gives null.
- [ ] **Step 2:** Run; expect a compile failure.
- [ ] **Step 3: Implement.** Standard bytes first; only when they are absent, resolve natively and download a `NetworkData` URL.
- [ ] **Step 4:** Run; expect PASS.
- [ ] **Step 5: Commit** `feat(buddies): read a tagged photo with the buddy's box`.

### Task 3: The grid sheet and its strings

**Files:**
- Create: `lib/features/buddies/presentation/widgets/buddy_tagged_photo_sheet.dart`
- Modify: `lib/l10n/arb/app_*.arb` (`profilePhoto_source_tagged`, `buddies_taggedPhotos_title`, `buddies_taggedPhotos_unavailable`) and the generated localizations
- Test: `test/features/buddies/presentation/widgets/buddy_tagged_photo_sheet_test.dart`

**Interfaces:**
- Consumes: Task 2's providers.
- Produces: `Future<({Uint8List bytes, Rect? startFrame})?> showBuddyTaggedPhotoSheet(BuildContext context, {required String buddyId, required String name})`.
- Tile key: `ValueKey('tagged-photo-<media id>')`.

- [ ] **Step 1: Failing tests.** Title and one tile per photo; a tap returns the photo and closes the sheet; the tapped tile shows a progress indicator meanwhile; an unreadable photo shows the message, keeps the sheet, and a second pick clears the message and returns; the last of two taps wins; dismissing mid-load returns null with no exception; 500 photos build fewer than 100 tiles.
- [ ] **Step 2:** Run; expect a compile failure.
- [ ] **Step 3: Implement** in the shape of `CoverChooserSheet`: 120 px maximum tile, 70% maximum height, `MediaItemView` thumbnails, tiles labelled as photos and as buttons, the message in a live region above the grid.
- [ ] **Step 4:** Run `flutter gen-l10n`, then the file; expect PASS. Run the `test/l10n` guard files by path.
- [ ] **Step 5: Commit** `feat(buddies): a grid of the photos a buddy is tagged in`.

### Task 4: The row in the Profile Photo sheet

**Files:**
- Modify: `lib/shared/widgets/profile_photo/profile_photo_source_sheet.dart`, `profile_photo_picker.dart`
- Modify: `lib/features/buddies/presentation/editing/buddy_header_card_editor.dart` (becomes a consumer widget)
- Test: `test/shared/widgets/profile_photo/profile_photo_picker_test.dart`, `test/features/buddies/presentation/editing/buddy_header_card_editor_test.dart`

**Interfaces:**
- Consumes: Tasks 1 to 3.
- Produces: `ProfilePhotoSource.tagged`; `showProfilePhotoSourceSheet(..., bool allowTagged = false)`; `pickProfilePhoto(..., Future<({Uint8List bytes, Rect? startFrame})?> Function(BuildContext)? taggedPhotoLoader)`. The row shows only when the loader is given.

- [ ] **Step 1: Failing picker tests.** Without a loader the row is absent; with one it is the first row; a null from the loader returns null and opens no crop; a photo from it reaches the crop with its frame.
- [ ] **Step 2: Failing editor tests.** The row is absent with no tagged photos and with only videos; present with one; picking and saving the crop sets `buddyPhotoField` in the session; dismissing the grid leaves the photo as it was; a cleared name titles the grid with the stored name.
- [ ] **Step 3:** Run both; expect failures. **Implement.** The editor watches `buddyTaggedPhotosProvider(session.stored.id)` and passes the loader only when the list is not empty.
- [ ] **Step 4:** Run both, plus the other test files that host the editor; expect PASS.
- [ ] **Step 5: Commit** `feat(buddies): choose a profile photo from tagged photos`.
