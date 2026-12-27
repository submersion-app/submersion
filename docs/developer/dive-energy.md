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
manual corrections go through the normal iOS workout export. The native
`HKWorkoutBuilder` adds one `activeEnergyBurned` quantity in kilocalories over
the dive interval before finishing the workout. There is no separate calorie
write. The workout uses the dive ID as its sync identifier and the sample uses
`submersion.activeEnergy.<dive ID>`. A changed energy input advances the native
sync version even when the dive row is unchanged. A failed write must not
advance the local receipt. Cleanup is limited to Submersion's own source.

### Acceptance check on an isolated iPhone and paired Watch

1. Use a disposable profile with no personal Health data. Let Fitness sync,
   record today's Move value, and avoid other workouts or movement during the
   check. Create a synthetic 70 kg weight before a completed 40-minute dive
   today with no Watch recording. In Settings → Apple Health, enable
   **Save dives to Apple Health** and grant Workouts and Active Energy.
2. In HealthKit query the app source and dive sync identifier. Expect one
   underwater diving workout. Query active energy with
   `HKQuery.predicateForObjects(from: workout)` and separately by the sample
   sync identifier. Expect the same single UUID, interval and 220.5 kcal in
   both queries, matching the workout total. After Watch and Fitness sync,
   verify the Move increase once, allowing for display rounding. HealthKit
   totals alone cannot establish Move credit.
3. Repeat the export and verify unchanged UUIDs and no extra credit. Correct
   the historical weight to 80 kg. Expect one replacement pair at 252 kcal
   and no additive credit for the old pair. Repeat to check stable UUIDs.
4. Remove the weight and check that no stale active energy remains. Restore
   the weight, then delete the dive. Verify both records disappear and an
   overlapping synthetic workout from a different source remains untouched.
   Also test denial of Active Energy followed by granting access and retrying.
   Never perform these checks against a personal Health store.

The estimator interface is intentionally independent of HealthKit so future
methods can be added for CCR oxygen use, open-circuit RMV, heart rate, or
other imported energy without changing the baseline formula.
