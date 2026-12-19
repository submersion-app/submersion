# Trim calculator: a level line on the side view

## Intent

The trim calculator's side view draws the diver tipped by the pitch the
calculator works out (feet down when feet-heavy, head down when head-heavy).
Nothing in the drawing stays horizontal, so the tilt can only be judged
against the card's edges. A level line gives the eye a fixed horizontal to
read the tip against. The behind view already has one; the side view should
match it.

## Goals

- The side view shows where level is, at every tilt, pose and screen width.
- It reads as the same mark as the behind view's level line.

## Non-goals

- No angle readout. The drawn tilt pictures the pull (10 degrees per kg m,
  capped at 20), not the angle a diver would settle at, so a number would
  claim more than the model knows.
- No change to the behind view, the chips, the drag targets or the summary a
  screen reader speaks.

## Anti-goals

- The line must never cover the diver, a chip or a chip's text.
- It must not turn with the diver.

## Approaches

| Approach | Trade-off |
| --- | --- |
| **One dashed level line through the pivot (chosen)** | Matches the behind view; the diver tips about the float point, so the line through it stays put and the tip reads at both ends. |
| Level line plus a line along the body, with the gap marked | Makes the angle stand out, but adds a second line to a figure already busy with chips and leaders. |
| Two level rails above and below the diver | Frames the diver, but hides where the pivot is and takes more room. |

Eric chose the single dashed line.

## Design

- `TrimFigurePainter` draws a dashed horizontal line through the float
  point's canvas position (`geometry.toCanvas(geometry.floatPoint)`, which
  the tilt never moves), across the full width of the canvas.
- It is painted first, in canvas space (not the tilted side space), so the
  diver, its gear, the leaders and the chips all paint over it.
- Style as the behind view's line: 1 logical pixel wide, 4 on and 4 off,
  in `ColorScheme.outlineVariant`, passed in as a new `levelColor`.
- It is always drawn, level or not: a level diver lies along it.

## Left to the builder

- Whether the dash constants are shared with the behind painter or
  repeated.
- Test shape: a painter or widget test that the line is horizontal through
  the float point at a non-zero tilt.
