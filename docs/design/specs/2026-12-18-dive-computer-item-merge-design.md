# Merge dive computers from the Equipment list (issue #5840)

## Intent

A diver ends up with the same dive computer in Equipment more than once,
typically one item added by hand and one created when the computer was first
downloaded. They look for Merge where they see the duplicates, the Equipment
list's bulk bar, and find nothing. The goal is that any set of Dive Computer
items can be merged into one from wherever the diver sees them, with the
diver choosing which item stays.

## How it works today

A dive computer lives in two layers:

- **Registration**: a `dive_computers` row. Downloads, profiles, tanks, gas
  switches, profile events, quality findings, connections, transmitter keys
  and the download fingerprint all point at it.
- **Item**: an `equipment` row of type `computer`, the registration's "gear
  twin", linked by `dive_computers.equipment_id`. An item added by hand has no
  registration behind it. An item can have more than one registration behind
  it (the same unit registered on two hosts).

Existing pieces this design reuses:

- `DiveComputerMergeRepository.mergeComputers` (#645): folds registrations
  into a survivor registration in one transaction, restamps dives for sync,
  repoints gear links and transmitter keys, then best-effort folds each
  duplicate's item into the survivor's item.
- `EquipmentItemFold.fold(fromId, intoId)` (#3676): moves everything a diver
  keeps on an item (service records and schedules, tags, shares, media, trip
  packing, attributes, sets, plan gear, dive gear links, parts) onto another
  item and deletes the folded one, staging every moved row. It refuses when a
  registration or transmitter still stands for `fromId`, or the items belong
  to different divers.
- `DiveComputerMergeSheet`: a registration-based review sheet (keep radio,
  serial mismatch warning, affected dive count).

Gaps:

1. The Equipment list bulk bar has no Merge.
2. The Dive Computers page's Merge collects the registrations behind the
   checked items and silently cancels when there are fewer than two
   (`device_list_page.dart`, `_startMerge`). A hand-added item plus a
   downloaded one, the likely case in #5840, does nothing.
3. A hand-added computer's gear page (the Connect card) offers no Merge.
4. Nothing can keep a hand-added item while folding a registered one into it.

## Goals

- Merge any two or more Dive Computer items the active diver owns, from the
  Equipment list, the Dive Computers page, and a computer's gear page.
- The diver picks the item to keep, including a hand-added one. Its name,
  photo, fields and history stay; the others fold into it.
- After the merge the kept item is the entry for the device: downloads keep
  working and attach to it.
- One merge path behind every entry point, so the silent no-op cannot recur.

## Non-goals

- Merging equipment of other types (regulators, BCDs). Decided: dive
  computers only.
- Changing how duplicates are detected (serial rules stay as they are) or the
  same-serial banner's trigger.
- Explaining or renaming the "csv" computer the reporter also saw. A CSV
  import registered it; that is a separate question.
- The agent-access write `mergeComputers` keeps its registration-level
  contract.

## Anti-goals

- A merge that loses data the diver entered on either item.
- A merge that re-adds a computer's item to dives the diver had taken it off
  (issue #4846 removals).
- A merge that leaves a registration pointing at a deleted item, or two items
  for one device.
- An action that appears and then does nothing.

## Approaches considered

1. **Item-level merge everywhere (chosen).** A new service merges items given
   the one to keep, composing `mergeComputers` and `EquipmentItemFold`. The
   merge sheet is rebuilt around items. Every entry point opens it. Most work,
   one definition of merge.
2. **Extend the registration sheet.** Add hand-added items as extra rows with
   a special-case branch. Smaller diff, two survivor rules in one sheet.
3. **Route by case in the Equipment bulk bar.** Existing sheet when two or
   more registrations are behind the selection, a plain fold otherwise.
   Cannot keep a hand-added item over a registered one, which the diver
   chose; dropped.

The diver picked 1.

## Design

### Survivor rules (decided)

Given the checked items and the item to keep (`keptItem`):

- **Registrations to merge**: every registration behind any checked item.
- **Surviving registration**:
  - when `keptItem` has registrations: the one `defaultSurvivor` picks among
    them (today's rule: favourite, then most recent download);
  - when `keptItem` was added by hand: `defaultSurvivor` among all
    registrations behind the checked items;
  - when no checked item has a registration: none; this is a pure item fold.
- Every other checked item folds into `keptItem`.

### Merge service

A new service in the dive computer feature, e.g.
`DiveComputerItemMerge.merge({required List<String> itemIds, required String
keepItemId})`, returning a result with the kept item id, the folded item ids,
the surviving registration id (nullable) and the merged registration ids.
Steps, in order:

1. Validate: `keepItemId` among the items, every item exists, is type
   `computer` and belongs to one diver, and there is something to merge: two
   or more distinct items, or a single item with two or more registrations
   behind it (see "One item, several registrations"). Throw before writing
   anything otherwise.
2. If two or more registrations are involved, call
   `mergeComputers(survivorId, duplicateIds)`. Its own item fold runs as it
   does today, folding duplicates' twins into the surviving registration's
   twin.
3. If a surviving registration exists and its `equipment_id` is not
   `keptItem`, rebind it to `keptItem`. No repository method writes
   `equipment_id` today (`updateComputer` leaves it, and creation uses a raw
   UPDATE before `markRecordPending`), so this needs a dedicated method that
   writes the column, bumps `updated_at`, issues a row clock and marks the
   `diveComputers` record pending, like the other single-column setters.
4. Fold every remaining checked item (including the registration's former
   twin, now free) into `keptItem` with `EquipmentItemFold`. Unlike the
   best-effort fold inside `mergeComputers`, a refusal or failure here is
   reported to the caller.
5. Mirror the kept item onto the registration: the invariant kept by
   `EquipmentRepository._mirrorNameToDevices` and by the Connect flow's
   `_adoptBoundItem` is that a registration's name and notes are its item's.
   After the fold has combined the notes, rewrite the surviving registration's
   name and notes from `keptItem` and stage it, or data-source labels keep the
   old twin's name.
6. #4846 removals need no extra work, checked against the code:
   `EquipmentItemFold` moves only links that exist, so a dive the diver took
   the old twin off gains no `keptItem` link during the merge.
   `linkComputerGearForDive` runs only on newly saved dives, and
   `ComputerGearDiveHeal` runs once per registration id, which the survivor
   keeps. The one path to cover with a test is `orphaned_source_relinker`,
   which checks `dive|keptItem` tombstones for dives it newly gains.
   No synthetic tombstones are written.
7. Notify: invalidate the same providers `DiveComputerNotifier.merge` does,
   plus the equipment and computer item providers and the dive list.

Not atomic across steps, by design: `mergeComputers` commits its own
transaction and its item fold is already outside it. Each step leaves valid
data, so an interrupted merge leaves duplicates the diver can merge again,
never a dangling link. The service does not wrap the whole sequence in one
transaction.

### One item, several registrations (my call)

`duplicateCandidatesFor` compares registrations only, so the same-serial
banner also fires on an item whose duplicate is its own second registration
(the same unit registered on two hosts). Today its Merge folds the two
registrations and the item stays. That behaviour is kept: the service accepts
a single item with two or more registrations, merges them into the
`defaultSurvivor` among them, and folds no item. The sheet shows that item as
the only Keep row, with the number of records being combined, so the banner
never opens a sheet that cannot merge. The banner's trigger is unchanged.

### Records with no item (review)

Deleting a computer's gear item leaves the record registered with a null
`equipment_id`, permanently: only a genuine computer insert mints a twin.
Such a record joins a merge as a loose record (`looseComputerIds`): it can
be the surviving registration when the kept item was added by hand, and is
then bound to it. The sheet lists it below the items as "No Equipment item"
and it cannot be kept. Its page offers Merge through a picker of items, and
the same-serial banner includes it; the banner offers no Merge when none of
its records has an item.

### Which items qualify (my call)

An item qualifies for merging when it is type `computer`, belongs to the
active diver, and is not Wanted unless a registration stands behind it. That
is the rule `computerItemsProvider` already uses for the Dive Computers list,
applied the same way in the Equipment bulk bar, the pickers and the service,
so every entry point offers the same items. The diver may keep any qualifying
item, Wanted or not; the sheet does not change any item's status.

### Links that come back (my call)

A merge can put the kept item on a dive the diver had taken it off, when the
item folded into it is still on that dive. Example: the diver took the
hand-added item off dive X because the downloaded twin was already there, then
keeps the hand-added item; the twin's link moves to it and it is on X again.
That is the device the dive was logged with, so the link is right, and
`EquipmentItemFold` (shared with the registration merge) is left unchanged.

### Merge sheet

Rebuild the sheet around items (a new `DiveComputerItemMergeSheet`, or the
existing sheet converted; the builder's call). It takes the checked
`ComputerItem`s and returns the result or null.

- Title and intro as today, the intro counting items.
- Keep radio, one row per item: the item's name; subtitle with the serial (or
  "No serial"), dive count and connection labels from its registrations, or
  "Added by hand" when it has none. The default kept item is the one holding
  the default surviving registration, else the first checked.
- The serial mismatch warning when the registrations involved report
  different serials (`serialNumbersConflict`).
- The affected dive count, recomputed when the kept item changes. For a pure
  item fold, count the dives linked to the items being folded.
- A note that the other items' history moves to the kept one.
- Cancel and Merge; Merge shows progress and reports failure in a snackbar
  without closing, as today.

### Entry points

- **Equipment list bulk bar** (`equipment_list_content.dart`): a Merge
  action, enabled when two or more items are checked and every checked item
  qualifies (above). Keep the logic in its own file; that list file is
  already far past the size limit.
- **Dive Computers page bulk bar** (`device_list_page.dart`): the existing
  Merge opens the item sheet with the checked items. No silent cancel: with
  two or more items checked it always opens.
- **A registered computer's gear page**: the existing Merge picker lists the
  diver's other Dive Computer items (same-serial ones first, as now), including
  hand-added ones, then opens the item sheet with both.
- **A hand-added computer's gear page** (the Connect card): a Merge action
  opening the same picker. It is gated like the registered page's Merge
  (`runDiveComputerOperation` with the page's operations: unlocked, nothing
  unsaved), so the card needs that wiring passed in; today it gets none.
  Builder's call on placement within the card.
- **Same-serial banner**: unchanged trigger; its Merge opens the item sheet
  with the items behind the duplicate registrations.

After a merge: leave selection mode, show the existing snackbar wording
adjusted to items, and when the current page's item was folded away, replace
the route with the kept item's page.

### Localisation

New strings (for example "Added by hand", the item-count intro, the history
note) go into all 12 ARB files, reusing existing `diveComputer_merge_*`
strings wherever the wording still fits.

## Constraints

- Sync: every write is staged (`markRecordPending` or the fold's staging) so
  peers converge; no raw write without a clock.
- File size: new files 200 to 400 lines, none over 800; nothing new added to
  `equipment_list_content.dart` beyond the action's wiring.
- UI styling from `docs/developer/ui-conventions.md`, no literal colours or
  spacing.
- Units: none involved.
- Scale: the sheet lists every checked item and must scroll for many; the
  picker lists every computer item a diver has.

## Testing

- Service: two registered items (keep either); hand-added plus registered
  (keep either); two hand-added; three items mixing both; a single item with
  two registrations; validation failures write nothing; the registration's
  name and notes follow the kept item; #4846 removal survives a merge that
  keeps the hand-added item, including through `orphaned_source_relinker`;
  sync staging of the rebind and the mirror.
- Sheet: rows and subtitles for both kinds, default kept item, mismatch
  warning, count reload, failure keeps the sheet open.
- Entry points: Equipment bulk Merge enabled only for an all-computer owned
  selection; Dive Computers bulk Merge opens with a hand-added item checked;
  pickers list hand-added items; route replacement after a fold.

## Left to the builder

- Class and file names, and whether the old registration sheet is replaced or
  converted; remove whatever becomes unused.
- Exact copy for the new strings.
- Placement of Merge on the Connect card.
