# Dive list: scrub the mini profile, and show the shared cursor on it

Date: 2026-11-29. Release: v1.8.7.

**Revised 2026-11-29, after review:** the mini profile is display-only. It
shows the dot wherever the detail charts are scrubbed, but takes no input of
its own: hovering or dragging it moves nothing. The sections below describe
the original two-way design; where they disagree with this note, this note
wins. The bridge is one-way (detail cursor to list dot) and clears the dot
when the detail page goes away.

## Intent

A convenience: the dive list's mini profile becomes one more place that shows,
and sets, where the diver has scrubbed to. Scrubbing it moves the shared
profile cursor, so the dive detail charts and cards follow; scrubbing the
detail charts shows a marker on that dive's mini profile in the list.

## Goals

- Hover (mouse) or a sideways drag (touch) on a row's mini profile scrubs it,
  drawing a marker on that mini profile.
- When that dive is open in the detail pane, every view that follows the
  shared cursor (full chart, pinned strip, Cylinders, Buoyancy, deco and SAC
  sections, the pop-out) follows the list scrub.
- Scrubbing any of those detail views draws the marker on the open dive's row
  in the list.

## Non-goals

- No value readout or tooltip on the mini profile. The marker alone.
- The cursor stays transient, as today: lifting the finger or moving the mouse
  away clears it. Nothing is persisted.
- Scrubbing a row does not open or select that dive.

## Anti-goals

- Tapping or clicking a row must still open the dive, and vertical drags must
  still scroll the list.
- No extra loading per row: hovering across a long list (15,000 dives) must
  not fetch full profiles.
- A list card's repaint must stay cheap: a moving marker redraws only itself,
  never the curve or the card.

## Approaches

1. **Seconds bridge (chosen).** A small app-wide value holds the dive being
   scrubbed from the list and the time in seconds. The mini profile writes it
   while scrubbed and draws its marker from it. The dive detail view, which
   knows the series its chart draws, bridges that value to and from the shared
   sample-index cursor (`profileTrackingIndexProvider`), the same way
   `PopOutCursorBridge` shares the cursor with the pop-out. Works on any row,
   adds no loading.
2. **Full samples per row.** Each mini profile reads its dive's chart series so
   it can use sample indexes directly. Simpler wiring, but hovering across rows
   loads full profiles one after another. Rejected for long logs.
3. **Seconds-based shared cursor everywhere.** Cleanest long term, but rewrites
   about 15 readers of the index cursor. Too much risk for a convenience.

Seconds are the shared unit because the list's mini profile is a downsampled
summary (`getBatchProfileSummaries`, 120 samples, merged across sources), so
its indexes never match the detail chart's.

## Behaviour

- **Desktop:** hovering the mini profile scrubs; leaving clears. Click opens
  the dive as before.
- **Touch:** a horizontal drag on the mini profile scrubs; lifting clears. Tap
  opens; vertical drag scrolls the list.
- **Marker:** a dot only (no vertical line), on the curve at that time's
  depth, in the row's accent colour.
- **Detail follows** only when the scrubbed row is the dive open in the detail
  pane. Other rows show only their own marker. On a phone (list only) the
  marker shows while the finger is down.
- **No samples** (the estimated outline): not scrubbable, no marker.

## Builder's calls

- Where the bridge sits: at the dive detail level, so it keeps working while
  the full chart has scrolled away behind the pinned strip.
- Seconds from the list land on the detail chart's nearest sample; that
  landing must not be echoed back so the list marker jumps (the pop-out bridge
  guards the same way).
- Marker placement maths (x to seconds over the mini chart's time domain,
  depth interpolation for the dot), the dot's size and outline so it reads on
  the fill and on photo or map card backgrounds, and the paint layer.
