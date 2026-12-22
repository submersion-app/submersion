# Species to review: photo strips, Yes / No and a preview Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans
> to implement this plan task-by-task (inline, in this session). Steps use
> checkbox (`- [ ]`) syntax for tracking.

**Goal:** Rework Species to review so every photo of a species shows as a
crop, decisions read Yes / No and Tagged / Not tagged, and a preview over the
page decides photo by photo without losing held decisions.

**Architecture:** The page keeps its held `SpeciesReviewEdits`, now in a
`ValueNotifier` it owns, so a preview route pushed over it reads and changes
the same decisions. The row becomes a header plus a one-line crop strip; the
preview is its own route (full screen below the desktop breakpoint, a large
dialog at or above it) that finds its row in `speciesReviewProvider` by key.
An identification's box is read lazily by a new provider, only for the photo
on screen.

**Tech Stack:** Flutter, Riverpod (`core/providers/provider.dart`), the
app's ARB l10n (12 locales), widget tests on `mediaTestApp`.

**Spec:** `docs/design/specs/2026-12-04-species-review-page-ux-design.md`
(issue #5340).

## Global Constraints

- Decisions stay held until Save, one History entry; Cancel and leaving with
  decisions still ask (unchanged `PopScope`).
- No discard prompt before the preview or the media viewer opens.
- The media viewer opened from the preview has `showGoToDive: false`.
- Words (English): Yes, No, Tagged, Not tagged, "Tagged on {tagged} of
  {total}", Yes to all, Yes to all dives, "The app tagged these", "The app
  thinks these might be", "The app tagged this", "The app suggests this",
  Open in viewer, "+{count}" read as "{count} more photos",
  "{name}, photo {index} of {total}", "Not {name}".
- Every new or changed key in all 12 ARB files, translated; then
  `flutter gen-l10n`. Changed English text changes the translation too.
- Colours from `Theme.of(context).colorScheme` and `StatusColors.of(context)`
  only; spacing from `Spacing`, corners from `Radii`. No literals.
- Files under 400 lines; the preview and the strip in files of their own.
- No em-dash characters anywhere, code comments included.

## Review Focus

1. A species on far more photos than fit (40 crops on a 360 px phone): one
   line, a +N tile with the right count, opening the preview at the first
   hidden photo. Pinned in Task 3 (`stripSlots`) and Task 5.
2. A reload that removes the photo on screen or the whole row while the
   preview is open: move to a neighbour, or close; never a range error.
   Pinned in Task 4.
3. A photo whose box or size is unknown (a video, a hand-made tag with no
   identification, a photo not on this device): the crop or thumbnail shows
   large, no box, no crash. Pinned in Task 2 and Task 4.
4. Decisions made in the preview, then Back, then Save: Save receives them.
   Pinned in Task 5.
5. A long species name with buttons on a phone width: name keeps its width,
   buttons go under it (the #5127 layout), the strip stays one line. Pinned
   in Task 3.

---

### Task 1: Strings

**Files:**
- Modify: `lib/l10n/arb/app_en.arb` and the 11 other `lib/l10n/arb/app_*.arb`
- Regenerate: `lib/l10n/arb/app_localizations*.dart` (`flutter gen-l10n`)

**Interfaces:**
- Produces (English values in the Global Constraints):
  `speciesReview_tagged` (changed), `speciesReview_suggested` (changed),
  `speciesReview_yes`, `speciesReview_no`, `speciesReview_resultTagged`,
  `speciesReview_resultNotTagged`,
  `speciesReview_resultSplit(int tagged, int total)`,
  `speciesReview_yesToAll`, `speciesReview_yesToAllDives`,
  `speciesReview_more(int count)` (text "+{count}"),
  `speciesReview_moreLabel(int count)` (plural, "1 more photo" /
  "{count} more photos"),
  `speciesReview_photoOf(String name, int index, int total)`,
  `speciesReview_previewTagged`, `speciesReview_previewSuggested`,
  `speciesReview_openInViewer`, `speciesReview_notSpecies(String name)`,
  `speciesReview_previous`, `speciesReview_next` (tooltips "Previous photo",
  "Next photo").

- [ ] **Step 1:** Add the keys with `@` metadata (placeholders typed `int` or
  `String`) after `speciesReview_saveFailed` in `app_en.arb`; change the two
  existing values.
- [ ] **Step 2:** Add translated values to the other 11 ARB files, in the
  same position.
- [ ] **Step 3:** Run `flutter gen-l10n`; expected: no output errors.
- [ ] **Step 4:** Commit `feat(species-id): words for Yes / No review and its preview`.

Retired keys are removed in Task 6, once nothing reads them.

### Task 2: The identification box and the large photo

**Files:**
- Modify: `lib/features/species_id/presentation/providers/species_review_providers.dart`
- Create: `lib/features/species_id/presentation/widgets/species_review_photo.dart`
- Test: `test/features/species_id/presentation/species_review_photo_test.dart`

**Interfaces:**
- Produces:
  - `final reviewBoxProvider = FutureProvider.autoDispose.family<IdentificationBox?, (String mediaId, String identificationId)>`,
    reading `mediaIdentificationRepositoryProvider.forMedia(mediaId)` and
    returning the box of the identification with that id, else null.
  - `class SpeciesReviewPhoto extends ConsumerStatefulWidget` with
    `({Key? key, required ReviewItem item})`: fills its constraints.

- [ ] **Step 1: Failing tests**
  - `reviewBoxProvider returns the identification's box` (fake repository,
    `noSuchMethod` pattern as `_Saver` in the page test, `forMedia` returns
    `[identification('i1')]` from `test/features/species_id/data/identification_fixtures.dart`;
    expect its `box`).
  - `reviewBoxProvider is null for an id the media does not hold`.
  - `a video shows its crop large, with no box painter`
    (`find.byType(IdentificationCrop)` one, `find.byKey(ValueKey('species_review_box'))` none).
  - `an item with no crop and no box shows the thumbnail` (`MediaItemView` found, no box).
  - `a photo with a box draws it once the size is known`: override
    `reviewBoxProvider` with `IdentificationBox(x: .25, y: .25, width: .5, height: .5)`;
    after the size callback fires (drive it via a test seam:
    `SpeciesReviewPhoto` takes an optional `@visibleForTesting Size? debugImageSize`),
    expect `species_review_box` present and its rect, for a 400x300 view of
    an 800x600 image, to equal `Rect.fromLTWH(100, 75, 200, 150)`.
- [ ] **Step 2:** Run `flutter test test/features/species_id/presentation/species_review_photo_test.dart`; expected FAIL (undefined names).
- [ ] **Step 3:** Implement. A photo: `MediaItemView(item: item.media, fit: BoxFit.contain, onImageSize: ...)` under a `CustomPaint` keyed `species_review_box` that strokes the box at
  `containedImageRect(imageSize, viewSize)` scaled by the normalized box
  (stroke `colorScheme.primary`, width 2, corner `Radii.r4`). Box from
  `reviewBoxProvider((media.id, cropIdentificationId))` when the item has a
  crop id. A video, or a photo whose box is null: `IdentificationCrop(fit: BoxFit.contain, showReason: true)` when it has a crop id, else `MediaItemView(thumbnail: false, fit: BoxFit.contain)`.
- [ ] **Step 4:** Run the test file; expected PASS.
- [ ] **Step 5:** Commit `feat(species-id): a large review photo with the animal boxed`.

### Task 3: The row and its strip

**Files:**
- Create: `lib/features/species_id/presentation/widgets/species_review_strip.dart`
- Modify: `lib/features/species_id/presentation/widgets/species_review_row.dart` (rewrite)
- Test: `test/features/species_id/presentation/species_review_row_test.dart`

**Interfaces:**
- Produces:
  - `List<ReviewItem> reviewOrder(ReviewRow row)`: `row.best` first, then
    the rest in `row.items` order. The strip and the preview both use it.
  - `({int crops, int more}) stripSlots(double width, int count, {double tile, double gap})`:
    `fit = max(1, ((width + gap) / (tile + gap)).floor())`; when
    `count <= fit` then `(crops: count, more: 0)`, else
    `(crops: fit - 1, more: count - (fit - 1))`.
  - `String? reviewRowResult(AppLocalizations l10n, ReviewRow row, SpeciesReviewEdits edits)`:
    null until every item is decided; all keeps gives `resultTagged`, none
    gives `resultNotTagged`, else `resultSplit(keeps, total)`.
  - `const double kReviewCrop = 56;` `const double kReviewCropGap = Spacing.s6;`
  - `class SpeciesReviewStrip extends StatelessWidget`
    `({required ReviewRow row, required SpeciesReviewEdits edits, required void Function(int index) onOpen})`;
    crop keys `species_review_crop_<row.key>_<mediaId>`, more tile key
    `species_review_more_<row.key>`, each crop's semantics label
    `speciesReview_photoOf(name, i + 1, total)`, more tile's
    `speciesReview_moreLabel(more)`; decided crops carry a badge keyed
    `species_review_badge_<mediaId>`: `Icons.check_circle` in
    `StatusColors.of(context).ok.accent` for a keep, `Icons.cancel` in
    `.alert.accent` for a drop.
  - `SpeciesReviewRowTile({required ReviewRow row, required SpeciesReviewEdits edits, required void Function(bool? keep) onRow, required void Function(int index) onOpen})`
    (no `expanded`, `onToggle`, `onItem`). Keeps keys
    `species_review_keep_<row.key>`, `species_review_drop_<row.key>`,
    `species_review_undo_<row.key>`, the narrow layout below
    `kReviewRowNarrow`, `RecordedNearbyLine`, and the count line without the
    mixed suffix. Buttons read Yes / No for every row; No is a text button
    with tooltip `speciesReview_notSpecies(name)`.

- [ ] **Step 1: Failing tests**
  - `stripSlots fits every crop when there is room`: `stripSlots(328, 3, tile: 56, gap: 6)` is `(crops: 3, more: 0)`.
  - `stripSlots keeps the last slot for +N`: `stripSlots(328, 40, tile: 56, gap: 6)` is `(crops: 4, more: 36)`.
  - `stripSlots shows at least the +N tile on a tiny width`: `stripSlots(40, 5, tile: 56, gap: 6)` is `(crops: 0, more: 5)`.
  - `reviewOrder puts the best-scored item first`.
  - `reviewRowResult`: null with one item undecided; Tagged; Not tagged; "Tagged on 2 of 3".
  - `a row of 40 photos on a phone is one line with +36` (pump the tile at width 360; one `species_review_more_s:sp1` reading "+36"; crop count 4; tile height equals a 1-photo row's).
  - `tapping the third crop opens index 2`; `tapping +N opens the first hidden index`.
  - `a decided crop shows its badge`.
  - `Yes and No call onRow(true) and onRow(false)`; `a settled row shows its result and Undo`.
  - `on a phone the buttons go under a long name` (keep the existing #5127 assertion, moved from the page test).
- [ ] **Step 2:** Run `flutter test test/features/species_id/presentation/species_review_row_test.dart`; expected FAIL.
- [ ] **Step 3:** Implement the strip and rewrite the row as above; the strip
  sits under the ListTile with `EdgeInsetsDirectional.fromSTEB(Spacing.s16, 0, Spacing.s16, Spacing.s8)` and measures with `LayoutBuilder`.
- [ ] **Step 4:** Run the test file; expected PASS.
- [ ] **Step 5:** Commit `feat(species-id): every photo of a species as a crop strip, Yes / No`.

### Task 4: The preview

**Files:**
- Create: `lib/features/species_id/presentation/widgets/species_review_preview.dart`
- Test: `test/features/species_id/presentation/species_review_preview_test.dart`

**Interfaces:**
- Consumes: `reviewOrder`, `reviewRowName`, `SpeciesReviewPhoto`, `speciesReviewProvider`.
- Produces:
  - `Future<void> openSpeciesReviewPreview(BuildContext context, {required ReviewScope scope, required String groupId, required String rowKey, required String initialMediaId, required String? where, required ValueNotifier<SpeciesReviewEdits> edits})`:
    below `ResponsiveBreakpoints.desktop` a `MaterialPageRoute(fullscreenDialog: true)`,
    at or above it `showDialog` with a `Dialog` constrained to 960x720 (the
    view's width and height less `Spacing.s48` each, whichever is smaller).
  - `class SpeciesReviewPreview extends ConsumerStatefulWidget` with the same
    named fields (less `context`).
  - Group id is the page's `_groupId` (`diveId ?? kind.name`), moved to a
    public `String reviewGroupId(ReviewGroup g)` in `species_review_row.dart`.
  - Keys: `species_review_preview_yes`, `_no`, `_undo`, `_previous`,
    `_next`, `_open_viewer`, `_position` (the "2 of 5" text).

- [ ] **Step 1: Failing tests** (pump the preview directly inside `mediaTestApp`, `speciesReviewProvider(scope)` overridden by a `StateProvider`-backed list so a test can replace it):
  - `opens on the given photo` (position reads "2 of 3").
  - `next and previous step, and stop at the ends` (previous disabled on the first; arrow keys `LogicalKeyboardKey.arrowRight` / `arrowLeft` step too).
  - `Yes decides this photo only and stays on it`: edits notifier holds `ReviewDecision.confirm` for that media only; position unchanged; result "Tagged" and Undo shown.
  - `No on a suggestion dismisses it`; `Undo clears it`.
  - `the second line names where and whether the app tagged it` ("Dive 42, Punta Sur · The app tagged this").
  - `a reload removing the photo on screen moves to the next, else the previous`.
  - `a reload removing the row closes the preview` (route popped).
  - `Open in viewer pushes MediaViewerPage with showGoToDive false and asks nothing` (`find.byType(AlertDialog)` none).
  - `on a desktop width it opens as a dialog; on a phone, full screen` (via `openSpeciesReviewPreview`, `find.byType(Dialog)`).
- [ ] **Step 2:** Run `flutter test test/features/species_id/presentation/species_review_preview_test.dart`; expected FAIL.
- [ ] **Step 3:** Implement. State: the current media id (not an index), so
  a reload keeps the photo; it finds its row by `rowKey` in the group whose
  `reviewGroupId` is `groupId`; no row pops the route once
  (post-frame, guarded by `mounted`); a missing media id picks the item now
  at the old index, else the last. Swipe with a `PageView` keyed by media
  ids; Escape and Back pop. Body: app bar (back, species name, subtitle
  `where · previewTagged|previewSuggested`, Open in viewer action), the
  `SpeciesReviewPhoto` filling the rest, a bottom bar with previous, the
  position, next, and Yes / No or result plus Undo, built from
  `ValueListenableBuilder` on `edits`.
- [ ] **Step 4:** Run the test file; expected PASS.
- [ ] **Step 5:** Commit `feat(species-id): a review preview that decides photo by photo`.

### Task 5: The page

**Files:**
- Modify: `lib/features/species_id/presentation/pages/species_review_page.dart`
- Modify: `test/features/species_id/presentation/species_review_page_test.dart`

**Interfaces:**
- Consumes: Tasks 3 and 4.
- Changes: `_edits` becomes `final _edits = ValueNotifier(SpeciesReviewEdits.none)`
  (disposed in `dispose`), the body rebuilt by `ValueListenableBuilder`;
  `_expanded`, `onToggle`, `onItem` and the discard-before-open go; `_open`
  calls `openSpeciesReviewPreview(... initialMediaId: reviewOrder(row)[index].media.id, where: _heading(l10n, group))`.
  Section headings use the new strings; Confirm all buttons read Yes to all /
  Yes to all dives (keys unchanged).

- [ ] **Step 1: Failing tests** (update the existing file; replace words and remove the expand tests):
  - `opening a photo with a decision held asks nothing and keeps it`: tap Yes on a row, tap its crop, expect no `AlertDialog`, Back, tap Save, `saver.saved.single` holds the decision.
  - `a decision made in the preview reaches Save`.
  - `both sections read their new headings`.
  - `a row decided differently per photo reads Tagged on 1 of 2` (replaces the Decided test).
  - Existing Confirm / Cancel / reload / save-failure tests updated to Yes and to the new keys.
- [ ] **Step 2:** Run `flutter test test/features/species_id/presentation/species_review_page_test.dart`; expected FAIL.
- [ ] **Step 3:** Implement as above.
- [ ] **Step 4:** Run the page, row and preview test files; expected PASS.
- [ ] **Step 5:** Commit `feat(species-id): Species to review keeps decisions while you look`.

### Task 6: Clean up and check

**Files:**
- Modify: all 12 ARB files, regenerated localizations
- Modify: `docs/design/specs/2026-12-04-species-review-page-ux-design.md` (Data section: the box is read by `reviewBoxProvider`, not carried on `ReviewItem`)

- [ ] **Step 1:** For each retired key (`speciesReview_confirm`, `_remove`, `_add`, `_dismiss`, `_confirmed`, `_removed`, `_added`, `_dismissed`, `_decided`, `_itemTagged`, `_itemSuggested`, `_confirmAll`, `_confirmAllDives`, `_mixed`), `grep -rn "<key>\b" lib test` outside `lib/l10n`; remove it (and its `@` entry) from all 12 ARB files only when nothing else reads it; `flutter gen-l10n`.
- [ ] **Step 2:** `dart format .`, `flutter analyze`; expected: no issues.
- [ ] **Step 3:** Run the four changed or new test files by path (`species_review_photo_test.dart`, `species_review_row_test.dart`, `species_review_preview_test.dart`, `species_review_page_test.dart`); expected PASS.
- [ ] **Step 4:** Commit `refactor(species-id): drop the review's retired words`.
