# RMV calculator

Date: 2026-12-25. Issue: #6160.

## Intent

The app asks for the diver's RMV in the dive planner and the Consumption
calculator, but had no tool that works it out. The unit converter only converts
a rate the diver already knows.

## Design

- A gas calculator, `/planning/gas-calculators/rmv`: cylinder, start and end
  pressure, dive time and average depth give RMV and SAC, with the steps shown.
- **Choose a dive** fills the figures in from the logbook; they stay editable.
- The result goes to the Consumption calculator, or into the dive plan when the
  calculator was opened from the planner's bottom RMV.
- The unit converter says that its rates are surface rates, explains RMV and
  SAC, and links to the calculator.

## Decisions

| Question | Chosen | Rejected | Why |
| --- | --- | --- | --- |
| How to match the dive's detail page | One rule for the gas a cylinder gave (`breathedLiters`) and one for time and depth (`rateBasis`), used by both | A second formula in the calculator | Two formulas drift apart |
| Time and depth of a chosen dive | Those of `Dive.rmvFor`, without surface time, with a note | The logged runtime | The rate would differ from the detail page |
| Empty calculator | Empty fields and a prompt | Example values, as other calculators have | An example RMV could be taken into a plan as the diver's own |
| Text that is no number | The result clears | Keep the last readable value | A result must not stand beside a figure it does not use |
| A cylinder with gaps | Passed over beside one that gave gas, as on the detail page; an edit makes it count as missing until the logged figures are back | Always pass it over | A cleared field would halve the RMV |
| The gas of typed cylinders | Air, with a note while the real gas model is on | A mix to choose per cylinder | Only that model prices gases differently, and a logged dive brings its own mix |
| Entered surface minutes | Counted at 0 m and shown beside the time and depth, for the cylinders that count | Mixed into the time and depth, as `rateBasis` divides by them | A corrected or missing depth would be applied to the minutes at the surface too |
| Turning a tablet while the dive list is open | The chosen dive is still loaded | Drop it with the card that opened the list | The calculator keeps its figures while the narrow layout shows the list |
| A dive that loads slowly | Dropped once another dive is chosen, the fields are reset or another diver becomes active | Fill in whichever loads last | The figures would not be those of the latest choice |
| Working pressure of a logged cylinder (cuft) | Its water volume stays, the capacity shown follows | Keep the capacity | The volume is what the logbook knows |
| Ambient pressure in the steps | Always in bar | The diver's unit | The gas is measured at 1 bar, so psi would not add up |
| Planned dives and drafts | Left out of the dive list | Offer them | Their pressures come from an assumed RMV, not a measured one |
| Rebreather, Avelo Hydrotank, surface supply | A message for each saying why there is no RMV | Let the diver calculate anyway | The cylinder pressures do not show what was breathed |
| Handing over to Consumption | Rounded up to the slider's step; refused above its range | Rounding to nearest, clamping | Both would plan too little gas |
| Handing over to Rock Bottom | Not offered | A second button | It asks for the stressed rate |
| Handing over to the plan | The exact value | Clamping to 8-30 L/min | A high rate cut down would plan too little gas |
| Another diver becomes active | The calculator starts over | Keep the figures | The chosen dive is the first diver's |
