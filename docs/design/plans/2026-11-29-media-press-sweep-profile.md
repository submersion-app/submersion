# Press and Sweep a Media Thumbnail on the Profile: Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task (inline, in this session). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A touch long press on a dive-detail media thumbnail marks its moment on the profile, and sweeping the finger moves the mark from thumbnail to thumbnail, as mouse hover does (issue #5217).

**Architecture:** `DragSelectGridView` gains an optional `onItemPressHover` callback, served by an inner touch-only long-press detector outside selection mode. `DiveMediaSection` turns the index into its `MediaItem` and feeds it through the `_onTileHover` funnel the mouse already uses, so `mediaHoverCursorHandler` and every profile surface stay unchanged.

**Tech Stack:** Flutter gestures (`GestureDetector`, `supportedDevices`), Riverpod (unchanged), flutter_test.

**Spec:** `docs/design/specs/2026-11-29-media-press-sweep-profile-design.md`

## Global Constraints

- Touch and stylus only. A mouse keeps today's behaviour exactly (hover marks; a held click still opens the photo on release).
- Selection mode is untouched: long press there still anchors a range drag.
- Sticky: a gap or a point outside the grid reports nothing new; only a different index is reported.
- Lift and pointer cancel both end the press with null. A press must always end with null, including when the grid is disposed mid-press.
- `HapticFeedback.selectionClick()` on each newly reported index (the start included).
- Grids that pass no callback (`site_attachment_groups.dart`, `photo_picker_grid.dart`) register no extra recognizer.
- No em-dashes; no new colour, spacing or text literals.

## Review Focus

1. **Grid rebuilt mid-press with fewer items** (an unlink or sync during the hold): the section must end the press for the item it reported, not re-resolve a stale index. Test in Task 2.
2. **Grid disposed mid-press** (the Media card leaves the tree): the null still arrives, after the frame. Test in Task 1.
3. **Pointer cancel after acceptance** (the OS steals the touch): must end with null like a lift. Test in Task 1.
4. **Mouse held on a thumbnail:** must still open the photo on release, with no press report. Test in Task 1.
5. **Page scroll that starts on a thumbnail** (finger moves before the long-press timeout): it scrolls, with no press report. Flutter's long-press slop rejection covers this; test in Task 1.

---

### Task 1: Press-hover on `DragSelectGridView`

**Files:**
- Modify: `lib/shared/widgets/drag_select_grid_view.dart` (new field, state, per-cell inner detector, dispose)
- Test: `test/shared/widgets/drag_select_grid_view_test.dart` (new group `press hover`)

**Interfaces:**
- Produces: `final ValueChanged<int?>? onItemPressHover;` on `DragSelectGridView` (constructor param `this.onItemPressHover`). Called with the index under a touch long press when it starts, with each different index the finger moves onto, and with null when the finger lifts, the pointer is cancelled, or the grid is disposed mid-press (that last one deferred with `addPostFrameCallback`, as `MediaHoverRegion` does). Never called in selection mode or for a mouse.

- [ ] **Step 1: Write the failing tests** in a new `group('press hover', ...)`. Extend `buildTestGrid` with `ValueChanged<int?>? onItemPressHover` and `ValueChanged<int>? onItemTap`. Twelve items, four per row as today.
  - `'a touch long press reports the item, sweeping reports each new item, lifting reports null'`: `startGesture(center of item_1)`, pump `kLongPressTimeout + 100ms`, `moveTo(center of item_2)`, `moveTo(center of item_6)`, `up()`. Expect `reported == [1, 2, 6, null]` and `onItemTap` never called.
  - `'moving over a gap or off the grid reports nothing new'`: press item_0, move to the midpoint between item_0 and item_1's rects (the 4 px gap), then to `Offset(799, 599)`, then lift. Expect `[0, null]`.
  - `'a cancelled pointer ends the press with null'`: press item_3, after acceptance `gesture.cancel()`. Expect `[3, null]`.
  - `'disposing the grid mid-press reports null after the frame'`: press item_0, `pumpWidget(const SizedBox())`, expect `[0]`, `pump()`, expect `[0, null]`.
  - `'a mouse hold still taps and reports no press'`: `startGesture(..., kind: PointerDeviceKind.mouse)`, hold past the timeout, `up()`. Expect `reported` empty and `onItemTap` called with that index.
  - `'a drag that starts on an item before the timeout reports nothing'`: start on item_0, immediately `moveBy(Offset(0, 40))`, pump past the timeout, `up()`. Expect `reported` empty.
  - `'selection mode keeps range-selecting and reports no press'`: `startInSelectionMode: true`, press item_0, move to item_2, lift. Expect `reported` empty and the last `onSelectionChanged` value `{0, 1, 2}`.

- [ ] **Step 2: Run to verify they fail**

Run: `flutter test test/shared/widgets/drag_select_grid_view_test.dart`
Expected: compile error (`onItemPressHover` is not a parameter).

- [ ] **Step 3: Implement.** Add the field and doc comment (update the class doc: outside selection mode a touch long press is reported through `onItemPressHover` when given, so a hold no longer taps for touch). State: `int? _pressIndex`. In the item builder, when `!_isSelectionMode && widget.onItemPressHover != null`, wrap the item builder's child in an inner `GestureDetector(supportedDevices: const {PointerDeviceKind.touch, PointerDeviceKind.stylus, PointerDeviceKind.invertedStylus, PointerDeviceKind.unknown}, onLongPressStart: (_) => _pressMoved(index), onLongPressMoveUpdate: (d) => _pressMoved(_indexAtPosition(d.globalPosition)), onLongPressEnd: (_) => _pressEnded(), onLongPressCancel: _pressEnded)`. `_pressMoved(int? i)`: ignore null or `i == _pressIndex`; else set, `HapticFeedback.selectionClick()`, report. `_pressEnded()`: if `_pressIndex == null` return; clear; report null. In `dispose`, if `_pressIndex != null`, capture the callback and report null in a post-frame callback.

- [ ] **Step 4: Run to verify they pass**

Run: `flutter test test/shared/widgets/drag_select_grid_view_test.dart`
Expected: all pass, the existing groups included.

- [ ] **Step 5: Commit**

```bash
git add lib/shared/widgets/drag_select_grid_view.dart test/shared/widgets/drag_select_grid_view_test.dart
git commit -m "feat(media): report a touch long press and sweep on the drag-select grid"
```

### Task 2: `DiveMediaSection` feeds the press into the hover funnel

**Files:**
- Modify: `lib/features/media/presentation/widgets/dive_media_section.dart` (state `_pressedItem`, `_onPressHover`, pass `onItemPressHover`, update the `onHoverMedia` doc)
- Create: `test/features/media/presentation/widgets/dive_media_section_press_test.dart` (host copied from `dive_media_section_hover_test.dart`: `_mediaProvider`, `host`, `thumbnails()`)

**Interfaces:**
- Consumes: `DragSelectGridView.onItemPressHover` (Task 1).
- Produces: no new public API. `onHoverMedia` now also hears touch presses, with the same contract (every item followed by a null before the next; the last call names what is marked now). Its doc's "Touch never hovers" becomes a sentence on the long press.

- [ ] **Step 1: Write the failing tests** (touch gestures via `tester.startGesture`, pump `kLongPressTimeout + 100ms` to accept):
  - `'a long press reports the item and lifting reports null'`: items a, b. Expect `[a, null]`.
  - `'sweeping to the next thumbnail ends the first before reporting the next'`: press a, move to b, lift. Expect `[a, null, b, null]`.
  - `'unlinking the pressed item mid-press still ends on null'`: press b (of a, b), set `_mediaProvider` to `[a]`, pump, lift. Expect the list to end `null` and contain no a after the last b.
  - `'without the callback a press reports nothing and opens nothing'`: `onHoverMedia: null`, press and lift; expect no exception and no `PhotoViewerPage`.

- [ ] **Step 2: Run to verify they fail**

Run: `flutter test test/features/media/presentation/widgets/dive_media_section_press_test.dart`
Expected: FAIL, nothing reported.

- [ ] **Step 3: Implement** `void _onPressHover(List<MediaItem> media, int? index)`: on an index in range, `_pressedItem = media[index]` and `_onTileHover(_pressedItem!, true)`; on null (or out of range), end the held `_pressedItem` with `_onTileHover(item, false)` and clear it. Pass `onItemPressHover: widget.onHoverMedia == null ? null : (i) => _onPressHover(media, i)` to the grid, so a section with no listener registers no recognizer.

- [ ] **Step 4: Run to verify they pass**, together with the hover test

Run: `flutter test test/features/media/presentation/widgets/dive_media_section_press_test.dart test/features/media/presentation/widgets/dive_media_section_hover_test.dart`
Expected: all pass.

- [ ] **Step 5: Commit**

```bash
git add lib/features/media/presentation/widgets/dive_media_section.dart test/features/media/presentation/widgets/dive_media_section_press_test.dart
git commit -m "feat(media): mark a pressed thumbnail's moment on the dive profile"
```

### Task 3: End to end on the dive detail page

**Files:**
- Modify: `test/features/dive_log/presentation/pages/dive_detail_media_hover_page_test.dart` (one new test using the existing `pumpPage`)

- [ ] **Step 1: Write the test** `'a touch long press on a thumbnail puts the pinned strip\'s cursor and tooltip on its moment, and lifting clears them'`: scroll as the hover test does, touch-press the thumbnail, pump past the timeout. Expect the dive's profile cursor (as the hover test reads it) at the index for 1200 s and `PinnedStripTooltip` found; `up()`, pump, expect the cursor cleared and the tooltip gone.

- [ ] **Step 2: Run**

Run: `flutter test test/features/dive_log/presentation/pages/dive_detail_media_hover_page_test.dart`
Expected: PASS (Tasks 1 and 2 already wire it; a failure here means the page needs wiring, which the spec says it does not).

- [ ] **Step 3: Format, analyze, commit**

```bash
dart format lib/shared/widgets/drag_select_grid_view.dart lib/features/media/presentation/widgets/dive_media_section.dart test/shared/widgets/drag_select_grid_view_test.dart test/features/media/presentation/widgets/dive_media_section_press_test.dart test/features/dive_log/presentation/pages/dive_detail_media_hover_page_test.dart
flutter analyze
git add test/features/dive_log/presentation/pages/dive_detail_media_hover_page_test.dart
git commit -m "test(dive-log): a touch press marks a thumbnail's moment on the pinned strip"
```

### Task 4: After screenshots and cleanup

- [ ] Re-run the throwaway golden with `--dart-define=SHOT=after`, copy `after-held-first.png`, `after-swept-third.png` and `after-lifted.png` to the scratchpad as `02..04-dive-detail-press-*-phone.png`, then delete `test/features/dive_log/presentation/pages/zz_press_shot_scratch_test.dart` and its `goldens/` (and any `failures/`). Confirm with `git status --porcelain` that neither is tracked or left behind.
