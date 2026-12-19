# Dive Details: a new default card order, and a record of a customised one

Release: v1.8.9

## Intent

Two cards on the Dive Details page sit too far down for how often divers look
at them. **Photos & Video** (section id `media`) moves up to sit directly above
**Details**, and **Equipment** moves up to sit directly below **Weights and
buoyancy**. Every diver who has never rearranged the cards gets the new order;
a diver who has arranged them keeps exactly their arrangement.

Today nothing records whether a diver has rearranged the cards: the diver's
settings row is created holding the full default list, and every settings save
writes the list again. This change adds that record (a stored flag), so this
default change, and any later one, reaches exactly the divers who never chose an
order.

## Goals

- New default order, for new divers and for every existing diver whose order is
  untouched.
- A diver who has rearranged the cards, on any build, keeps their arrangement.
- A diver whose order is untouched follows the current default from now on,
  including when a later release changes it again, with no further migration.
- Each card keeps its own on/off and folded state when the order changes under
  it.

## Non-goals

- No change to which cards exist, their content, or the side-by-side pairs.
- No change to the Site Details or gear item card orders.
- No new UI. The flag follows from what the diver does and has no control of
  its own; its name appears only where every settings column is listed (the
  sync conflict screen and the change log).

## Anti-goals

- A diver's own arrangement is never replaced, including one made on a device
  still running v1.8.8 or older, which cannot set the flag.
- No migration rewrites stored values (`dive_detail_sections` stays as stored
  until the app itself saves settings), so none of the sync-repair machinery
  for rewritten columns is needed.

## The new default order

`DiveDetailSectionId` declaration order (and `defaultSections`, which a test
already holds equal to it) becomes:

```
profile, decoStatus, tissueLoading, safetyReview,
tanks, sacSegments,
media,                      <- was after sightings
details, environment,
altitude, health, surfaceGps, tide, navTrack,
weights,
equipment,                  <- was after signatures
buddies, signatures, sightings, tags, notes,
incidents, documents, customFields, diveLab, dataSources
```

No pair is split: `media` and `equipment` belong to no pair, and every pair's
halves stay adjacent and in left-then-right order. `media` is a full-width
section, so it never moves up into the space under the Cylinders/Gas pair.

The enum's doc comments that describe placement relative to neighbours (for
example `documents`: "After [notes], so an order saved before it existed gains
it there") stay true; check each one.

## Approaches considered

1. **Fix it up when the saved order is read.** When a saved order matches a
   shipped default, show the current default. No schema change. Cost: a diver
   who deliberately rebuilds an old default by hand is switched, and the rule
   needs the list of shipped defaults kept forever.
2. **A one-off migration** rewriting matching rows. Must join the rewritten
   columns list and repeat after every sync apply, and still misses old
   defaults written back later by a device on an older build.
3. **A stored "order customised" flag** (chosen by Eric). Exact from now on and
   follows future default changes for free. It still needs approach 1's
   comparison for divers who existed before the flag, and for reorders made on
   older builds.

## Design

### The flag

- New column `diver_settings.dive_detail_order_customised`,
  `INTEGER NOT NULL DEFAULT 0` (Drift `BoolColumn` with default `false`).
  Added by a new schema rung (next free number at build time; main is at 457
  and open PRs claim numbers, see the comments in
  `lib/core/database/migrations/ladder/rungs_v454_onward.dart`), column-only,
  no backfill, idempotent, and re-asserted in the `beforeOpen` backstop like
  `_assertShowDiveFigureColumn`. The schema floor does not move.
- It syncs with the row, under the row's own `hlc`, so it always travels with
  the `dive_detail_sections` list it describes. It gets no clock of its own.
- Carried on the settings entity (`AppSettings` in
  `lib/features/settings/presentation/providers/settings_providers.dart`) as
  `diveDetailOrderCustomised`, with `copyWith`, and read and written by
  `DiverSettingsRepository` at create, update and read time, like
  `diveDetailSections`.
- Needs the usual companions of a new diver_settings column: the conflict field
  catalogue (`diver_settings_fields.dart`, with a localized
  `settings_conflict_field_*` label in every ARB file, as the internal
  `listArrangementHlc` and `marineLifeNamingLevelHlc` columns already have;
  this text appears only on the sync conflict screen), the change log (see
  below), the agent-access column notes
  (regenerate `sql_column_notes.generated.dart` with
  `tool/generate_sql_column_notes.dart`, since a table doc-comment edit alone
  stales it), and the settings test fakes in `test/helpers/mock_providers.dart`.

### What sets and clears it

- **Set** when the diver moves a card:
  - Settings › Dive Details sections, drag to reorder
    (`DiveDetailSectionsPage._onReorder`).
  - The dive page's card menu, drag to reorder
    (`dive_detail_properties_menu.dart`, `onReorder`).
  - The flag is set in the same settings write as the new order, never in a
    separate one.
  - A drag that leaves the order unchanged (`moveRenderedSection` returns the
    same list) does not set it.
- **Cleared** by "Reset to default" on the Settings page
  (`resetDiveDetailSections`), in the same write that clears the list.
- **Untouched** by showing or hiding a card, "Show all", or folding and
  unfolding a card in the list layout.

### Whether a diver's order counts as customised

A diver's order is customised when **either**:

- the flag is set, **or**
- the saved order is not one of the shipped defaults.

The second condition covers divers who existed before the flag (the flag reads
false for everyone after the rung) and reorders made on a device still on
v1.8.8 or older. When it is what makes the order customised, the app also sets
the flag the next time it saves the diver's settings, so the record catches up.
It is never written just because settings were read.

"The saved order" means the order as the app reads it today: through
`sectionsFromJson`, which expands and drops retired ids and slots in sections
the list lacks. Only the order of ids is compared; visibility and fold state are
ignored.

**Shipped defaults**, after that reading, are exactly four orders. Rebuilt from
the full git history of `defaultSections` (`git log --follow`; a plain
`git log` stops at June 2026 and misses the first):

0. 28 Mar to 22 May 2026 (v1.4.0 to v1.4.6, before the Surface GPS section;
   the missing `surfaceGps` reads in after `health`):
   `profile decoStatus tissueLoading safetyReview sacSegments details
   environment altitude health surfaceGps tide navTrack weights tanks buddies
   signatures equipment sightings media tags notes incidents documents
   customFields diveLab dataSources`
1. 22 May to 26 Aug 2026:
   `profile decoStatus tissueLoading safetyReview sacSegments details
   environment altitude health tide navTrack surfaceGps weights tanks buddies
   signatures equipment sightings media tags notes incidents documents
   customFields diveLab dataSources`
2. 26 Aug to 12 Sep 2026 (Surface GPS and Tide paired):
   `profile decoStatus tissueLoading safetyReview sacSegments details
   environment altitude health surfaceGps tide navTrack tanks weights buddies
   signatures equipment sightings media tags notes incidents documents
   customFields diveLab dataSources`
3. 12 Sep 2026 to v1.8.8 (Cylinders paired with Gas consumption), the order
   this change replaces:
   `profile decoStatus tissueLoading safetyReview tanks sacSegments details
   environment altitude health surfaceGps tide navTrack weights buddies
   signatures equipment sightings media tags notes incidents documents
   customFields diveLab dataSources`

Plus the new default itself, so an untouched order saved by this build stays
untouched. These live as constants beside `defaultSections`, written in terms of
the current reading (so adding a section later needs no edit to them: the
comparison reads them through the same `ensureAllSections` normalisation).
When a later release changes the default again, it adds the order it replaces to
this list; a test fails if the current default is missing from it.

### Change log

The flag is recorded in the change log like any other `diver_settings`
column (not added to `changeLogIgnoredColumns`), with a label in
`change_log_labels.dart`. A drag writes the order and the flag in one save, so
they land in one change-log entry. Requirement: **a revert that puts back
`dive_detail_sections` puts back the flag from the same entry too**, so undoing
a drag returns the diver to following the default. Today each column of an
entry can revert on its own (`ChangeLogRevertItem.column`) and
`changeLogRevertsWithEntryOnly` pairs only whole tables, so the builder either
adds a column pairing for these two or, in the post-revert hook beside
`recordRevertedIncidentsShown`
(`change_log_reverted_incidents_shown.dart`), clears the flag on any row whose
reverted list is a shipped default. Pick whichever fits the change-log code
better; both give the same result for the diver.

### What the page shows

- **Customised:** the saved order, exactly as today.
- **Not customised:** the current default order, each card carrying the
  visibility and fold state of its saved entry.

This is resolved where the saved list becomes `AppSettings.diveDetailSections`
(the repository's read path, and the incidents-shown read path in
`diver_settings_incidents_shown.dart` that also calls `sectionsFromJson`), so
every reader of `diveDetailSections` (dive page, list layout, properties menu,
Settings page, data-quality and change-log readers) sees one order. The next
save that stamps the row clock also writes that resolved list and the flag it
implies, so devices still on v1.8.8 then show the new order too, and their own
later reorders stay detectable because the result is no longer a shipped
default. A save of a sync fact group alone (a list sort, the marine life naming
level) stamps only its own clock (issues #3748, #5844), so it carries neither;
writing them would stamp the row clock and could put back a peer's newer
change to another setting. The write is made only when the stored row resolves
to exactly the order and flag being written, inside the save's transaction, so
it never overwrites a list a peer changed since.

### Sync and older builds

- An older build that receives a row with the new column ignores it, and its
  saves never null it out on a newer device: `_withLocalForOmitted`
  (`lib/core/services/sync/sync_data_serializer.dart`) fills every key an older
  peer omits from the row this device already holds. Only a row new to the
  device takes the column default (false), which the second condition above
  then corrects for a customised order.
- A diver who reorders on an older build and then opens the new build keeps
  their order (second condition above), and the flag is recorded on the next
  save.
- A diver who resets on an older build: that build writes the old default
  list; the new build sees a shipped default and a flag that may still be set
  from an earlier reorder. **The flag wins**, so they keep the old default order
  as their arrangement until they reset on a new build. Acceptable: reset on a
  stale build is rare, and the order they get is the one they asked that build
  for.

## Edge cases to cover in tests

- Each of the four shipped defaults, with some cards hidden and some
  unfolded, becomes the new default order with each card's own state.
- Saved lists in their raw historical shapes count as untouched: the v1.4.0
  list (with `decoO2`, no `surfaceGps`, no `profile`), and lists carrying
  `reefHealth`, `buoyancy` or the unknown `preDiveChecklist`.
- A change-log revert of a drag restores both the order and the flag.
- Any other order counts as customised and is shown unchanged, even with the
  flag false.
- An order identical to an old default with the flag set is shown unchanged.
- Drag in Settings and drag in the card menu each set the flag in the same
  write as the order; a no-op drag does not.
- Reset clears the flag; toggling visibility, "Show all", and folding do not
  change it.
- New diver: new default order, flag false.
- Rung: adds the column to a pre-rung database, is idempotent, and the
  backstop re-adds it.
- Repository round trip of the flag at create, update and read.

## Left to the builder

- The exact names of the shipped-defaults constant and the resolving
  function, and whether the "is it customised" rule lives in
  `DiveDetailSectionConfig` or a small helper beside it (keep
  `dive_detail_sections.dart` under the 800-line limit; it is at 499).
- Whether the flag is set inside `setDiveDetailSections` via a parameter or
  by a dedicated notifier method for reorders.
- Rung number and placement, following the file's numbering comments.
