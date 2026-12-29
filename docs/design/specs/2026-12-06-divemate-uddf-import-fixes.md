# DiveMate UDDF import fixes

Covers #5436, #5437, #5438 and #5439, found by importing a real DiveMate
(Android) UDDF export of about a thousand dives.

## 1. Ratings (#5436)

DiveMate writes `<ratingvalue>` on its own 0 to 5 star scale. The parser reads
every non-Submersion file as UDDF's 1 to 10 scale and halves it.

Fix: `DiveMateDialect.normalizeXml` doubles each rating value from 1 to 5, so
the file reaches the parser on the UDDF scale and `DiveRatingScale.fromUddf`
gives the original star count back (4 -> 8 -> 4). 0 stays 0 (unrated).

## 2. One site per dive (#5437)

DiveMate writes a `<site>` per dive. Repeated sites share name and coordinates
exactly. `UddfFullImportService` folds with `foldSameName: false` so that a
Submersion export carrying two distinct sites under one name round-trips.

Fix: `foldImportSites` takes the same-name radius as a parameter. A UDDF file
whose `<generator>` names another app folds same-name entries that sit on the
same spot (within 1 m). It passes `foldSameNameWithoutPosition: false`, so a
same-name entry with no position never folds there (see the decisions below).
Files written by Submersion, and files with no generator, keep
`foldSameName: false`.

## 3. Cylinders under owner equipment (#5438)

`_standardGearTags` lacks `tank`, a standard element of the UDDF equipment
section. Fix: add `tank` as `EquipmentType.tank`. The generic item parser
already reads name, manufacturer, model, serial number, purchase date and
notes; it now also files the purchase shop under the `retailer` attribute.

## 4. Web file import (#5439)

`pickFiles` materializes picks without a path into the temp directory, which
the web has none of. Fix: the notifier takes `readPicksInMemory` (default
`kIsWeb`). With it, picks are read through their handle: one file goes the
single-file route, several the batch route, each `PickedImportFile` carrying
its bytes instead of a path (the batch parser already reads `bytes` first).

## Decisions

- **Rating fix in the dialect, not the parser.** Alternative: treat values up
  to 5 as stars in the parser. Rejected: Diving Log writes 1 to 10, and a 4
  there means two stars; only the dialect knows which scale the file uses.
- **Same-name fold radius for non-Submersion UDDF is 1 m, not Subsurface's
  1 km.** The reported duplicates are exact; a wider radius would also merge
  genuinely different sites another app files under one name, which no
  reported case asks for. Submersion's own files keep no same-name fold at
  all, so the round-trip guarantee stands.
- **Fold applies to every file another app wrote, not only DiveMate.** An
  exact same-name, same-position duplicate is a duplicate whichever app wrote
  it; limiting it to one dialect would leave the same bug in the next
  exporter.
- **A file with no `<generator>` keeps today's behaviour.** It may be a
  Submersion export from before the generator was written, and the existing
  round-trip test (`uddf_placeholder_site_name_test.dart`, "two named sites
  sharing a name and a spot are kept apart") pins exactly that case.
- **For another app's UDDF, a name alone never folds two sites.** The
  generic rule folds a same-named entry with no position unless the two
  state different places; for UDDF that would merge two resorts' "House
  Reef" written without GPS. UDDF passes `foldSameNameWithoutPosition:
  false`, so only agreeing positions fold. Cost: a DiveMate site written
  once without coordinates stays its own site.
- **Rating scale decided per file.** Doubling each value from 1 to 5 alone
  would mix scales in a file that also holds a 7. One value above 5 marks the
  whole file as already on the UDDF scale.
- **Suunto hand-off on the web reads the pick's bytes.** The triage filtered
  Suunto files by path, which a browser pick never has, so the in-memory
  batch would have hit the same dead end there.
- **The shop of a `<purchase>` lands in the `retailer` attribute.** Equipment
  has no shop column, but the attribute catalogue keeps the seller under
  `retailer`, as the Diving Log mapper already does. This applies to every
  standard equipment element, not only `<tank>`; Submersion's own export
  writes no `<shop>`, so round-trips are unaffected.
- **Next service date of a `<tank>` is not imported.** Equipment stores the
  last service and an interval, not a due date; deriving one is out of
  scope.
- **Web picks read in memory, not streamed.** The browser hands the file
  over as bytes anyway; there is no disk to stream to. A ZIP picked on the web
  still needs a temp directory to expand and stays out of scope.
- **Flag injected through the constructor.** `kIsWeb` is a compile-time
  constant tests cannot change, so the notifier takes the decision as a
  parameter defaulting to it.

## Stress test

- *Could doubling hit a DiveMate file already on the 1 to 10 scale?* Every
  DiveMate export seen writes 0 to 5; a value above 5 is left untouched, so a
  future DiveMate that switches scales is halved correctly by the parser.
- *Can folding redirect a dive to the wrong site?* Only entries with the same
  normalized name and the same position fold; the dive's `<link ref>` follows
  the alias map that already serves unnamed-site folding.
- *Does the web path break Android SAF picks?* No: the flag is false off the
  web, where the materializing route stays unchanged.
