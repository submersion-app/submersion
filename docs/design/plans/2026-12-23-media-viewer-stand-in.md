# Media Viewer Stand-in Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline in one session. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** While a photo in the full-size viewer loads, show its thumbnail scaled up in place, then swap in the full image.

**Architecture:** `MediaTileImageMemo` learns to find a row's largest decoded thumbnail at any width. A new widget, `MediaViewerPhoto`, stacks that thumbnail (or one it asks for) under the full `MediaItemView` and drops it when the full image reports ready or failed. Both viewers use it for photos. `MediaItemView` itself does not change.

**Tech Stack:** Flutter, Riverpod, flutter_test.

**Spec:** `docs/design/specs/2026-12-23-media-viewer-stand-in-design.md` (issue #3338)

## Global Constraints

- One photo prebuilt either side; no change to `allowImplicitScrolling`.
- No fade between the thumbnail and the full image.
- Videos, documents and orphaned rows get no stand-in.
- The full image never waits on the thumbnail; its request starts first.
- `onImageSize` comes from the full image only.
- No file grows past 800 lines (`site_media_viewer_page.dart` is at 800 now; `media_viewer_page.dart` is at 803 and gains one import only).
- No em-dashes in code, comments or commits. No attribution lines.
- Run only the test files named here, by path.

## Review Focus

- The list shifts under a page (Unlink, a delete elsewhere): the new photo shows its own thumbnail, never the previous one's. (Task 2)
- A page is swiped away before its thumbnail arrives: nothing throws. (Task 2)
- A thumbnail request that is itself still fetching: its hidden tile takes no taps and is not read out. (Task 2)
- A tall portrait photo with a small thumbnail: the thumbnail fills the same rectangle the full image will, so nothing jumps. (Task 2)
- A colour adjustment saved on the row: the stand-in is drawn with it. (Task 2)

## Files

| File | Change |
| --- | --- |
| `lib/features/media/presentation/providers/media_tile_image_memo.dart` | Add `cachedThumbnail` |
| `lib/features/media/presentation/widgets/media_viewer_photo.dart` | New: `MediaViewerPhoto` |
| `lib/features/media/presentation/pages/media_viewer_page.dart` | Import |
| `lib/features/media/presentation/pages/media_viewer_gallery.dart` | `_PhotoItem` uses it |
| `lib/features/media/presentation/pages/site_media_viewer_page.dart` | Photos use it |
| `test/features/media/presentation/providers/media_tile_image_memo_test.dart` | Extend |
| `test/features/media/presentation/widgets/media_viewer_photo_test.dart` | New |
| `test/features/media/presentation/pages/media_viewer_page_test.dart` | Extend |
| `test/features/media/presentation/pages/site_media_viewer_page_test.dart` | Extend |

---

### Task 1: Find a thumbnail at any width

**Interfaces:**
- Produces: `ImageProvider? MediaTileImageMemo.cachedThumbnail(MediaItem item)`

- [ ] **Step 1: Write failing tests** in the memo test, using its `item`, `seed` and `fileNamed` helpers:
  - `cachedThumbnail finds a decoded thumbnail whatever its width`: remember at 600, seed 600, `expect(memo.cachedThumbnail(item('m1')), MediaTileImageMemo.providerFor(file, 600))`
  - `cachedThumbnail prefers the largest still in memory`: remember 200, 600 and 1200, seed 200 and 600 only, expect the 600 provider
  - `cachedThumbnail ignores a full-size image`: remember and seed with `thumbnail: false, longEdge: true`, expect null
  - `cachedThumbnail ignores a row pointing somewhere else now`: remember with one `localPath`, ask with another, expect null
  - `cachedThumbnail offers nothing for a row it has not seen`: expect null
- [ ] **Step 2:** `flutter test test/features/media/presentation/providers/media_tile_image_memo_test.dart`. Expected: compile failure, `cachedThumbnail` not defined.
- [ ] **Step 3: Implement** `cachedThumbnail`. Share the "in memory with pixels" check with `cachedProvider` through one private helper rather than copying it.
- [ ] **Step 4:** Same command. Expected: all pass.
- [ ] **Step 5:** Commit `feat(media): find a decoded thumbnail at any size`.

### Task 2: The viewer photo widget

**Interfaces:**
- Consumes: `cachedThumbnail` from Task 1; `MediaItemView`'s `onImageReady`, `onImageFailed` and `onImageSize`; `ColorCorrected`.
- Produces: `MediaViewerPhoto({required MediaItem item, ValueChanged<Size>? onImageSize})`, a `ConsumerStatefulWidget` whose constructor passes `key: ValueKey(item.id)` to super, so another photo always starts afresh. Also `const Size kViewerStandInTarget = Size(400, 400)`, the size a lookup asks for.

Behaviour the tests pin, in order:

1. Builds a `Stack(fit: StackFit.expand)` of the stand-in, then `MediaItemView(item, fit: BoxFit.contain, showAccessActions: true)`.
2. First build: `cachedThumbnail(item)`. A hit draws `Image(fit: BoxFit.contain)` inside `ColorCorrected`.
3. A miss: `await WidgetsBinding.instance.endOfFrame`, then, if still mounted and the full image has neither shown nor failed, a `MediaItemView(thumbnail: true, targetSize: kViewerStandInTarget, fit: BoxFit.contain)` at opacity 0 until its own `onImageReady`. `endOfFrame` resumes after that frame's post-frame callbacks, which is where a full image already in memory reports ready.
4. `onImageReady` or `onImageFailed` from the full view removes the stand-in for good.
5. The stand-in is wrapped in `IgnorePointer` and `ExcludeSemantics`, and carries `ValueKey('viewer_stand_in')`.

- [ ] **Step 1: Write failing tests** in `media_viewer_photo_test.dart`. Use a local `MediaSourceResolver` whose `resolve` and `resolveThumbnail` each return a per-item `Completer` and count their calls. Real decodes run under `tester.runAsync`, as in `media_item_view_ready_reports_test.dart`; clear the image cache in `tearDown`. Finder: `standIn = find.byKey(const ValueKey('viewer_stand_in'))`.
  - `a thumbnail in memory shows on the first frame`: draw a 200-point tile first, unmount it, pump the photo with the full image held. After one pump `standIn` holds a `RawImage` with a non-null image, and thumbnail calls did not increase.
  - `with none in memory it asks for one, unseen until decoded`: full held. After one pump, thumbnail calls are 1 and the opacity is 0. After completing it with PNG bytes, the opacity is 1.
  - `the full image replaces the stand-in`: complete the full image, expect `standIn` to find nothing and one `RawImage` left.
  - `a full image already in memory asks for no thumbnail`: show a file-backed photo, unmount, pump it again, expect no new thumbnail call.
  - `a thumbnail that cannot be had leaves the page black`: complete it with `UnavailableData(kind: UnavailableKind.notFound)`, expect opacity 0.
  - `a full image that cannot be had shows its message alone`: complete the full with `notFound`, expect `standIn` to find nothing and one `UnavailableMediaPlaceholder`.
  - `an orphaned row, a video and a document get no stand-in`: thumbnail calls stay 0.
  - `only the full image reports a size`: thumbnail 40x30, full 120x90, expect sizes `[Size(120, 90)]`.
  - `the stand-in fills the rectangle the full image will`: thumbnail 30x90, full 300x900 in an 800x600 box, compare `applyBoxFit`'s destination for both `RawImage` sizes, expect equal.
  - `another photo on the same page starts afresh`: show `a` with its thumbnail, swap the item to `b` with everything held, expect no `RawImage` with an image.
  - `a page gone before its thumbnail arrives does not throw`: unmount with both held, complete both, expect `tester.takeException()` to be null.
  - `the hidden thumbnail takes no taps and is not read out`: complete the thumbnail with `UnavailableKind.stillFetching`, tap the centre, expect thumbnail calls still 1 and no semantics label from under `standIn`.
  - `the stand-in is drawn with the row's colour adjustment`: expect a `ColorCorrected` under `standIn` whose `item` is the one passed in.
- [ ] **Step 2:** `flutter test test/features/media/presentation/widgets/media_viewer_photo_test.dart`. Expected: compile failure, no such file.
- [ ] **Step 3: Implement** `MediaViewerPhoto`.
- [ ] **Step 4:** Same command. Expected: all pass.
- [ ] **Step 5:** Commit `feat(media): show a photo's thumbnail while its full image loads`.

### Task 3: Use it in both viewers

**Interfaces:**
- Consumes: `MediaViewerPhoto` from Task 2.

- [ ] **Step 1: Before screenshots.** A throwaway, uncommitted golden test under `test/_pr_shots/` draws each viewer with the full image held and the thumbnail available, light and dark, phone and desktop widths.
- [ ] **Step 2: Write failing tests**, one in each viewer's page test, using that file's own helpers:
  - `a photo still loading shows its thumbnail`: full image held, thumbnail served, expect the `viewer_stand_in` key on the current page.
  - In the site viewer only, `a video keeps its poster and gets no stand-in`.
- [ ] **Step 3:** Run both files by path. Expected: the new tests fail with no `viewer_stand_in` found.
- [ ] **Step 4: Wire it in.** In `_PhotoItem`, replace the `MediaItemView` with `MediaViewerPhoto(item: drawn, onImageSize: ...)`. In the site viewer, photos use `MediaViewerPhoto(item: item)` and videos keep `MediaItemView` with `thumbnail: true`. Shorten a comment there to stay within 800 lines.
- [ ] **Step 5:** Run both files again. Expected: all pass. An existing test that counts `MediaItemView`s may need a narrower finder; change the finder, not what it proves.
- [ ] **Step 6:** `dart format .` and `flutter analyze`. Expected: no changes, no issues.
- [ ] **Step 7:** After screenshots, same scenes. Delete `test/_pr_shots/`.
- [ ] **Step 8:** Commit `feat(media): use the thumbnail stand-in in both photo viewers`.
