# Press and sweep a media thumbnail to mark its moment on the profile

Date: 2026-11-29. Release: v1.8.7. Size: a small change.

## Intent

Hovering a media thumbnail in dive details moves the shared profile cursor to
the moment the photo or video was taken (issue #4524, PR #4526), so the pinned
profile strip shows where in the dive it was. A touch screen has no cursor, so
divers on a phone or tablet cannot reach that marker at all. This change gives
touch the same answer: press and hold a thumbnail to mark its moment, and
slide the finger across the grid to move the marker from photo to photo, just
as sweeping a mouse across the thumbnails does.

## Behaviour (decided)

- **Long press** on a thumbnail, outside selection mode, marks that item's
  moment on the profile, exactly as a hover does: the pinned strip, the full
  chart and the cards that follow the cursor all show it.
- **Dragging sweeps thumbnails**: the marker jumps to whichever thumbnail is
  under the finger. It does not scrub freely through the dive's time.
- **Off a photo the marker stays on the last one touched.** A gap between
  thumbnails, or the finger leaving the Media card, keeps the last photo's
  marker until the finger reaches another photo or lifts. No flicker.
- **Lifting the finger clears the marker**, as the mouse leaving does.
- An item with no place on the profile (a document, an unmatched photo, a
  capture time far outside the dive) marks nothing, as with hover; sweeping
  onto it clears the previous item's marker, as hovering it does.
- **Selection mode is unchanged**: there, long press and drag keeps
  range-selecting photos.
- A long press does not open the photo when the finger lifts.

## Approaches

- **A. An optional press-hover callback on the shared grid (chosen).**
  `DragSelectGridView` already wraps each cell in a gesture detector and
  already finds the cell under a finger by global position
  (`_indexAtPosition`, used by drag-select). Outside selection mode it
  registers long-press callbacks and reports the index under the finger as it
  moves, and null on lift. Smallest change; reuses tested hit-testing; grids
  that do not pass the callback are unaffected.
- **B. A gesture wrapper inside `DiveMediaSection`.** Leaves the shared
  widget alone, but duplicates the grid's hit-testing and puts a second
  long-press recognizer in competition with the grid's own.
- **C. Long press on each thumbnail.** A gesture owned by one tile cannot see
  its neighbours once the finger moves, so it ends up needing B's
  hit-testing anyway.

## Design

- `DragSelectGridView` gains `ValueChanged<int?>? onItemPressHover`. When it
  is set and the grid is not in selection mode, each cell's detector reports
  long-press start (its index), move (the index under the finger, sticky over
  gaps and outside the grid, so only a new index is reported) and end or
  cancel (null). A haptic tick (`HapticFeedback.selectionClick`) marks each
  new item, matching drag-select's feel. In selection mode the existing
  range-drag callbacks are used, unchanged.
- `DiveMediaSection` maps the index to its `MediaItem` and feeds it into the
  same `_onTileHover` funnel the mouse uses, so a press's enter is always
  followed by its leave, and a late mouse leave cannot clear a press (and the
  other way round). The cursor itself is still written only by
  `mediaHoverCursorHandler`; no chart or strip code changes.
- If the pressed grid is rebuilt mid-press (a sync, an unlink) or the section
  is disposed, the press reports its leave so the marker cannot be left set.

## Non-goals

- Free scrubbing through the dive by dragging (rejected for sweeping).
- Auto-scrolling the page while sweeping, or any change to the pinned strip,
  the chart, the photo viewer, or the other grids that use
  `DragSelectGridView` (the site attachments and photo picker pass no
  callback).

## Left to the builder

- Test seams: widget tests for the grid gesture (start, sweep across cells,
  sticky over a gap, lift, selection mode untouched) and for the dive-detail
  wiring (a press moves the profile cursor, a lift clears it).

## Follow-up: a steady Deco Status card (decided during the build)

Measuring the after screenshots showed the Deco Status card, which sits
above the Media card, grows a row of chips per deco stop at the cursor's
moment. Every cursor driver (scrub, hover, press) resized it, so the
thumbnails jumped under the finger mid-sweep (24 px for one stop; far more
on a dive with stops from 40 m), and a mouse could bounce between a deco
and a no-deco photo as the layout moved under it.

Options weighed: reserve the card's tallest moment in the dive (chosen);
one sideways-scrolling line of stops (later stops out of sight); the first
stop plus a count (most stops reduced to a number).

Design: `CompactDecoStatusCard` takes every moment of the dive
(`diveStatuses`, the analysis's deco statuses) and keeps its stop row at
least as tall as the tallest any of the dive's distinct stop lists wraps to
at the card's width. Neither the longest list nor the most characters will
do: chips never split, so a shorter list of wider chips can need more lines.
Each list is laid out as the row's `Wrap` lays it (`wrapHeight` in
`deco_stop_reserve.dart`), from chip sizes measured with `TextPainter` as
`Text` renders them there: the effective style, Bold Text and the
text-spacing overrides, text scale, locale and height behaviour, with a
chip's text wrapping inside it when it is wider than the line. Sizes are
cached per dive and per look (a record compared by value) and heights per
width. The minimum height comes from `ReservedHeight`, a render object
rather than a `LayoutBuilder`, because the wide page shares card heights
through an `IntrinsicHeight` row that asks for intrinsic sizes.

Every stop stays readable at every moment, a no-deco dive is unchanged, and
a deco dive shows blank space at its no-deco moments. The metric labels
stay on one line, as their values do, so NDL becoming Ceiling cannot add a
line either. The card's ceiling and stop depths follow the diver's depth
unit (found in review; they were always metres).
