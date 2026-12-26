# Gradient factors for the open-circuit bailout

Issue: #5924

## Problem

The planner computes a loop plan's open-circuit bailout at the plan's own
gradient factors. Many technical divers size bailout gas on a more aggressive
emergency schedule, often GF 100/100. Seeing one meant changing the GF of the
whole plan, which changes the loop schedule too, and changing it back.

## Behaviour

- **Settings, Decompression, "GF for bailout":** the same as the normal GF
  (default), or a pair of its own, prefilled with 100/100. Switching back keeps
  the pair.
- **Plan, Decompression section, loop modes only:** Bailout GF Low and High.
  Empty follows Settings, which itself may follow the plan's GF; the hint shows
  the value that applies.
- **What uses it:** everything sized from the bailout: its schedule, gas check
  and warnings, chart, deviations' bailout preview, headline figures in the
  Bailout view, the longest bottom time, and the slate. The loop plan does not
  change.
- **Where it shows:** the Bailout section and the slate name the pair the
  bailout was computed at. The chart's Bailout chip names it when it differs
  from the plan's.

## Resolution

`PlanEngineConfig.bailoutGfLow/High` are nullable: a plan's value, else the
diver's own pair, else null for the plan's GF. `bailoutGf` resolves both.

## Decisions

- **One bailout, not two side by side.** The issue asked for a second schedule
  at a fixed 100/100. A configurable pair covers that and other values with the
  same mechanism as the normal GF. The direct comparison is given up; it can
  follow if asked for.
- **Default is the normal GF, not 100/100.** An existing plan's bailout and gas
  warnings must not become less strict on upgrade.
- **Each field falls back on its own**, like the normal GF. Setting only one
  can leave the low above the high; the low is then held to the high, the more
  conservative reading.
- **The seed of a repetitive dive is re-anchored.** `seededTissueState` anchors
  GF low at the plan's pair. The tissues are the same at any GF, but the anchor
  is a depth that depends on GF low, so the bailout would otherwise be held to
  the plan's deeper first stop.
- **The ceiling before the failure uses the bailout pair too.** The Bailout view
  draws one ceiling trace, and its two halves should not jump at the failure.
- **The sync floor does not move.** The columns are additive with defaults that
  mean today's behaviour, as for the setpoint stages of #5923.
