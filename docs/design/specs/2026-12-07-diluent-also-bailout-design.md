# A diluent cylinder that is also the bailout

Issue: #5499. Background: Discussion #2294.

## Intent

On some rebreather setups the diluent cylinder is the bailout as well:

- **Shared cylinder:** on many sidemount rebreathers one side cylinder feeds
  the loop with diluent and is the open-circuit bailout, often also the
  drysuit gas.
- **Offboard diluent:** a bailout stage is connected to the loop through a
  quick-connect as the diluent source.

The planner counts only cylinders with the Bailout role as bailout gas
(`BailoutSolver`, `TankRole.bailout`). A diluent cylinder never counts, so
these plans read "no bailout carried" or understate the bailout gas, and
marking the cylinder Bailout instead loses it as the diluent.

## Goals

- A cylinder marked Diluent in a loop plan can be ticked **Also usable as
  bailout**. Its role stays Diluent, so the loop's diluent logic (descent fill,
  switch time, role resolution) does not change.
- The bailout solver counts it as a bailout cylinder.
- The gas the loop took from it before the failure is gone at the failure
  point, so it is never counted twice.
- Reserve, warnings and the longest segment duration (#5426) treat it as a
  bailout cylinder.
- The flag is saved with the plan, synced, and kept by plan file export and
  import.

## Non-goals

- A fixed drysuit allowance. The diver enters a correspondingly lower fill
  pressure; the hint under the checkbox says so.
- The flag on a logged dive's cylinders. It is planning only, like
  `isTravelGas`.
- Open-circuit plans: there is no diluent there.

## Design

### Storage

`DiveTank.diluentAlsoBailout` (bool, default false), stored in
`dive_plan_tanks.diluent_also_bailout` (`INTEGER NOT NULL DEFAULT 0`), schema
v427. Additive with a default an older peer omits, so the sync floor does not
move. Same ladder rung, beforeOpen backstop and migration test pattern as
v426. The plan repository writes and reads it, the plan file codec writes it
and reads a missing key as false, and the sync conflict catalogue names it.

A cylinder whose role is not Diluent ignores the flag everywhere; the editor
clears it when the Diluent tick is removed.

### Bailout solver

- `planMayHaveBailout` also answers true for a plan carrying a flagged diluent.
- The bailout cylinders are the Bailout-role ones plus the flagged diluents.
- Loop fill: on a loop leg that descends on a flagged diluent, the solver adds
  the leg's fill (`loopVolumeLiters` times the ambient pressure change, the
  same sum `PlanEngine` charges the diluent with) to that cylinder's `spent`,
  chunk by chunk. `spent` already holds gas that off-loop legs took from a
  bailout cylinder and is subtracted at each candidate failure point, so the
  worst case and every reserve row see what is really left.

### Plan engine

- `noBailoutCarried` is not raised when a flagged diluent is carried.
- The diluent's own usage row keeps charging the loop's fill as today; the
  bailout rows come from the solver as for any bailout cylinder.

### Editor

In the plan's cylinder dialog, under the Diluent tick, a second tick **Also
usable as bailout** with the hint "Shared diluent/bailout or offboard
diluent. Enter a lower fill pressure if this cylinder also feeds the drysuit."
It shows only while Diluent is ticked on a loop plan.

## Decisions

| Question | Decision | Rejected | Why |
|---|---|---|---|
| New role or flag? | Flag on the Diluent cylinder | A "Diluent/Bailout" role | A new role would have to be taught to every role switch (resolver, transmitter names, statistics, imports); the flag touches only the bailout picture |
| Where is gas used before the failure counted? | In the solver's existing `spent` map | Lowering the cylinder's start pressure | `spent` is per instant, so a later failure sees more gas gone, as it really is |
| Drysuit gas | Hint to enter a lower fill | A bar allowance field | Keeps the dialog small; the hint covers it until someone asks |
| Breathability | The existing bailout gas checks (`noEligibleBailoutGas`, gas gaps) apply unchanged | A special case for diluent | A hypoxic diluent is reported exactly like a hypoxic bailout gas |

## Tests

- Migration v427 from v426 adds the column with false, and a database already
  at v427 is left alone.
- Repository and plan file codec round-trip the flag; an old plan file without
  the key reads false.
- Solver: a plan whose only open-circuit gas is a flagged diluent gets a
  bailout outcome; without the flag it gets none. A descent on the flagged
  diluent leaves less of it at the worst case than the same plan whose bailout
  is a separate cylinder of the same size.
- Engine: `noBailoutCarried` is gone with the flag and back without it.
- Editor: the tick shows only with Diluent ticked, writes the flag, and is
  cleared when Diluent is unticked.

## Docs

`docs/user/planning.md`: a sentence under the cylinders.
