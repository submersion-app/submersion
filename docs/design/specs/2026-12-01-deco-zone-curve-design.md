# Deco zone curve (design)

Issue #5275. Branch `github-issue-5275-deco-zone`.

## Why

MultiDeco reports the start of the deco zone in its plan report, a single
depth that is usually well below the first stop: the depth at which the
ascent starts to off-gas. Divers plan with it (where to slow down, where a
faster ascent still costs nothing). Submersion's VPM-B port already computes
it (`_calcStartOfDecoZone` in `lib/core/deco/vpm_b_algorithm.dart`) and
never shows it. The diver wants it on the profile graphs, planned and
logged, shown and hidden like every other line.

## What the deco zone is

At any instant, the deco zone depth is where the most loaded compartment is
exactly at ambient pressure: its helium plus nitrogen tension plus a
constant 102 mmHg (0.136 bar) for oxygen, CO2 and water vapour equals the
ambient pressure. Shallower than it, that compartment is supersaturated.
It is Erik Baker's definition (`CALC_START_OF_DECO_ZONE`, constant
`_constantPressureOtherGases` in our VPM-B port) and matches MultiDeco for
ZHL-C + GF and VPM-B plans alike. Gradient factors do not move it; only the
tissue loading does, so one function serves Bühlmann, VPM-B and loop dives.

```
decoZonePressureBar = max over compartments (pHe + pN2) + 0.136
decoZoneMeters      = environment.depthAtPressure(decoZonePressureBar)
```

The value is negative (above the surface) at the start of a dive and while
the tissues are still nearly at surface equilibrium. The line breaks
there, and the crossing test uses the value as it is.

It is a curve over the dive: it deepens on the descent and the bottom,
levels off shallower than the bottom (the mix's oxygen is not tissue gas),
and on the ascent the diver rises faster than the tissues unload and
crosses it. Through the deco the diver stays shallower than the curve.

## Goals

- A deco zone curve on the planner graph (live plan and bailout view;
  dashed, like its ceiling) and on the logged dive profile graph (detail, fullscreen, pinned
  strip, the planner's logged dive chart).
- An entry marker, a dot without text, where the final ascent enters the
  zone.
- The entry depth as a figure in the plan's deco schedule section, so the
  plan reads like MultiDeco's report.
- For a logged dive, the deco zone depth at the cursor in the Deco Status
  panel and the chart's readout, beside the ceiling.
- Show and hide it like the other lines: a toggle in the chart options'
  Decompression section, a synced per-diver default on the Default Visible
  Metrics page, a colour on the profile colours page, and an info sheet
  entry.

## Non-goals

- No new deco model; nothing about stops, ceilings or schedules changes.
- No deco zone on compare overlays, the Dive Lab chart, or other charts
  beyond those listed.
- No shading of the supersaturated side (the issue lists it as optional).
- No source toggle (Computer / Calculated): no computer logs it.
- Not on the printed slate (PDF) for now; the figure is on screen only.

## Anti-goals

- A deco zone on a no-stop dive. Every dive surfaces supersaturated, so the
  curve exists on a 6 m reef dive too, but there it reads as "am I in
  deco?". The toggle and the curve appear only on dives that owed deco.
- A second copy of the deco maths in the chart layer.
- Changing a planner figure to look safer or rounder; the number is the
  model's own. Any margin belongs in a setting the diver can see.

## Decisions

Made by the diver in the conversation:

- Shown and hidden like the other graph lines, with the same kind of saved
  setting, in the chart options' Decompression section.
- Baker's definition with the 102 mmHg of other gases.
- For logged dives as well as plans.

My calls, accepted by the diver with the approach:

- **Default off**, like TTS and Surface GF.
- **The planner follows the same setting.** The planner graph has no
  options menu, so it watches `profileLegendProvider`'s `showDecoZone`,
  which seeds from the saved default and carries a toggle made in the log
  while that provider is alive.
- **Only on dives that owed deco.** Planner: the plan's ceiling trace has a
  point above `PlanChartBackdropPainter.clearCeilingEpsilon` (the bailout
  view by its own trace). Logged dive: `ProfileAnalysis.hadDecoObligation`,
  the calculated definition Insights, the safety review and no-fly already
  use, so the chart and the "deco dive" figures never disagree; decided in
  `ProfileAnalysisService` before the computer-data overlay, because the
  curve itself is always the calculated one. Otherwise the curve, marker,
  toggle row, legend entry, readout row and figure are all absent.
- **The entry marker is the final ascent's entry**. A plan and a bailout
  know when the ascent starts: at the end of the last leg that holds or goes
  down at bottom depth. There it is the first crossing after that from at or
  below the curve to shallower than it; a diver already in the zone by then
  entered it before. A logged dive does not record that moment, so it is the
  last crossing at bottom depth or deeper, and with none that deep the
  deepest one. Bottom depth is `BottomTimeCalculator`'s ascent threshold (a
  third of the maximum depth, at least 6 m, at most 85 % of the maximum). A
  shallower leg of a plan is a stop the diver entered by hand. A long stop
  deeper than the threshold can still move the marker, on a logged dive or
  where the diver entered the stop by hand. The depth is interpolated
  linearly between the two samples either side.
  A yo-yo or multilevel dive skips its earlier,
  temporary crossings. The threshold is there because "stays in the zone
  until the surface", the rule first agreed, fails on a long oxygen stop.
  Replayed on 60 m / 22 min on trimix with 25 min of O2 at 6 m, the diver
  enters at 45.3 m, the tissues clear past them at 6 m, and they re-enter at
  5.1 m on the way up. The answer is 45.3 m.

## Approaches

1. **One shared function, fed from the existing tissue replays (chosen).**
   A core function computes the depth from tissue tensions and the dive
   environment. The planner's ceiling replay (`PlanEngine._ceilingTrace`)
   samples it alongside the ceiling into a new `PlanOutcome.decoZoneTrace`;
   the bailout solver's worst-case trace does the same. The dive log's
   `ProfileAnalysisService` builds a `decoZoneCurve` from the
   `DecoStatus.compartments` it already has per sample. The charts only
   draw.
2. **Compute in the chart layer.** The planner does not keep tissue states,
   so it would need a second replay, and the maths would live twice.
   Rejected.
3. **A session-only toggle with no saved default.** Skips the schema bump
   but breaks "same settings" as the other lines. Rejected.

## Design

### Core

- `lib/core/deco/deco_zone.dart`: `double decoZoneMeters(Iterable<
  TissueCompartment> compartments, DiveEnvironment environment)`, unclamped,
  plus the 0.136 bar constant (shared with, or checked against, the VPM-B
  port's `_constantPressureOtherGases` by a test).
- `DecoModel.decoZoneMeters(TissueState state)`, implemented through the
  shared function by `BuhlmannGf` (the model `PlanEngine` runs today) and
  by `VpmB`, so the engine stays model-agnostic.
- A pure helper `decoZoneEntry(samples)` for the final ascent's entry, used
  by both graphs and the plan figure. It lives beside `BottomTimeCalculator`
  in the dive log's domain services, whose threshold it uses.

### Planner

- `PlanOutcome.decoZoneTrace: List<DecoZoneSample>` (runtime, diver depth
  and zone depth), sampled in `_ceilingTrace` at the same instants as
  `ceilingTrace` and empty when no deco is owed, and
  `PlanOutcome.decoZoneEntryMeters` (null without deco), computed in the
  domain so every consumer reads one number.
- `BailoutOutcome.decoZoneTrace` and `decoZoneEntryMeters`, built the way
  `worstCaseCeilingTrace` builds the bailout ceiling. The bailout results
  section shows its figure too, since its graph shows the curve.
- Contingency outcomes carry the fields (they are `PlanOutcome`s) but
  their tables do not show the figure.
- `PlanCanvasSeries.decoZone` (canvas points) and the entry
  point, built in `plan_canvas_providers.dart` beside `ceiling`, for the
  live plan, the ghost preview and the bailout view.
- `PlanChartBackdropPainter` (or the series painter) draws a dashed line
  with `dashedPolyline`; the palette gains `decoZoneLine`. The entry marker
  is a small dot without text.
- The deco schedule section shows "Deco zone from 45 m" above the runtime
  table when the plan owes deco. Shown regardless of the graph toggle: it
  is a plan figure, like the first stop.

### Dive log

- `ProfileAnalysis.decoZoneCurve: List<double>` (unclamped meters per
  sample, empty when tissue loading is withheld), and
  `decoZoneEntry` computed once.
- Settings: `defaultShowDecoZone` (bool, default false) in `diver_tables`,
  `AppSettings`, the repository, the conflict catalogue, sync seeding, the
  Default Visible Metrics page; a profile colour column for the new
  `ProfileMetric.decoZone` with a palette swatch. Schema bump per the
  checklist: guarded helper, called from the upgrade rung and the
  before-open backstop, the exact-version tripwire test, the sync legacy
  seed and its test.
- `ProfileLegendState.showDecoZone` with `toggleDecoZone`, the
  Decompression section row after Ceiling, the active legend entry, the
  `hasDecoZone` legend config flag (curve present and dive owed deco).
- `DiveProfileChart` takes `decoZoneCurve` and draws a solid line (on this
  chart a dash means another source's overlay, #2228) plus the entry
  marker, passed from the host, panel, fullscreen,
  pinned strip (line only, no dot) and the planner's logged dive chart.
- The chart tooltip (while the line is on) and the dive page's Deco Status
  card (`CompactDecoStatusCard`) show "Deco zone" at the cursor, "-" while
  it is above the surface.
- `DiveTerm.decoZone` in the info sheet, listed in the profile info when
  the line is offered.

### Text

New strings in all 12 locales: the legend and toggle label, the readout
and panel label, the plan figure, the default-metric
setting, and the info term's label and body.
`docs/user/` gets a short paragraph where the ceiling line is described.

## Testing

- Core: a square air dive matches a hand calculation; a trimix dive's
  ascent entry lies within 1 m of the VPM-B port's `_calcStartOfDecoZone`
  for the same plan; surface equilibrium gives a negative depth; the entry
  helper on square, multilevel, yo-yo and no-crossing profiles.
- Planner: the trace has one point per ceiling point; a no-deco plan shows
  nothing; a CCR plan's curve follows the loop's inspired gas.
- Dive log: the curve's length matches the samples; the toggle seeds from
  the setting; no row on a no-deco dive; the migration and sync fallback.
- The range of divers: a 6 m reef dive (nothing shown), a 30 m air dive
  with a few minutes of deco, and a 100 m trimix dive with stops from 60 m,
  at phone and desktop widths.

## Left to the builder

- Exact colour of the new swatch and the line's dash pattern, from the
  UI conventions.
- Marker size.
- Whether the planner line lives in the backdrop or the series painter.
