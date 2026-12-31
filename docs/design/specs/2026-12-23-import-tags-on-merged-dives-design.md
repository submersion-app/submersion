# Import tags on merged and replaced dives

Issue: #5731

## Intent

A diver downloaded a dive from a Shearwater over Bluetooth and it got the
automatic "Shearwater ... Import <date>" tag. They then imported the same dive
from Garmin Connect and merged it into the existing dive, and no "Garmin
Connect Import <date>" tag appeared. Tagging should not depend on whether the
import created a new dive or wrote into one already in the log.

## Cause

`ImportWizardNotifier._applyImportTags` tags only
`UnifiedImportResult.importedDiveIds` (and the per-profile
`DiverImportOutcome.diveIds`), which hold dives the import created. A dive the
import merged into, or whose source data it replaced, is reported only in
`updatedExistingDiveIds`, a list that exists for the GPS track sweep (#3709)
and is never tagged. This affects every source that can merge, not only
Garmin. Apple Health merges are not recorded in any list.

## Goals

- An existing dive this import merged a download into gets every tag in the
  import's tag list (the automatic tag and any the diver added).
- An existing dive whose source data this import replaced (Replace source)
  gets them too.
- Works for every wizard source that can merge or replace: dive computer
  download, Garmin Connect, Suunto (cloud and file), universal file import,
  Apple Health.

## Non-goals

- Apple Watch time corrections (HealthKit) are not tagged: the import added no
  data to those dives, it only corrected their times.
- "View Dives", logbook rules, site matching and the data-quality count keep to
  dives the import created; only tagging widens.
- No change to the review screen, the tag chips, or the auto-tag setting.
- No backfill of dives merged by earlier imports.

## Anti-goals

- A merged dive must not lose or duplicate a tag it already carries: adding a
  tag a dive already has stays a no-op, as `addTagToDive` is today.
- A dive merged in another diver profile must get that profile's tag, never
  the active profile's tag id.

## Approaches

- **A. Dedicated list (chosen).** Add `mergedOrReplacedDiveIds` to
  `UnifiedImportResult`: existing dives this import's data now lives in. Each
  adapter adds to it where it already counts a merge or a replace, and
  `_applyImportTags` tags it alongside the created dives. Time corrections are
  left out by construction and the Apple Health merge gap closes. Costs a
  one-line addition in each adapter.
- **B. Reuse `updatedExistingDiveIds`.** Fewer lines, but that list is the GPS
  sweep's and mixes in time corrections, which would have to move to a list of
  their own, and Apple Health merges would still need adding. One list would
  then serve two features. Rejected.
- **Tag inside each adapter at the merge point.** Adapters do not hold the tag
  selections, and the per-profile tag lookup would be copied five times.
  Rejected.

## Design

1. `UnifiedImportResult.mergedOrReplacedDiveIds` (default empty), documented
   as the existing dives this import merged a download into or replaced the
   source of; tagging reads it.
2. Adapters fill it:
   - `DiveComputerAdapter`, `GarminCloudAdapter`, `suunto_dive_import_core`:
     on `_ConsolidateOutcome.consolidated` and on Replace source, next to the
     existing `updatedExistingDiveIds.add(...)`.
   - `UniversalAdapter`: the consolidation summary's
     `consolidatedIntoDiveIds` (dives have no Replace source there).
   - `HealthKitAdapter`: the merge target (`match.diveId`) once the
     consolidation succeeds. Its `updatedExistingDiveIds` (time corrections)
     is unchanged.
3. `_applyImportTags` tags created dives as today, plus every id in
   `mergedOrReplacedDiveIds`, each under the diver profile that owns that dive.
   The guard that skips tagging when no dives were imported also runs it when
   only merged or replaced dives exist (a merge-only import is the reported
   case).
4. Progress (`importCurrent` / `importTotal`) counts the merged dives too.

## Left to the builder

- How the owning profile of a merged dive is read (a lookup of the dive's
  `diverId`; builder's call). The active profile is the fallback when the
  owner cannot be read.
- De-duplicating an id that is both created and merged (should not happen;
  tag each dive once).
