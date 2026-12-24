# Gear the diver does not own: "Not owned" status

Issue: #3326. Status: approved 2026-12-23.

## Intent

A diver who dives with gear that is not theirs (rented from a dive center,
borrowed from a friend, tried at a test event) has no good way to record it.
Gear on a dive must be an inventory item, so they either add it as Active, and
it then counts as owned everywhere, or leave it off and lose the record.

The request came from a diver who tries gear at test events. The same feature
serves divers who rent on every trip, including many new divers, so it is built
for both: rare use must stay out of the way, and frequent use must be quick.

## Goals

- Add gear the diver does not own to a dive, from the dive, in a few seconds.
- Use the same item again on later dives without typing it again.
- Keep it out of everything that means "gear I own".
- Turn it into owned gear later, keeping its earlier dives.

## Non-goals

- No change to a dive center's rental notes (#2075). They record what to ask
  for next time; this records what was used on a dive.
- No links from an item to a buddy or dive center record. "From" is text.
- No use of these items in sets, trips or the dive planner.
- No "use on a dive" for another diver's scanned gear tag.
- No rented cylinders as gear items. A dive's Tanks card already records a
  cylinder's size, material, gas and pressures without a gear item. The "My
  cylinders" picker and the tank's link and add-to-gear actions stay for owned
  cylinders.
- No per-dive notes. Notes belong to the item; the check on the dive's gear row
  (OK or issue) already covers one dive.

## Anti-goals

- An item the diver never owned must never raise a service reminder, or count
  in an item total or a gear value.
- An item on a dive must never disappear from that dive because of its status.
- A diver who never uses the feature sees no new clutter beyond one row in the
  dive's gear picker and one status in lists of statuses.

## Decisions made with the maintainer

| Question | Decision |
| --- | --- |
| Who it serves | Any gear that is not the diver's: rented, borrowed or tried |
| Storage | A new `EquipmentStatus` value on a normal equipment item |
| Rented cylinders | Left out: the Tanks card already records them |
| Screens and rules | The mockups and the counted / left out table, described below |

## Approaches considered

| | Approach | Trade-off | Outcome |
| --- | --- | --- | --- |
| 1 | New equipment status, "From" as text | Photos, notes, sync, exports and the dive's gear list already work with equipment items. No database change. Every "owned gear" surface must leave it out. | **Chosen** |
| 2 | The same status, plus links to a buddy or dive center | Names stay current, and a center could list gear used there. Needs a schema rung and delete, merge and sync handling. The dive usually names its center and buddies already. | Can be added later without rework |
| 3 | A separate borrowed-gear table | Cannot leak into the inventory, but the dive page, tanks, exports, sync and statistics must each learn a second kind of gear, and buying an item means converting it. | Dropped |

## Data

- `EquipmentStatus.notOwned('Not Owned')`, declared after `wanted` in
  `lib/core/constants/app_enums.dart`. Stored by name in the existing text
  `status` column: no schema version and no migration rung.
- Stored with `isActive = false`, as `wanted` is. The saving rule becomes
  `isActive = status not in {retired, sold, wanted, notOwned}`, in the item
  editor (`gear_item_edit_fields.dart`) and in the agent write rules
  (`equipment_item_rules.dart`).
- **Older versions:** a synced device that does not know the value reads it as
  Active but still honours `isActive = false`, so it shows the item as Retired,
  never as gear in use. An edit saved there can overwrite the status; Wanted
  has the same limit, and it is accepted.
- "From" is a new curated text attribute, key `borrowed_from`, on every
  equipment type, in the attribute catalog's `ownership` group beside
  `ownershipEndDate`. Like that field, it is shown only while the status calls
  for it (here `notOwned`), and keeps its value when the status changes.
- `EquipmentItem` gains `isNotOwned` (status is `notOwned`) and `isOutsideKit`
  (`isWanted || isNotOwned`). `isFitted` is false for both. `hasLeftKit` is
  false for both, because gear that was never owned has not left the kit.
- `notOwned` joins `_ownInactiveStatuses`, so `effectiveStatus` reads Not owned.
  Without that, an inactive item with this status reads as Retired, in labels,
  in the picker's filter and as ended ownership.
- `notOwned` is not added to `endsOwnershipStatuses`: there is no ownership to
  end.

## Logging it on a dive

### Gear picker

`EquipmentPickerSheet` gains an option, off by default, set only by callers that
log what a dive used: the dive page's Equipment card and bulk dive edit. While
it is on:

- An **Add gear you don't own** row sits at the top of the list.
- A **Not owned** section follows the diver's own gear, most recently used
  first, then never used, then by name. Each row shows the item, where it is
  from, and its number of dives.
- The section shows five items, then **Show all (n)**, which expands in place.
  The section is hidden when there are none.
- The picker's type and status filters apply to this section too, and a filter
  lists every match rather than the first five.
- An item already on the dive is not offered, as for owned gear.
- With no owned gear at all, the picker shows the add row and this section, not
  only the "No equipment yet" message. A new diver who rents everything starts
  here.

### Add sheet

Fields: type and name (required), from and notes (optional).

- Type uses the existing equipment type picker, preset when the picker is
  filtered to one type.
- "From" suggests the active diver's buddies and dive centers while typing.
  Picking one writes its name as text. Anything else typed is kept.
- **Add to dive** creates the item for the dive's diver and puts it on the
  dive, or on every selected dive in bulk edit.
- The item is a record of its own, saved at once, like a set saved from a dive:
  it stays if the dive's edits are cancelled, and is offered next time.
- If saving fails, the sheet stays open with its text and shows the error.

### Tank regulator

The regulator dropdown on a tank (`tank_regulator_pickers.dart`) lists items
that are not owned after the diver's own, marked "Not owned". It does not create
them. A regulator already chosen on the tank always reads by name, never "None".

### Dive page

In the dive's gear list the item reads like any other, with "From ..." in its
subtitle and a **Not owned** badge. It has the same check-in chip and opens its
own page. It never shows a service state.

## The item's page

- The header badge reads **Not owned**.
- While the status is `notOwned`, "From" is shown, and these are hidden: the
  purchase record (including price and seller), purchase date, serial number,
  service clocks, reminders, value estimate, gear tag, and "installed in".
  Hidden values are kept, not cleared. Reminders already armed when the status
  is set are cancelled, as they are for retired, sold and wanted gear.
- Its dives, photos, notes, tags and attributes work as for any item.
- The condition card is hidden, as rule 2 below has it.
- **Add to my gear** sets the status to Active, and the purchase date to today
  when it is empty. It sits where **Mark as purchased** sits for a wishlist item
  (the header card's editor) and is saved with the item's edits.
- Changing the status by hand from Not owned to one that means the diver has the
  item (any but Not owned, Wanted, Retired, Sold or Lost) also sets an empty
  purchase date to today. The agent write rules do the same, as they already do
  for Wanted. Service clocks start at the purchase date, or at the date the item
  was created when there is none, so without this a newly bought item could be
  overdue at once.
- An item a diver once added as a workaround can be set to Not owned.
- Dives before the purchase count in statistics, not in service clocks: a clock
  with no service record starts at the purchase date.

## Where it counts

| Counted or offered | Left out |
| --- | --- |
| The dive's gear list, exports, sync, backups | Equipment list's default view, and its "3 of 40" total |
| Dive search and saved filters by item or gear type | Equipment summary totals and values (no card of its own) |
| Suit statistics and a dive's exposure protection | Sets: the member picker, applying a set, Save as set |
| Weight and buoyancy of dives that used it | Service clocks, reminders, service reports, firmware checks |
| Global search, with its status shown | Every section of the Insights equipment page: most used, idle, cost of ownership, condition and reported issues |
| Equipment list through its status filter | Inventory, value and cost reports |
| Media, incident and nav track gear pickers and links | Trip gear, checklists, pre-dive sessions, dive planner, weight planner, cylinder configurations |
| Dive Computers and Transmitters lists, once a registered device uses the item | Prefilling a new tank's regulator from the last dive |
| | "Gear bought from" on a buddy's or dive center's page |

Two rules resolve anything not listed:

1. A surface about **what happened on a dive** counts it.
2. A surface about **what the diver has or should do with their gear** does not.

After **Add to my gear**, all of the item's dives count in its statistics,
including those before it was bought.

### Differences from Wanted

Wanted already marks almost every "left out" surface. Most call sites change
from `isWanted` to `isOutsideKit`, and SQL that excludes `wanted` also excludes
`notOwned`. These must **not** follow Wanted, because a wishlist item is never on
a dive and this one is:

- `diveGearTypesProvider` and the dive search gear chips
  (`refine_gas_equipment_group.dart`) keep offering it.
- **Device matching** (`matchComputerItem`, `matchTransmitterItem` in
  `device_gear_heal.dart`) skips `wanted` but must keep matching `notOwned`.
  Downloads use it too: if it skipped a borrowed computer already logged as Not
  owned, the download would create a second item, Active and counted as owned.
  The matched item keeps its status. A borrowed computer never logged before is
  still added as owned, as today; the diver can set it to Not owned.
- The incident and nav track gear pickers read active gear only, so they need to
  add these items.
- **Most used gear** (`InsightsRepository.getMostUsedGear`) has no status rule
  today and needs one, for `notOwned` only.
- The summary's Wanted cards count `isWanted` alone.

These name the status directly, so a search for `isWanted` misses them. Each
takes `notOwned` beside `wanted`, by the rules above:

- `trip_checklist_gear_link.dart`, `equipment_item_rules.dart`,
  `equipment_passport_rules.dart`, `service_schedule_writes.dart`
- `dive_repository_gear_sets.dart`, `dive_repository_impl.dart`
  (`_activeIdsAmong`), `gear_expansion.dart` (`isGearActive`),
  `equipment_visibility_queries.dart` (`usableSetMemberIds`)
- `equipment_repository_impl.dart` (`reactivateEquipment`,
  `getLastRegulatorsForPreset`), `equipment_location_move_repository.dart`,
  `location_status_offer.dart`
- `cylinder_passport_repository.dart`, `gear_bought_from.dart`,
  `device_item_providers.dart` (which keeps its exception for an item a
  registered device uses)

### Sharing between profiles

- **Share all** in settings skips these items, so one diver's rentals do not fill
  another profile.
- One shared by hand appears in the other profile's **Not owned** section, with
  the owner's chip, as shared gear does elsewhere.

### Lists and filters

- The status filter gains a **Not owned** chip, which lists only these items.
- While the list is filtered to Not owned, its count is of these items ("5
  items"), not "5 of 0 items" for a diver who owns no gear.
- The Retired filter never includes them (`_inactiveByDesign` in
  `equipment_filter_query.dart`, `getRetiredEquipment`,
  `getEquipmentByStatus(retired)`, `departedStatusOf`).
- The default view's setting offers the status; the factory default leaves it
  out, so no stored setting changes.
- Retire and Reactivate are not offered for these items in bulk actions.
- Moving one to a place never offers a new status.
- **Save as set** leaves these items out and says how many it left out. With
  nothing else on the dive, the button is disabled.
- A set member later changed to Not owned is skipped when the set is applied,
  as a Wanted member is.

## Exports and imports

The status and `isActive` already travel by name in UDDF. Attributes do not, so
a backup writes "From" as `<borrowedfrom>` beside the item's passport id, and an
item restored from one comes back as Not owned with its "From". A UDDF file made
to share leaves "From" out, because it can name a person. The equipment CSV
carries every attribute, and ends with a Status column holding each item's
status by its English name, as its Type column does, so an item imported from
one keeps its "From" and stays Not owned. A file without that column, or with a
status Submersion does not know, imports by its Active column alone.

## Text

New strings, in all 12 app languages: the status name, the add row, the section
title, the add sheet's title, fields and button, "From {name}", **Add to my
gear**, and the Save as set notice. "Show all" reuses an existing string if one
fits. `docs/user/equipment.md` gains the status and a short section on logging
rented, borrowed or tried gear.

## Testing

Tests come first, by file:

- Repository and query: left out of active, retired and default-view reads;
  returned by its own status; not returned by Retired.
- Entity: `isFitted`, `hasLeftKit`, `isOutsideKit`, and the saving rule.
- Picker: section order, five then Show all, filter shows every match, hidden
  when empty, absent for callers that do not opt in, usable with no owned gear.
- Add sheet: required fields, typed and suggested "From", the item survives a
  cancelled dive edit, a failed save keeps the text.
- Dive: the badge and "From" show, the item stays on the dive after its status
  changes, and a tank's regulator still reads by name.
- Sets: Save as set and set apply both leave it out.
- Devices: a download from a computer or transmitter already logged as Not owned
  keeps that one item and its status.
- Sharing: Share all skips these items; one shared by hand shows in the other
  profile's section.
- Statistics: left out of most used, idle and cost; counted in suit statistics
  and dive search.
- Add to my gear: becomes Active, sets an empty purchase date, keeps an
  existing one, and earlier dives then count in most used gear. Its service
  clocks start at the purchase date and are not overdue. The same holds for a
  status changed by hand and by an agent write.
- UDDF: status, `isActive` and "From" survive an export and import.

Check the picker and the dive's gear list at both ends: no owned gear and one
rental, and 100 owned items with 60 that are not owned, at phone and desktop
widths, in light and dark.

## Left to the builder

- The badge's look, using the app's existing status badges and colours.
- Whether the "From" field shares code with `EquipmentSellerField`.
- How the last use and dive count are read for the picker, in one query for the
  whole section rather than one per item.

## Size

One pull request, closing #3326. No schema change.
