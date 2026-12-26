# CCR ascent setpoint stages

Issue: #5923

## Problem

A CCR plan has one setpoint switch: the high setpoint deeper than the switch
depth, the low setpoint at and above it (`CcrLoopAscentGas.setpointAt`). The
switch always steps the setpoint down on the way up. Many CCR divers do the
opposite and raise the setpoint in steps on the ascent to speed up
decompression, for example 1.2 bar at the bottom, 1.4 bar from 21 m and
1.5 bar from 6 m. The planner could not plan that: a low setpoint above the
high one is lifted to the low (`setpointHighFor`), and a per-segment
`setpointBar` does not reach the stops the engine generates.

## Approaches

- **Ascent setpoint stages (chosen).** A list of stages, each a depth and a
  setpoint, that apply to the final ascent: from a stage's depth up, the loop
  runs its setpoint until a shallower stage takes over. The descent and the
  bottom keep the low/high switch. Covers the generated stops and the
  common two-step pattern.
- An editable per-segment `setpointBar` in the segment editor. Covers
  authored legs only, not the generated stops where the staged setpoints
  matter.
- A second, ascent-only switch depth. One step only; it cannot express the
  usual 1.4 then 1.5 or 1.6 pattern.

## Behaviour

- **Where the stages apply.** On the final ascent: every leg after the last
  leg that descends or holds the bottom (`ResolvedLeg.onFinalAscent`,
  resolved by `SegmentChain`), and the whole computed ascent. Deeper than the
  deepest stage the low/high switch still decides; from the deepest stage
  up the stages win over it. A per-segment `setpointBar` still wins over
  both.
- **Splitting.** A stage that changes the setpoint is a gas change:
  `CcrLoopAscentGas.switchDepthsBetween` reports it, so the generated ascent
  is loaded on the right setpoint on each side, and `splitAtSetpointSwitch`
  cuts an authored leg at every stage it crosses. A setpoint change needs no
  stop of its own; the first stop at or above the stage breathes the new
  setpoint.
- **Exposure.** Tissue loading, ceiling and TTS, CNS, OTU and ESOT all use the
  staged setpoint. A leg's peak ppO2 is taken at its deeper end and at every
  stage depth on it, since a staged setpoint can peak shallower.
- **Validation.** Setpoints are held to the CCR ppO2 limits, 0.5 to 1.6 bar
  (#2368), in the editor. A stage the loop cannot hold at its own depth gets
  a warning (`PlanIssueType.setpointStageUnreachable`): above the most the
  loop reaches there (pure O2 less water vapour, where the engine caps the
  setpoint) or below what the diluent alone gives, less water vapour as well.
  A stage below the diluent is breathed as the diluent alone
  (`ClosedCircuit.atLeastDiluent`), in the tissues, the exposure and the ppO2
  limits as in the warning. The low, high and per-segment setpoints are still
  read as set, as before the stages. Each stage is checked at
  the deepest point of the final ascent it is in force on, so a stage deeper
  than the dive is checked where the ascent starts, and one a shallower
  stage overrides for the whole ascent is skipped. A stage held there but
  out of reach at the shallowest point it is still breathed (the next
  stage's depth, or the last stop) gets the same issue as a note: the loop
  gives less than the stage on the stops above. On the computed ascent a
  stage whose ppO2 exceeds the deco limit is critical (`ppO2Critical`), the
  limit the computed OC ascent is held to as well; authored legs keep their
  own per-leg check, which reports the depth the ppO2 peaks at. Where a
  stage is in force a loop leg is held to the deco limit only, not the
  working one. Everywhere else on the final ascent both limits apply: below
  the first stage, on a leg with its own `setpointBar`, on a plan without
  stages and on a semi-closed loop.
- **Display.** Each stage depth is one more depth where the setpoint can
  change (`setpointChangeDepthsFor`), so the chart flags, the runtime table and
  the segment list show a stage as they show the switch (#6017, see
  `2026-12-21-setpoint-change-flags-design.md`). On a plan with stages a
  computed ascent gets a line per setpoint, since one line can name only one
  change. The travel to a stop is split only where each part lasts a minute: a
  line prints at least one, and a shorter stretch would take it from the stop,
  so the travel line names the change instead. Neither leg gets more lines than
  it has printed minutes for, which short legs before it can use up: a split
  never ends the travel on a later printed minute. The leg to the surface has no
  stop after it to give a minute back, so its shortest stretches share a line
  until the table ends on the minute it would with the leg on one line; the
  printed runtime and TTS never grow with the number of stages. Without stages
  the ascent stays one line. The chart has no setpoint line yet (#3716).
  The bailout table and the agent plan result (`setpoint_change`) mark the same
  lines (`PlanScheduleRow.setpointChange`), from the same list of changes.
  A line reads its ppO2 at one depth, so the agent plan result also gives the
  highest on it (`PlanScheduleRow.peakPpO2`, `ppo2_peak_bar`).
- **Log.** A planned CCR dive written to the log keeps the shallowest stage's
  setpoint as its deco setpoint (`Dive.setpointDeco`); none without stages.
- **Bailout.** The bailout ascent is open circuit and ignores the stages. Its
  replay of the authored legs before the failure does use them.
- **Dive Lab** does not take the diver's stages; its re-plans keep the
  dive's own setpoints and switch.

## Data

- `SetpointStage` (`lib/core/deco/entities/setpoint_stage.dart`): a depth in
  meters and a setpoint in bar, with JSON helpers. `SetpointStage.normalize`
  sorts deepest first, keeps one stage per depth (the later one) and drops a
  stage with no positive depth or setpoint.
- Settings: `diver_settings.ccr_ascent_setpoint_stages`, JSON text, null or
  empty for none (v630). Stored on the 0.1 bar setpoint grid and the switch
  depth's millimeter grid. A stage counts as in force up to a millimeter
  below its depth, so one stored on that grid still meets a stop entered at
  the same depth in feet.
- Plan: `dive_plans.ascent_setpoint_stages`, JSON text (v630). Null follows
  Settings, an empty list is Off. Resolved through
  `PlanEngineConfig.ascentSetpointStagesFor`.
- Both columns are nullable with no backfill, so the sync floor does not move.
- The plan file writes `ascentSetpointStages` only when the plan sets its
  own; an import reads it tolerantly. The agent plan document reports the
  plan's own list, and the plan result document the resolved list with its
  source.

## UI

- Planner Setup, CCR section: "Ascent setpoint switches" with Default / Off /
  Custom, like the switch depth. Default lists the Settings stages; Custom
  starts from them, or from one 6 m / 1.4 bar row when Settings have none.
  Removing the last row leaves the plan Off.
- Each row is a setpoint (bar) and a depth (the diver's depth unit) with a
  remove button; "Add switch" adds a row 3 m shallower and 0.1 bar richer
  than the shallowest. Rows keep their place while the diver types and sort
  deepest first once focus leaves the editor; rows at one depth keep their
  order. A row a later one at the same depth replaces says so under it.
  Below 480 logical pixels a row stacks its two fields.
- Settings > Decompression: an "Ascent setpoint switches" tile under the CCR
  ppO2 limits, opening a dialog with the same editor.
