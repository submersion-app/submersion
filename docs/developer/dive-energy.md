# Dive energy

Submersion stores active energy as a set of candidates rather than a single
mutable number. Candidates carry their provenance (`measured`, `imported`,
`estimated`, or `manual`), method, algorithm version, input snapshot and
parameters. Resolution is manual, measured, imported, then estimated. A
recalculation updates only the MET candidate, so a device value or manual
correction is retained.

## MET baseline

The platform-independent baseline is `MetEnergyEstimator` (`met-v1`). Its
default is 5.5 MET. The MET is configurable for future UI and activity-specific
settings.

The default rests on measured recreational dives. In 959 of them, intensity
worked out from air consumption averaged about 5 ± 1 MET, and 5.5 sits inside
that range. It is lower than the 2024 Adult Compendium's entry for a
recreational diver, 6.8 MET (code 18208), which would give 29% more active
energy. The Compendium's own 5.5 (code 18206) is for a professional diver, so
it is not the source of the default.

The estimator uses the length of the exported workout, when that was measured,
and the latest body-mass entry measured on or before the dive. An entry is
stored with its day alone, so it covers every dive of that day. An entry of an
earlier version carries the time of day it was logged at. Only its day counts,
so it covers that day's earlier dives too. Of two entries of one day, the one
changed last counts. It never applies a later weight to a historical dive.
If a measured length or a historical weight is unavailable, no estimate is
written and an earlier one is deleted.

```text
active kcal = (MET - 1) * 3.5 * body mass (kg) / 200 * duration (minutes)
```

The `1` is the resting component. The corresponding total-energy expression is
`MET * 3.5 * kg / 200 * minutes`; only the excess above rest is exported as
active energy. Inputs and constants are persisted with each estimate.

The default is a baseline, not a physiological measurement. The Compendium
contains broad activity categories and warns against combining MET values. Dive
conditions and workload vary materially between dives. Immersion also changes
cardiovascular and oxygen-uptake responses compared with dry exercise.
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

Health keeps a sync version as a double. At the size of a dive's version it
cannot tell apart numbers closer than 256, and it drops a save it does not see
as newer without an error, handing back the workout it kept. A correction
therefore raises the version by 1024 (`nextHealthExportVersion`), and the native
side compares versions as Health stores them.

An input can change without changing the calories, such as a height added to a
weight entry. The new value is compared with the receipt, and a match only
updates the local record.

Without permission for Active Energy the workout is saved without it. The
record notes that calories were left out, and the dive is saved again once the
permission is there. The record also notes whether Health may still hold energy
Submersion saved, because a workout deleted in Health can leave its energy
sample behind. Only then does cleanup wait for the permission. Permission to
save workouts matters to a cleanup only while Health still holds one.

The workout's metadata carries the dive's own version beside the sync version.
When Health already holds a later sync version, that separates a later edit of
the dive, from another device, which is kept, from an earlier calorie
correction, which is replaced at a higher version. A save answers with the
calories of the workout Health has. When a kept workout has others than this
device asked for, the record notes what is there, and the dive's calories stay
due until the later edit has synced here.

Combining dives done one after another adds up their energy. Consolidating two
recordings of one dive moves the candidates the kept dive lacks, but never an
estimate, which is made again. Undo and the change log put every candidate back.

Imported energy leaves a dive with its last Apple Watch recording: a split moves
it to the new dive, and removing the recording deletes it. Energy is not synced,
so when another device takes the recording off, the energy stays on the device
that imported it. It counts as Health's own only while the dive has the
recording, known by its computer or, once that was deleted, by the name it kept.
A dive with such a recording is never exported, with or without imported energy.
Once the recording has left, the dive is exported with its own estimate.
Separating a combined dive deletes its energy, because the parts of the sum are
not stored, and each dive is estimated again for its own length.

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
