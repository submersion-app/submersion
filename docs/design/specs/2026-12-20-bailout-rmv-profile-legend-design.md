# Bailout breathing-rate phases on the profile line, with a legend

Issue: #5965. Follows #5646, which added the phases as a band along the bottom
of the chart.

## Problem

In the planner's Bailout view, an 8 px band along the bottom edge of the
profile chart colours the bailout's breathing-rate phases (problem solving,
hypercapnia, stressed, deco) from the worst-case point to the surface. Nothing
says what the band is: there is no legend, and the phase name and rate only
appear in the scrub readout while the cursor is over the chart.

## What the chart already shows

In Bailout view the chart series is the bailout profile itself
(`buildBailoutCanvasSeries`): the dive up to the worst-case point, then the
open-circuit emergency ascent to the surface, with the bailout's own ceiling
and stops. The phases (`series.rmvBands`) cover exactly that ascent on the
same time axis. Colouring the line from the worst-case point on therefore
marks the stretch the rates apply to, and nothing else.

## Design

1. **Coloured profile line.** `PlanChartSeriesPainter` draws the profile line
   as today, then draws each phase's stretch of it again in the phase colour.
   The stretches come from a pure function, `rmvProfileRuns(profile, bands)`
   in `plan_rmv_bands.dart`: for each band, the profile points inside it plus
   points interpolated at its start and end, so a phase boundary falls where
   the rate changes even between two profile points. Runs use butt caps so
   neighbouring colours meet without overlapping; the base line's round caps
   and joins stay underneath.
2. **Legend.** A new `PlanRmvLegend` widget (`plan_rmv_legend.dart`) reads
   `planCanvasSeriesProvider` and lists each phase and rate once, in order: a
   colour dot, the phase name and its rate through `units.formatRmv` (the
   active diver's units, at the same precision as the scrub readout). It is a `Wrap`, so it breaks onto a second line on a
   narrow phone. With no phases it renders nothing, so it only ever shows in
   Bailout view of a CCR plan.
3. **Placement.** Outside the chart, directly under it, so the chart geometry
   and the controls laid over it are untouched:
   - wide layout: between the chart and the status chips;
   - phone: between the chart and the tab content, not on the chart, where
     the contingency and Bailout chips already sit along the bottom edge;
   - full-screen chart: under the chart.
   Not shown while a logged dive is viewed instead of the plan.
4. **Band removed.** `PlanRmvBandPainter`, its height logic and its layer in
   `PlanProfileChart` go away. The screen-reader label that layer carried is
   not needed: the legend's text reads the same phases and rates.
5. **Colours.** The phase colours stay the fixed data hues from #5646
   (`AppColors.trimix`, `error`, `warning`, `success`), in a palette method
   `rmvColor(kind)` shared by painter and legend. As a 2.6 px line they must
   reach the 3:1 graphics contrast against the chart backdrop and against the
   profile fill they border, taken where its gradient is densest (the foot of
   the plot, which a phase starting at depth runs over). Amber and green do
   not on a light theme, so each hue goes through `legibleHueOn` against the
   backdrop and then the deepest fill; it keeps hue and saturation and changes
   lightness only as far as needed. The fill is a primary tint of the
   backdrop, so both walks pull the same way and the second keeps what the
   first won.
6. **Docs.** `docs/user/planning.md` describes the coloured line and the
   legend instead of the band.

## Decisions

| Question | Chosen | Rejected | Why |
| --- | --- | --- | --- |
| Where do the phases show? | On the profile line from the worst-case point | Keep the band, add a legend | The line is the bailout ascent the rates apply to; a separate band repeats the time axis and needs explaining itself. |
| Line or fill? | Line only | Tint the fill under the line by phase | The fill already carries the deco ceiling and hover shading; a coloured line is enough and stays readable. |
| Legend inside the chart or outside? | Outside, under it | Inside the plot, bottom left | On a phone the contingency and Bailout chips cover the chart's bottom edge, and the top corners hold the readouts. Outside, nothing overlaps and the geometry stays the same. |
| Rate per entry or unit once? | Each entry `Phase rate unit` via `formatRmv` | One unit at the end | Reuses the existing `plannerCanvas_scrub_rmv` text and the formatter, no new strings; reads the same as the scrub readout. |
| Same phase twice? | One entry per phase and rate | One entry per phase | A problem-solving hold that outlasts the hypercapnia phase changes rate part-way (`bailoutRmvSpans`), so one phase can carry two rates; listing only the first would misstate the second. |
| Phase with no duration | Left out of line and legend | Shown with 0 width | Nothing to colour, and a legend entry for it would point at nothing. |
| Contrast of amber and green on light | `legibleHueOn` against the backdrop and the deepest profile fill | Keep the hues; a fixed darker shade; the backdrop alone | A thin line needs 3:1 (`ui-conventions.md`); the 8 px band got away with less. The helper adapts to every preset instead of one tuned shade. Against the backdrop alone, Console light's amber read about 2.3:1 on the fill near maximum depth. |
| Precision of the rate | `formatRmv` default (one decimal for litres) | Whole numbers | The scrub readout and the settings print the same figure, so the legend matches what the diver reads elsewhere. |
| Colour-blind divers | Names in the legend, scrub readout and order | Patterns or dashes per phase | The phases always run in the same order and the readout names each one; dashes would read as a ghost or source-dive line, which the chart already draws dashed. |

## Tests

- `rmvProfileRuns`: runs cover the ascent from the worst-case point to the
  surface, boundaries interpolated, nothing before the failure, zero-length
  phases dropped, empty bands give no runs.
- Palette: four phases read apart and each reaches 3:1 against the backdrop
  and the deepest profile fill, in every theme preset, light and dark.
- `PlanRmvLegend`: shows each phase with its rate in Bailout view, hidden in
  the CCR view, follows the unit settings.
- The band layer (`planChartRmvBand`) is gone from the chart.
