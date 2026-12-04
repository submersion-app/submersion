# Trip Gallery Justified Layout Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Show the trip gallery page and the trip page's Photos card strip in the justified layout, each photo at its true shape (issue #5331).

**Architecture:** The gallery page's per-dive cards become one `JustifiedMediaScrollView` with a header section per dive, wrapped in the library's `MediaThumbnailWheelZoom` and `MediaThumbnailRowHeightBuilder`. The Photos card strip becomes a one-row `JustifiedMediaBlock`. The species page's private "+N" overlay is lifted into a shared media widget so the strip can reuse it.

**Tech Stack:** Flutter, Riverpod, the media feature's justified layout (`justified_media_*.dart`, `media_layout_aspect.dart`).

**Spec:** `docs/design/specs/2026-12-04-trip-gallery-justified-layout-design.md`

## Global Constraints

- Shapes come from `mediaLayoutRatios(items, learned)` with `learned = ref.watch(mediaLearnedAspectsProvider).value`; the first layout waits while `learned` is null.
- Every thumbnail reports its decoded size: `onImageSize: (size) => ref.read(mediaLearnedAspectsProvider.notifier).report(item, size)`.
- Tiles render through `MediaThumbnailTile` (video badge, depth badge, unavailable placeholder) with `targetSize: mediaThumbnailDecodeTarget(cell.size)`.
- No new l10n strings: reuse `trips_gallery_diveSection_title`, `trips_gallery_diveSection_subtitle`, `trips_gallery_diveSection_photoCount`, `trips_gallery_thumbnail_photo` / `_video`, `trips_photos_thumbnail_photo` / `_video`, `trips_photos_moreIndicator_semanticLabel`.
- Colours, type and spacing from the theme and `docs/developer/ui-conventions.md`, no literals beyond the existing overlay scrims.
- Only the test files named here are run locally, by path.

## Review Focus

1. A trip with thousands of photos: only tiles near the viewport are built (Task 2 test with 2,000 photos).
2. Large text (text scale 2) and a long site name at phone width: the dive header neither overflows nor clips (Task 2 test).
3. Collapsing every dive leaves only headers; expanding brings the photos back in place (Task 2 test).
4. The strip's "+N" counts the whole trip minus the tiles the one row shows, so it changes with width; none when everything fits (Task 3 tests at 320 and 900 wide).
5. A dive with no site or no number still gets a readable header ("Unknown Site", "-") (kept in Task 2's page tests).

---

### Task 1: Shared "+N" overlay

**Files:**
- Create: `lib/features/media/presentation/widgets/media_more_overlay.dart`
- Modify: `lib/features/media/presentation/widgets/species_photos_section.dart` (delete `_MoreOverlay`, use the new widget)
- Test: `test/features/media/presentation/widgets/media_more_overlay_test.dart`

**Interfaces:**
- Produces: `class MediaMoreOverlay extends StatelessWidget { const MediaMoreOverlay({super.key, required int count, required String semanticsLabel, VoidCallback? onTap}); }`: a 50 % black scrim with "+count" in `titleLarge` white, scaled down to fit, one semantics button node carrying `semanticsLabel` and `onTap`. Body is the species `_MoreOverlay` with the label passed in.

- [ ] **Step 1: Write the failing tests** `shows +count and fires onTap`, `is one button node with the given label`, `a narrow tile scales the count down rather than wrapping` (24 px wide host, `+123`, no overflow exception).
- [ ] **Step 2: Run** `flutter test test/features/media/presentation/widgets/media_more_overlay_test.dart`; expect a compile failure.
- [ ] **Step 3: Implement** `MediaMoreOverlay`; species passes `context.l10n.marineLife_speciesPhotos_moreLabel(count)`.
- [ ] **Step 4: Run** the new test and `test/features/media/presentation/widgets/species_photos_section_test.dart`; expect PASS.
- [ ] **Step 5: Commit** `refactor(media): share the +N overlay of justified previews`.

### Task 2: Justified trip gallery

**Files:**
- Create: `lib/features/trips/presentation/widgets/trip_gallery_justified_view.dart`
- Create: `lib/features/trips/presentation/widgets/trip_gallery_dive_header.dart`
- Modify: `lib/features/trips/presentation/pages/trip_gallery_page.dart` (replace `_GalleryContent`, `_DivePhotoSection`, `_PhotoGrid`, `_GridThumbnail`)
- Test: `test/features/trips/presentation/widgets/trip_gallery_justified_view_test.dart`; update `test/features/trips/presentation/pages/trip_gallery_page_test.dart`

**Interfaces:**
- Produces: `class TripGalleryDiveHeader extends ConsumerWidget { const TripGalleryDiveHeader({super.key, required Dive dive, required int photoCount, required bool expanded, required VoidCallback onToggle}); static double extentOf(BuildContext context); }`. Title and subtitle text as the old `ExpansionTile` (one line each, ellipsized), a chevron (`Icons.expand_less` expanded, `Icons.expand_more` collapsed), wrapped in `Semantics(button: true, expanded: expanded)` and an `InkWell` calling `onToggle`. `extentOf` measures both lines with `TextPainter` at the theme's styles and `MediaQuery.textScalerOf(context)`, plus the vertical padding, floored at 48.
- Produces: `class TripGalleryJustifiedView extends ConsumerStatefulWidget { const TripGalleryJustifiedView({super.key, required String tripId, required Map<Dive, List<MediaItem>> mediaByDive}); }`. Sorts dives by `dateTime`; state `Set<String> _collapsed` of dive ids. Builds `MediaThumbnailWheelZoom(child: MediaThumbnailRowHeightBuilder(builder: (context, rowHeight) => JustifiedMediaScrollView(...)))` with `hasMore: false`, `onLoadMore: () {}`, `padding: const EdgeInsets.only(bottom: 16)`, and `sectionsFor` giving each dive `JustifiedSection(headerExtents: [TripGalleryDiveHeader.extentOf(context)], ratios: collapsed ? const [] : mediaLayoutRatios(items, learned))`. A tile is `GestureDetector(key: ValueKey(item.id), onTap: open TripPhotoViewerPage(tripId, initialMediaId: item.id) as today, child: MediaThumbnailTile(..., semanticsLabel: trips_gallery_thumbnail_photo or _video))`, wrapped in `Semantics(button: true)`.
- Consumes: nothing from Task 1.

- [ ] **Step 1: Write the failing view tests** (host at 800 x 900 unless noted, `mediaTestApp`, `FakeAspectCacheRepository`, items with stored `width`/`height`):
  - `lays photos out at their stored shapes`: a 4:3, a 3:4 and a 16:9 photo; each `MediaThumbnailTile`'s rect has `width / height` within 0.02 of its shape (last row excepted only if it stretched, so use enough photos to close the first row).
  - `a header per dive in date order`: two dives given out of order; header texts `Dive #3 - Blue Corner` above `Dive #4 - ...` by rect top.
  - `tapping a header collapses and expands its dive`: tap; that dive's tiles are gone, the other dive's remain, the chevron is `expand_more`; tap again restores the count.
  - `builds only near the viewport`: one dive with 2,000 photos; `find.byType(MediaThumbnailTile).evaluate().length` is under 200.
  - `the header fits at text scale 2 and phone width`: 360 wide, `MediaQuery(textScaler: TextScaler.linear(2))`, site name of 80 characters; `tester.takeException()` is null.
  - `a tile opens the trip viewer at that photo`: tap the second tile; `TripPhotoViewerPage` is pushed with that `initialMediaId`.
- [ ] **Step 2: Run** `flutter test test/features/trips/presentation/widgets/trip_gallery_justified_view_test.dart`; expect a compile failure.
- [ ] **Step 3: Implement** the header and the view, then make `TripGalleryPage` build `TripGalleryJustifiedView(tripId: tripId, mediaByDive: mediaByDive)` where it built `_GalleryContent`; the held-photos column and empty state stay.
- [ ] **Step 4: Update the page tests**: replace `uses GridView with 4 columns for thumbnails` with `shows the photos in the justified gallery` (finds one `JustifiedMediaScrollView`, no `GridView` of square tiles); keep the title, subtitle, unknown-site, orphan, missing and video tests (add the `mediaAspectCacheRepositoryProvider` override where a test now needs it).
- [ ] **Step 5: Run** both files; expect PASS.
- [ ] **Step 6: Commit** `feat(trips): show the trip gallery in justified rows`.

### Task 3: Justified Photos card strip

**Files:**
- Modify: `lib/features/trips/presentation/widgets/trip_photo_section.dart` (`_PhotoRow` becomes the block; delete `_PhotoThumbnail`, `_MoreIndicator`, `_maxVisibleThumbnails`)
- Test: update `test/features/trips/presentation/widgets/trip_photo_section_test.dart`

**Interfaces:**
- Consumes: `MediaMoreOverlay` (Task 1).
- Produces: `const double kTripPhotoStripRowHeight = 100;` and `const double kTripPhotoStripGap = 4;` (the site strip's values). `_PhotoRow` becomes a `ConsumerWidget` showing `JustifiedMediaBlock(ratios: mediaLayoutRatios(items, learned), rowHeight: kTripPhotoStripRowHeight, gap: kTripPhotoStripGap, maxRows: 1, ...)` over `preview.earliest(tripMediaPreviewLimit)`, then "View all" as today. Each cell is a `MediaThumbnailTile` (label `trips_photos_thumbnail_photo` / `_video`) tapping to `openGallery`; on the last tile shown, a `MediaMoreOverlay(count: preview.mediaCount - shown, semanticsLabel: trips_photos_moreIndicator_semanticLabel(...), onTap: () => openGallery(context))` when that count is above zero, where `shown` is the cell's index + 1. While `learned` is null, a `SizedBox(height: kTripPhotoStripRowHeight)`.

- [ ] **Step 1: Write the failing tests**, each hosting the card at a fixed width with stored 4:3 photos:
  - `one row of photos at their shapes` (900 wide, 6 previewed of 6): every tile's `width / height` is about 4:3 except the row-closing tile, and all tiles share one top.
  - `+N counts the trip past the tiles shown` (320 wide, 6 previewed of 40): shown is the tile count found; `find.text('+${40 - shown}')` finds one.
  - `no +N when the row shows the whole trip` (900 wide, 3 of 3): `find.byType(MediaMoreOverlay)` finds nothing.
  - `a tile and the +N open the gallery`: both taps call `onOpenGallery`.
  - Replace the old `shows +N indicator when more than 5 photos` and `the more tile counts the whole trip, not the preview` tests with the two above.
- [ ] **Step 2: Run** `flutter test test/features/trips/presentation/widgets/trip_photo_section_test.dart`; expect FAIL.
- [ ] **Step 3: Implement** the strip.
- [ ] **Step 4: Run** it plus `test/features/trips/presentation/widgets/trip_photo_section_lightroom_test.dart` and `test/features/trips/presentation/pages/trip_detail_page_photos_test.dart`; expect PASS.
- [ ] **Step 5: Commit** `feat(trips): show the Photos card strip in one justified row`.

### Task 4: Checks

- [ ] `dart format .`, `flutter analyze` (no issues), and the changed test files again by path. New files under `lib/` are checked by the pre-push hook's architecture guards.
