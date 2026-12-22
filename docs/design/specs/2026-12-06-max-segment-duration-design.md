# Max segment duration by gas, and the bailout reserve

Issues: #5426 (max segment duration), #5425 (bailout ignores the reserve).
One PR, because the CCR limit of #5426 is the bailout reserve of #5425.

## Goal

1. The worst-case bailout respects the plan's reserve pressure, per cylinder,
   with a red bar, a warning and an honest "usable" figure (#5425).
2. The segment editor shows the longest whole-minute duration the open
   segment can take before a gas limit is reached, and applies it on tap
   (#5426).

## Part A: bailout reserve (#5425)

### Domain

- `BailoutSolver` marks a bailout cylinder's `PlanTankUsage.reserveViolation`
  when its remaining pressure falls below `config.reservePressure`, as the
  main plan does, for cylinders breathed in the worst case only
  (`litersUsed > 0`). A cylinder whose use exceeds its fill stays the
  `gasOut` case (#3190).
- `BailoutOutcome` gains `usableLiters`: per bailout cylinder its available
  gas minus the gas its reserve holds, floored at 0, summed. `availableLiters`
  stays the total.
- `BailoutOutcome.sufficient` becomes: no gas gap, the total required fits the
  total available, and no breathed bailout cylinder ends below the reserve.
- `bailoutGasIssues(BailoutOutcome, {reservePressure})` (pure function) turns
  the per-cylinder rows into `PlanIssue`s: `bailoutGasOut` (critical) for a
  cylinder that runs dry, `bailoutReserveViolation` (alert) for one under the
  reserve. `atSeconds` is the worst-case instant, `tankId` the cylinder,
  `value` the remaining pressure, `threshold` the reserve.

### Presentation

- `planIssuesProvider`: the live plan's issues plus the bailout issues once
  the bailout result is in. The warnings count, the status chip, the chart
  readout, the results sheet's warnings section and the chart markers read it
  instead of `outcome.issues`. Series navigator and mission keep their own
  outcomes (no bailout there).
- Bailout section line: "Required X · Usable Y (total Z)" plus an info icon.
  The icon opens a short dialog explaining the three figures with the plan's
  reserve in the diver's pressure unit, and that the check is per cylinder.
- Issue texts in `plan_issue_text.dart`, strings in all ARB files.

## Part B: max segment duration (#5426)

### Which segments

A segment that holds time at its target depth: a level leg, or a descent /
ascent split at the configured rate (`splitAtConfiguredRate`). A leg that
stretches its whole duration across a depth change gets no hint: extending
it changes its rate, not a hold.

### Gas limits (decision 1, variant C)

The candidate plan passes when none of these is broken; the first broken one
names the limit:

| Limit | Where | Source |
|---|---|---|
| Reserve | end of dive, every cylinder breathed | `PlanTankUsage.remainingPressure` vs `config.reservePressure` |
| Minimum gas | leaving the bottom, back gas | `bottomEndPressure` vs `minGasBar` |
| Turn pressure | leaving the bottom, back gas, rule set | `bottomEndPressure` vs `turnPressureBar` |
| Bailout reserve | worst case, every bailout cylinder breathed | `BailoutOutcome.bailoutTankUsages` (Part A) |
| Gas out | any cylinder, plan or bailout | remaining <= 0 |

CNS, OTU/ESOT and the NDL never stop the search (decision 3). At the found
duration, a note lists those that the plan breaks there but not at the
current duration (e.g. "CNS above 100%").

### Search

`MaxSegmentDurationSolver.solve(plan, segmentId, startState)`:

1. Evaluate the plan as given. Broken already: probe the segment at one
   minute. Still broken: result `alreadyExceeded` with the limit and
   cylinder. Otherwise binary search between one minute and the current
   duration, result `found` with a maximum below the field, which the hint
   shows as a warning ("Too long: max. N min").
2. Missing inputs: no cylinder with a start pressure and volume that the
   limits could read: result `unknown` with the gap.
3. Grow the duration exponentially (+1, +2, +4 ... min) until a probe breaks a
   limit or the cap (600 min total for the segment) passes; then binary-search
   whole minutes between the last pass and the first break. About 10 to 15
   probes, each one plan-engine run plus, on a loop plan, one bailout solve.
4. No break up to the cap: result `noLimit` (shown as "more than 600 min").

Every probe changes the open segment's duration only; following segments keep
depth and duration and start later, so their gas and the extra deco count.

### Presentation

- Runs through `planResultRunnerProvider` (background isolate; main thread on
  web), debounced 400 ms after the depth, duration, tank or split field
  changes, on a candidate plan that holds the dialog's current values (for a
  new segment: appended at the end).
- Below the duration field: "Max. 37 min (reserve, Tx 18/45)" and an "Apply"
  button that writes the minutes into the duration field. States: computing,
  max, already exceeded, no limit, missing input, not applicable (no hint).

## Decisions

| Question | Choice | Rejected | Why |
|---|---|---|---|
| Which gas limit | strictest of reserve, minimum gas, turn pressure (if set) | reserve only; reserve + min gas | a turn rule the diver set is meant to be kept |
| CCR | bailout worst case incl. hypercapnia, every bailout cylinder keeps the reserve | OC only | the loop cylinders almost never limit a CCR dive |
| Reserve | one reserve for every cylinder | separate bailout reserve | one setting, already on the Gas page |
| Bailout figure | required · usable (total) with info | replace "available"; keep as is | the reserve is set elsewhere and easy to miss |
| CNS/OTU/NDL | note only | stop the search | user decision: information, not a limit |
| Multi-level | the segment open in the dialog grows, whole plan recomputed | redistributing time | redistribution is its own feature |
| Worst-case instant | the bailout's existing worst case (most liters) is checked per cylinder | per-cylinder worst instant | one schedule per plan, same as the chart and table show |
| Search cost | exponential + binary search in the background runner | linear minute steps | 10-15 probes instead of up to 600 |
| Field already too long | search downward and offer the shorter maximum as a warning | message naming the limit, no maximum (first version) | user feedback: a new segment opens at 20 min and an existing one at its own duration, so the maximum must show on opening without editing the field first |
| Breach elsewhere in the plan (even one minute breaks it) | "already exceeded", naming the limit and cylinder | ignore breaches the segment does not cause | a plan that already breaks a limit has no safe maximum; the message says where |
| Usable bailout gas | summed per cylinder, each floored at 0 | total less every cylinder's reserve | a cylinder already below its reserve must not take gas from the others |
| Stale bailout result | its issues join the warnings only while current | keep the last result's issues | a warning the plan as it stands may no longer have |
| Level in feet | a depth left at the start depth as displayed saves the exact start depth | exact metre comparison | 100 ft is 30.48 m; whole-foot rounding would turn a level leg into a slow ascent |

## Stress test

- **Monotonic?** More time on a segment never uses less gas and never leaves
  more in a cylinder as the diver leaves the bottom, and the bailout's
  worst case only needs more liters. Every limit is monotonic in the
  duration, so the binary search is sound.
- **Minimum gas on a later, shallower segment.** `bottomEndPressure` is read
  as the diver last leaves the deepest point. Growing a segment after that
  point cannot break minimum gas or the turn, only the reserve; that is
  correct, not a gap.
- **Cylinders without a start pressure or volume** have no pressure to
  compare; they are skipped. If no cylinder can be read at all, the result
  is `unknown` instead of a false "no limit".
- **`noUsableGas`** (rock bottom at or above the fill) breaks minimum gas at
  any duration, so the result is `alreadyExceeded`, which is what the plan's
  own warning says.
- **Cost on web.** The web runner computes on the main thread. A loop plan's
  probes each include a bailout solve; the 400 ms debounce and computing only
  while the dialog is open keep that bounded. Measured during testing.
- **Stale result.** A result is shown only for the field values it was
  computed from; editing a field drops it to "computing" until the next one.
