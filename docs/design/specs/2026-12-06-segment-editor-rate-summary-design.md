# Segment editor: say which rate a rate-split leg uses (#5424)

## Problem

With "Use configured rate" checked, the planner flies a depth-changing segment
as travel at the plan's resolved descent/ascent rate plus a hold for the rest
of the duration (`expandRateSplitSegments`, #3264). The editor's summary line
still divided the depth change by the whole duration, so a 0 -> 60 m leg of
29 min at a 22 m/min descent rate read "at 2.1m/min". The checkbox itself named
neither the rate nor what happens to the remaining time.

## Design

- `SegmentEditor` takes the resolved `descentRate` and `ascentRate` (m/min)
  from its caller. `SegmentList` passes `resolvedPlanEngineConfigProvider`'s
  values, the same ones it hands `expandRateSplitSegments` for the list's own
  durations, so the dialog, the list and the profile agree.
- Checkbox title names direction and rate: "Descend at 22m/min" /
  "Ascend at 9m/min". Subtitle: "Remaining time at 60m".
- Summary line when checked, using `PlanSegment.travelSeconds` exactly as the
  split does:
  - travel shorter than the duration:
    "Descent 0m -> 60m at 22m/min (2:44 min), then 26:16 min at 60m"
  - travel as long as or longer than the duration (the split stretches the
    leg to the travel time): "Descent 0m -> 60m at 22m/min takes 2:44 min"
- Unchecked: unchanged (average of depth change over duration).

## Decisions

| Question | Chosen | Rejected | Why |
|---|---|---|---|
| Where does the editor get the rate? | Constructor parameters filled by `SegmentList` | Editor watches `resolvedPlanEngineConfigProvider` itself | The list already resolves the config for its own split; one source keeps the three views in step, and the dialog stays testable without the planner's provider graph. |
| Time format in the summary | `m:ss` via `formatMinutesSeconds` | "approx. 3 min" as sketched in the issue | A short leg (6 m at 18 m/min is 20 s) would round to "approx. 0 min"; `m:ss` is exact and matches how the split actually cuts the leg. |
| Rate shown with decimals? | Whole number when the display value is whole, else one decimal | Always one decimal ("22.0m/min") | Configured rates are almost always whole numbers; imperial conversions keep their decimal. |
| Stretched leg wording | "takes 2:44 min" | Separate warning line | The line already exists for exactly this; the entered duration stays visible in its own field, so the difference speaks for itself. |
| Rate of 0 (not reachable from the rate settings) | Summary falls back to the average line | Special message | `travelSeconds` returns 0 for it; the split then degenerates, and the old line is no worse than before. |
| Old strings `splitAtRate` / `splitAtRateHint` | Removed, replaced by the new keys in all languages | Keep and reword | Their wording ("configured rate", "travel") is the problem; unused keys would only drift. |

## Rounding on open (#5431)

The editor's fields show the depth as a whole number in the diver's unit and
the duration in whole minutes. Read back, an untouched 23.4 m became 23 m, an
imperial 60 m became 60.05 m (so a level leg read as a depth change and showed
the rate checkbox), and a 2:30 duration from a logged dive or a DPV mission
was saved as 2:00 and summarised from 2:00.

| Question | Chosen | Rejected | Why |
|---|---|---|---|
| Untouched fields | Keep the segment's exact depth and seconds until the diver types in the field | Show decimals / seconds in the fields | Fixes every reader (level check, summary, save) at one point without changing the input format. |
| A typed whole number equal to how the segment's own depth or the start depth is shown | Means that exact depth (typing the shown value back changes nothing; a level leg stays level) | Tolerance of half a unit | An exact match with the shown value keeps a deliberate change; a tolerance would swallow one. A typed decimal ("23.0") is taken as typed, so an exact whole target stays reachable. A blank field stays the surface. |
| Typing the shown minutes back | Keeps the segment's seconds | Write whole minutes | Same rule as the depth; a typed "2" over a shown 2 is no change. |
| Start and target differ by less than one shown unit | Summary shows one decimal ("23.0m → 23.4m") | "23m → 23m" | The leg really changes depth; the line says so. A plan saved before this fix at 60.05 m after 60 m therefore shows "196.9ft → 197.0ft": honest about the stored value. |
| `m:ss` in the duration field, decimals in the depth field | Not in this PR | Do it now | A separate input-format question with its own UX trade-offs; the bug is fixed without it. |
| Configured rate of 0 shows "Descend at 0m/min" | Left as is | Hide the checkbox | Not reachable from the rate settings; the summary already falls back. |

## Out of scope

The split itself (rounding of travel seconds, stretching) is unchanged.
