# CCR bailout: problem-solving time and RMV phases

Issue: #5628. Follow-up for the chart: #5646.

## Goal

The CCR bailout (`BailoutSolver`) charges the problem-solving time and breathes
the bailout ascent in RMV phases, as agreed in #5628:

| Time since loop failure | RMV |
|---|---|
| within the hypercapnia duration (where enabled) | hypercapnia RMV |
| after that, until the end of the first deco stop | stressed RMV |
| after that, to the surface | deco RMV |

The ascent starts only after the problem-solving time, which is held at the
failure depth on the richest bailout gas within the working ppO2. The hypercapnia phase starts
at loop failure, so the problem-solving time lies within it.

## Design

### Problem-solving hold

`BailoutPoint` gains `holdSeconds`: the plan's resolved problem-solving minutes
(`PlanEngineConfig.problemSolvingMinutes`, already resolved against the plan).
For each sampled failure instant the solver:

1. applies an open-circuit hold of `holdSeconds` at the failure depth on
   `bailoutHoldGas` (decision 11) to a copy of the tissue state,
2. computes the OC schedule from that state, with runtime `elapsed + hold`,
3. sets `ttsSeconds = holdSeconds + schedule.ttsSeconds`.

The hold is kept apart from `schedule.stops`. Modelling it as a pseudo stop
would have every stop consumer (deco minutes, stop tags, first-stop detection,
headline Deco figure) count it as decompression.

Every walker of the worst-case ascent starts with the hold, then walks the
stops from `runtime + hold`:

- `_ascentLiters` and `_scheduleRowsFor` charge it; the table prints it as a
  `level` row at the failure depth, on its gas (a level row is not counted
  as deco by `scheduleMinutes`).
- `worstCaseCeilingTrace` samples it on the hold gas.
- `bailoutAscentCns` charges it.
- `unfoldedOcStops` and `ocTravelStretches` start after it; the travel
  stretches gain one for the hold, so the chart's gas-switch marker sits where
  the loop fails.
- `buildBailoutCanvasSeries` draws the hold as a flat stretch and ends the
  profile at `runtime + worstCase.ttsSeconds`.

### RMV phases

A small value class `BailoutRmvPhases` replaces the three loose parameters
(`hypercapniaAmv`, `stressedAmv`, `hypercapniaSeconds`):

- `hypercapniaAmv`, `hypercapniaSeconds` (0 when the phase is off)
- `stressedAmv`
- `decoAmv` (`config.sacDeco`)
- `stressedUntilSeconds`: seconds since loop failure at which the end of the
  first decompression stop is reached; null when the schedule has none.

`stressedUntilSeconds` depends on the schedule, so it is set per failure
point. It is the end of the first stop that is not `isGasSwitchOnly`, counted
from loop failure (hold included).

`bailoutSpanLiters` takes the phases and splits a span at both boundaries,
charging each portion at its own mean depth, as it already does at the
hypercapnia boundary.

Rate in effect at time `t` since loop failure:

- `t < hypercapniaSeconds`: hypercapnia RMV
- else `stressedUntilSeconds == null || t < stressedUntilSeconds`: stressed RMV
- else: deco RMV

## Decisions

1. **Hold outside the stop list, not a pseudo stop.** Rejected: a `DecoStop`
   at the failure depth. It would flow through every walker for free, but
   deco minutes, stop tags and the headline Deco figure would count it as
   decompression, and the first-deco-stop boundary would land on it.
2. **First deco stop excludes gas-switch-only stops.** A stop held only to
   switch gas owes no decompression (#4160) and is not the "point of safety"
   the HSE guidance names. Rejected: the first stop of any kind, which would
   end the stressed phase at a brief switch stop deep in the ascent.
3. **No deco stop means stressed RMV to the surface.** Agreed in #5628.
4. **Hypercapnia RMV keeps its floor at the stressed RMV** (existing
   behaviour). The deco RMV gets no such floor: it is the diver's own setting
   for a calm diver.
5. **No RMV factor (buddy factor) in the bailout.** Agreed in #5628: a buddy
   breathing from your bailout while your loop fails is two failures at once.
6. **Problem-solving figure in the main plan uses the stressed RMV.**
   `PlanEngineConfig.problemSolvingLiters` used `sacBottom × buddyFactor`
   while OC rock bottom charged the same minutes at `sacStressed ×
   buddyFactor`. It now uses the stressed RMV, times the RMV factor only on
   an OC plan (on a CCR plan the figure belongs to an off-loop leg, where #5628
   rules the factor out).
7. **Worst-case choice includes the hold.** It follows from `litersRequired`
   including it; a deeper failure costs more during the hold.
8. **Hold gas when no carried gas reaches the failure depth.** The hold falls
   back to whatever `gasForDepth` returns, as the ascent already does; the
   existing `gasGap` already flags such a plan as not a valid bailout.

9. **The main plan's problem-solving figure stays next to the bailout hold.**
   On a loop plan whose deepest leg is authored off the loop, the main plan
   still shows a problem-solving reading on that cylinder (#4475), and the
   bailout now also holds the same minutes at the worst case. They answer
   two scenarios, not one: a problem on the authored open-circuit leg, and
   the loop failing. Neither is added to the other, and the bailout's
   `spent` gas still leaves the reading out. Rejected: dropping the reading
   on loop plans, which would hide what the authored leg holds back.
10. **`bailoutAscentLiters` lives beside the phases.** Moved out of
    `bailout_solver.dart` with `bailoutSpanLiters`, so that file shrinks
    rather than grows past the repo's size guideline.

11. **The hold is breathed within the working ppO2.** `bailoutHoldGas` takes
    the richest eligible bailout gas whose ppO2 at the failure depth stays
    within `ppO2Working`, and falls back to `gasForDepth` where none does.
    The diver is working through a problem, stressed and perhaps
    hypercapnic, not resting at a stop; hypercapnia raises the risk of
    oxygen toxicity. Rejected: `gasForDepth`, which can hold the diver on a
    deco gas at the deco limit (EAN50 at 21 m, about 1.55 bar). The ascent
    still switches at the deco limit, as before. Every walker reads the gas
    from `BailoutPoint.holdGas`, so they cannot disagree.

## Out of scope

- The chart's RMV-phase display (#5646).
- The mission / exit-path evaluator's own problem-solving charge.
