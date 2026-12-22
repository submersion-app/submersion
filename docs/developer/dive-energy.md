# Dive energy

Submersion stores active energy as a set of candidates rather than a single
mutable number. Candidates carry their provenance (`measured`, `imported`,
`estimated`, or `manual`), method, algorithm version, input snapshot and
parameters. Resolution is manual, measured, imported, then estimated. A
recalculation updates only the MET candidate, so a device value or manual
correction is retained.

## MET baseline

The platform-independent baseline is `MetEnergyEstimator` (`met-v1`). Its
default is 5.5 MET, the 2024 Adult Compendium entry for “scuba diving,
recreational diver” (code 18206). The MET is configurable for future UI and
activity-specific settings.

The estimator uses the dive's measured runtime and the latest body-mass entry
measured on or before the dive. It never applies a later weight to a historical
dive. If runtime or historical weight is unavailable, no estimate is written.

```text
active kcal = (MET - 1) * 3.5 * body mass (kg) / 200 * duration (minutes)
```

The `1` is the resting component. The corresponding total-energy expression is
`MET * 3.5 * kg / 200 * minutes`; only the excess above rest is exported as
active energy. Inputs and constants are persisted with each estimate.

The default is a baseline, not a physiological measurement. The Compendium
contains broad activity categories and warns against combining MET values. In
959 recreational dives, air-consumption-derived intensity averaged about 5 ± 1
MET, with dive conditions and workload varying materially. Immersion also
changes cardiovascular and oxygen-uptake responses compared with dry exercise.
The estimator does not model depth, current, thermal stress, equipment,
breathing gas, CCR loop work, heart rate, or surface preparation.

References:

- [2024 Adult Compendium of Physical Activities](https://pacompendium.com/wp-content/uploads/2024/02/1_2024-adult-compendium_1_2024.pdf)
- [Exercise intensity inferred from air consumption during recreational scuba diving](https://pubmed.ncbi.nlm.nih.gov/24986724/)
- [Effects of submersion on VO2](https://pubmed.ncbi.nlm.nih.gov/39348512/)

## HealthKit reconciliation

When an imported Apple Health workout includes energy, it is stored as
`imported` and is never exported again. A dive from an external workout is
also excluded from export even if a local estimate exists. Local estimates and
manual corrections are written as a HealthKit underwater-diving workout with
`totalEnergyBurned` in kilocalories; HealthKit associates that value with the
workout's active energy.

Each write stores a fingerprint and the UUID returned by HealthKit. Retrying
the same value is a no-op. If the resolved local value changes, only a
Submersion-owned UUID may be deleted and replaced. External workout records
are never modified. Future imported-energy methods should add another
candidate rather than summing overlapping app/device records.

The estimator interface is intentionally independent of HealthKit so future
methods can be added for CCR oxygen use, open-circuit RMV, heart rate, or
other imported energy without changing the baseline formula.
