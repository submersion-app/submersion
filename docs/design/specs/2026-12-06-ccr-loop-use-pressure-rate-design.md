# CCR loop use as a pressure rate (issue #1908)

## Intent

Issue #1908 asked for litres used and a consumption rate (litres per minute
or bar per minute) beside "bar used" on each cylinder. Most of that shipped
before this work:

- "Gas used X L" on every cylinder with a known size (#3677, v1.8.4).
- "Loop use X L/min" on a CCR dive's O2 and diluent cylinders (#4135,
  v1.8.5), under every SAC/RMV display preference.
- SAC (bar/min) and RMV (L/min) on open-circuit and bailout cylinders,
  following the diver's display setting.

The gap left: loop use is worked out in litres, so a CCR cylinder with no
size entered shows no rate at all, only "Used 37 bar" on its figure. Many
CCR divers do not enter the size of a small O2 or diluent bottle. They still
want to know how fast it went down.

## Goals

- A CCR loop cylinder with no known volume shows "Loop use X bar/min" (or
  psi/min), the pressure it lost on the loop per minute of loop time.
- The rate comes from the same loop drops as the litres figure, so it agrees
  with the cylinder's other numbers.

## Non-goals

- No change when the volume is known: that cylinder keeps "Loop use X L/min".
  One rate per cylinder, never both.
- No change to open-circuit or bailout figures (bailout SAC already falls
  back to bar when the size is unknown).
- No per-cylinder Gas consumption by segment card for CCR. That card stays
  hidden on rebreather dives (#3673).
- No configurable list of metrics on the card.

## Approaches

1. **Pressure loop rate on the domain result (chosen).** `CcrCylinderUse`
   gains the bar lost on the loop and its per-minute rate. `CylinderSac`
   carries the rate. The card shows it when the litres rate is null.
   Every figure still comes from one calculation.
2. **Work it out in the card from start and end pressures.** Smaller, but it
   would count bailout drops and dropouts as loop use and disagree with the
   loop split `ccrDiveUse` already makes. Rejected.
3. **Show bar/min beside L/min on every loop cylinder.** More numbers on an
   already dense card for no new information when the size is known.
   Rejected.

## Design

- `CcrCylinderUse`: add `loopBar` (pressure lost on the loop, 0 when none)
  and `loopBarRate` (`loopBar` per minute of loop time, null when there is
  no loop drop or no loop time). Both are worked out whether or not the
  volume is known.
- `CylinderSac`: add `loopBarRate`, filled by the CCR rows only.
- `CylindersCard`: when `loopRate` is null and `loopBarRate` is not, show
  `diveLog_cylinders_loopUse` with the pressure rate. Same key
  (`tank-loop-use-<id>`), same gates (breathing, not water-driven).
- Formatting (builder's call): `UnitFormatter.formatLoopPressureRate`, in the
  diver's pressure unit per minute, one decimal more than SAC (bar 2, psi 1),
  as loop flows already use one decimal more than RMV. A 3 L O2 bottle at
  1 L/min reads about 0.33 bar/min, which one decimal would round to 0.3 and
  a diluent to 0.0.
- No new strings: "Loop use {rate}" takes the new unit.

## Tests

- `ccr_cylinder_use` tests: `loopBar` and `loopBarRate` with and without a
  volume, and with a series that splits loop and bailout drops.
- Cylinders card CCR tests: a loop cylinder with no volume shows "Loop use
  1.20 bar/min", and "17.4 psi/min" under imperial units; a cylinder with a volume
  still shows only the L/min line.
