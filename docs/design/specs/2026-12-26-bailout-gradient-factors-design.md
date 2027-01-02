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
- **A low above the high takes it along, and a high below the low brings it
  down**, in the settings dialog and in the plan's fields, so 100/100 can be
  entered in either order and raising the high again leaves the low where it
  was shown.
- **Never below the normal GF low:** the settings sliders and the plan's fields
  stop at it. A pair that ends up below it, because the normal GF low was raised
  later, is raised with it, and a note says from what to what.
- **What uses it:** everything sized from the bailout: its schedule, gas check
  and warnings, chart, deviations' bailout preview, headline figures in the
  Bailout view, the longest bottom time, and the slate. The loop plan does not
  change.
- **Where it shows:** the Bailout section and the slate name the pair the
  bailout was computed at. The chart's Bailout chip names it when it differs
  from the plan's.
- **Comparison with 100/100:** a switch at the bailout's stop table shows the
  table of the same dive's bailout at GF 100/100. Three figures head either
  table: first stop, time to 6 m (20 ft in feet), time to the surface. A stop
  held any deeper, such as 6.1 m in metres, counts towards that time.

## Resolution

`PlanEngineConfig.bailoutGfLow/High` are nullable: a plan's value, else the
diver's own pair, else null for the plan's GF. `bailoutGf` resolves both, and
`heldBailoutGf` keeps the result between the normal GF low and 100, low no
higher than high. The stored pair is left as the diver set it, and reaches the
config that way: raised to the GF low in Settings first, it would be less
conservative than asked for on a plan with a lower GF low of its own.

## Decisions

- **One planned bailout, and 100/100 as a table to compare.** Gas, warnings,
  chart and slate need one answer, the configurable pair. The reporter of #5924
  wants to see the 100/100 ascent beside it without touching the plan, so the
  switch changes the stop table and its figures alone. It is computed only while
  it is shown.
- **The comparison is its own worst case.** It is solved like any bailout, so it
  can fall on another moment of the dive than the planned one; the section then
  names that moment.
- **GF low no lower than the normal one.** The bailout would otherwise owe
  deeper stops than the loop dive it leaves, whose diver may already be above
  them. The high follows, since it cannot be below the low.
- **A plan with its GF high below its GF low is followed as it stands.** While
  nothing sets a pair for the bailout, it uses the plan's own. Applying the
  floor there would raise the high the diver asked for and shorten the ascent.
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
