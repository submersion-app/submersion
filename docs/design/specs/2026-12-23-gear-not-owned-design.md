# Gear the diver does not own: one "Not owned" status

Issue: #3326. Builds on #6110 (issue #5838). Status: revised and approved
2026-12-23. The first version, approved the same day, gave this gear
a status of its own, `notOwned`.

## Why it was revised

#6110 adds a **Rental** status for rented and borrowed gear, which stays in the
kit. The first version of this design added a **Not owned** status for rented,
borrowed and tried gear, which stays out of it. A diver would have had two
statuses for one thing. The maintainer chose one status for both, with a switch
on each item that says whether it is kept with the diver's own gear.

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
- Let gear rented again and again sit with the diver's own gear, in sets, trips
  and the main picker list, and keep gear used once out of the way.
- Turn it into owned gear later, keeping its earlier dives.

## Non-goals

- No change to a dive center's rental notes (#2075). They record what to ask
  for next time; this records what was used on a dive.
- No links from an item to a buddy or dive center record. "From" is text.
- No "use on a dive" for another diver's scanned gear tag.
- No new handling of rented cylinders. A dive's Tanks card already records a
  cylinder without a gear item, and #6110's **Used on rental cylinders** switch
  covers the transmitter. Both stay as they are.
- No way for the agent to change the switch. It writes the status only.
- No per-dive notes. Notes belong to the item; the check on the dive's gear row
  (OK or issue) already covers one dive.

## Anti-goals

- An item the diver never owned must never raise a service reminder or count in
  a gear value. With its switch off, it must not count in an item total either.
- An item on a dive must never disappear from that dive because of its status.
- A diver who never uses the feature sees no new clutter beyond one row in the
  dive's gear picker and one status in lists of statuses.

## Decisions made with the maintainer

| Question | Decision |
| --- | --- |
| Who it serves | Any gear that is not the diver's: rented, borrowed or tried |
| Storage | One `EquipmentStatus` value on a normal equipment item, shared with #6110 |
| In the kit or not | A switch on each item, **Keep with my gear** |
| Rented cylinders | Left as #6110 has them |
| Screens and rules | The mockups and the table under "Where it counts" |

## Approaches considered

| | Approach | Trade-off | Outcome |
| --- | --- | --- | --- |
| 1 | One status, with a switch per item for being in the kit | Serves the suit rented every trip and the BCD tried once. One more control on the item. | **Chosen** |
| 2 | One status, always in the kit | No switch, but every item tried once stays in the gear list and the pickers, which #3326 asked to avoid. | Dropped |
| 3 | One status, never in the kit | No switch, but a suit rented every trip is lost from sets and trips, which #5838 rules out. | Dropped |
| 4 | Two statuses, Rental and Not owned | No rework, but two names for the same gear. | Dropped |

Links from "From" to a buddy or dive center record, and a separate table for
borrowed gear, were weighed for the first version and stay dropped.

## Data

- **The status** is #6110's `EquipmentStatus.rental`, stored as `rental`. This
  branch's `notOwned` value is removed; it was never released. The display name
  becomes "Not Owned" in English and the matching words in the other languages,
  because "Rental" is wrong for borrowed or tried gear. Code keeps the names
  `rental` and `isRental`.
- **The switch** is the existing `is_active` column: on is `true`, off is
  `false`. No schema change.

| Predicate on `EquipmentItem` | Meaning |
| --- | --- |
| `isRental` | The status is `rental`, whatever the switch says |
| `isMaintained` (#6110) | In the kit and the diver's own |
| `isOutsideKit` | Wanted, or `isRental` with the switch off |
| `isFitted` | True for a rental with the switch on, false with it off |
| `hasLeftKit` | False for every rental: it was never owned, so it has not left |

- `rental` joins `_ownInactiveStatuses`, so an item with the switch off reads
  Not owned and not Retired, in labels, filters and ended ownership.
- **Saving.** `is_active` follows the status, as today, except that a rental
  keeps the value its switch has.
- **Service schedules.** A new item gets its default clocks whatever its status,
  and they are ignored while it is a rental. This replaces #6110's rule that a
  rental is created with none: with that rule, gear the diver later buys would
  have no clocks at all.
- **Older versions** read the status as Active. They still honour `is_active`,
  so an item with the switch off shows there as Retired, and one with it on as
  Active. An edit saved there can overwrite the status. Accepted, as it is for
  every status added since launch.
- "From" is a curated text attribute, key `borrowed_from`, on every equipment
  type, in the attribute catalog's `ownership` group beside
  `ownershipEndDate`. It is shown only while the item is a rental, and keeps its
  value when the status changes.

## The switch

**Keep with my gear**, under the status in the item's editor, shown only while
the status is Not owned. Its caption reads "In your gear list, sets and trips.
When off, it is only offered when you log a dive." It replaces the helper text
#6110 shows there, apart from "It has no service clocks, location or purchase
details."

| How the item gets the status | Switch starts |
| --- | --- |
| **Add gear you don't own** on a dive | Off |
| Status chosen in the item's editor, or set by the agent | On; an item already Not owned keeps its value |
| Import | As the file says; on when it says nothing |

- Changing the status away and back in one edit brings back the stored value.
- Turning it off removes nothing. Sets and trips that name the item keep it, and
  skip it as they skip Wanted gear, until the switch is on again.

## Logging it on a dive

### Gear picker

`EquipmentPickerSheet` gains an option, off by default, set only by callers that
log what a dive used: the dive page's Equipment card and bulk dive edit. While
it is on:

- An **Add gear you don't own** row sits at the top of the list.
- Items with the switch on are listed with the diver's own gear, with a **Not
  owned** badge.
- A **Not owned** section follows, for items with the switch off, most recently
  used first, then never used, then by name. Each row shows the item, where it is
  from, and its number of dives.
- The section shows five items, then **Show all (n)**, which expands in place.
  The section is hidden when there are none.
- The picker's type and status filters apply to this section too, and a filter
  lists every match rather than the first five. The Not owned status filter
  lists items from both places.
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
- **Add to dive** creates the item for the dive's diver, with the switch off, and
  puts it on the dive, or on every selected dive in bulk edit.
- The item is a record of its own, saved at once, like a set saved from a dive:
  it stays if the dive's edits are cancelled, and is offered next time.
- If saving fails, the sheet stays open with its text and shows the error.

### Tank regulator

The regulator dropdown on a tank (`tank_regulator_pickers.dart`) lists items
with the switch off after the diver's own gear. Every item not owned is marked
"Not owned", whichever way its switch is set. The dropdown does not create them.
A regulator already chosen on the tank always reads by name, never "None".

### Dive page

In the dive's gear list the item reads like any other, with "From ..." in its
subtitle and a **Not owned** badge. It has the same check-in chip and opens its
own page. It never shows a service state.

## The item's page

The page is the same whichever way the switch is set.

- The header badge reads **Not owned**.
- "From" is shown.
- Hidden: the purchase record (including price and seller), purchase date, owned
  for, serial number, value estimate, service clocks and history, reminders,
  location, condition findings, and the gear tag. Hidden values are kept, not
  cleared.
- A cylinder keeps its passport card, for its fills, without the service parts,
  as #6110 has it.
- "Installed in" is shown while the switch is on, and hidden while it is off.
- Reminders already armed are cancelled when the item becomes a rental, by any
  route, including sync.
- Its dives, photos, notes, tags, attributes and check-ins work as for any item.
- **I own it now** sets the status to Active, and the purchase date to today
  when it is empty. It sits where **Mark as purchased** sits for a wishlist item
  (the header card's editor) and is saved with the item's edits. The first
  version called it "Add to my gear", which reads like the new switch.
- Changing the status by hand, or by the agent, from Not owned to one that means
  the diver has the item (any but Not owned, Wanted, Retired, Sold or Lost) also
  sets an empty purchase date to today. Service clocks start there, so a newly
  bought item is not overdue at once.
- A wishlist item changed to Not owned was not bought, so it gets no date.
- Dives before the purchase count in statistics, not in service clocks.

## Where it counts

Three rules decide every surface:

1. A surface about **what happened on a dive** counts the item, whatever the
   switch says.
2. A surface about **looking after or owning gear** leaves it out, whatever the
   switch says.
3. A surface about **the diver's kit**, what they have to hand and choose from,
   follows the switch.

| Always counted | Never counted | Follows the switch |
| --- | --- | --- |
| The dive's gear list, exports, sync, backups | Service clocks, reminders, service reports | Equipment list's default view, and its "3 of 40" total |
| Dive search and saved filters by item or gear type | Gear values, cost and inventory reports | Item counts on the equipment summary |
| Suit statistics and a dive's exposure protection | Location, moving and lending | Sets: the member picker, applying a set, Save as set |
| Weight and buoyancy of dives that used it | Condition findings and reported issues in Insights | Trip gear, checklists and pre-dive sessions |
| Global search, with its status shown | Idle gear and cost of ownership | Dive planner, weight planner and cylinder configurations |
| Equipment list filtered to Not owned | "Gear bought from" on a buddy's or dive center's page | Most used gear |
| Media, incident and nav track gear pickers and links | Firmware update checks and the gear catalogue review | Prefilling a new tank's regulator from the last dive |
| Dive Computers and Transmitters lists, once a registered device uses it | **Share all** in settings | Being fitted to other gear, or having parts fitted to it |

Once the diver owns the item, all of its dives count in its statistics,
including those before it was bought.

### Call sites

This branch already tests `isOutsideKit` and `isNotOwned` at each surface. The
rebuild on #6110 turns them into its predicates by the three rules:

- **Rule 3** surfaces keep `isOutsideKit`. SQL that named `notOwned` becomes a
  test for `rental` with `is_active` false; a query that already asks for
  `is_active` true needs no status test.
- **Rule 2** surfaces use #6110's `isMaintained` or `isRental`.
- **Rule 1** surfaces test neither.

Traps found while building the first version, which still hold:

- **Device matching** (`matchComputerItem`, `matchTransmitterItem` in
  `device_gear_heal.dart`) skips `wanted` but must match every rental. If it
  skipped a borrowed computer already logged, the download would create a second
  item, counted as owned. The matched item keeps its status and its switch.
- `diveGearTypesProvider` and the dive search gear chips keep offering it.
- The incident and nav track gear pickers read active gear only, so they add
  items with the switch off.
- The summary's Wanted cards count `isWanted` alone.
- Agent writes decide "in the kit" from the status alone (`inKitSoFar`,
  `nextItem` in `equipment_item_rules.dart`), and must read the stored switch
  for a rental.

### Sharing between profiles

- **Share all** in settings skips every item not owned, so one diver's rentals do
  not fill another profile.
- One shared by hand appears in the other profile where its switch puts it, with
  the owner's chip, as shared gear does elsewhere.

### Lists and filters

- The status filter's **Not owned** chip lists every such item, whichever way its
  switch is set. While the list is filtered to it, the count is of these items
  ("5 items").
- The default view lists items with the switch on, and never one with it off.
  The status is in the factory default set, as #6110 has it. No saved view is
  rewritten.
- The Retired filter never includes them (`_retiredView` in
  `equipment_filter_query.dart`, `getRetiredEquipment`,
  `getEquipmentByStatus(retired)`, `departedStatusOf`).
- **Retire and Reactivate move the switch** (decided 2026-12-24). Retire turns
  it off, Reactivate turns it on, and each is offered only when it would change
  something. The status stays Not owned and no **Retired on** date is set, so
  gear that is not the diver's never comes back as theirs. Retired is left out
  of the status list while the item is Not owned, and an agent write that sets
  it is refused with the reason, since the plan the diver approves would
  otherwise name a status that is not stored. A rental retired in #6110 is
  stored the same way, so it needs no conversion.
- **Save as set** leaves out items with the switch off and says how many it left
  out. With nothing else on the dive, the button is disabled.

## Exports and imports

UDDF and backups already carry the status by name and `is_active`, so the switch
travels with no change. A backup writes "From" as `<borrowedfrom>` beside the
item's passport id. A UDDF file made to share leaves "From" out, because it can
name a person.

The equipment CSV ends with a Status column holding each item's status by its
English name, as its Type column does. For an item with status "Not Owned", the
Active column holds the switch, and a blank there means on. A file without the
Status column, or with a status Submersion does not know, imports by its Active
column alone.

## Text

In all 12 app languages:

- Changed from #6110: the status name, and the helper text under the status.
- New here: the switch and its caption, and **I own it now**.
- Kept from the first version: the add row, the section title, the add sheet's
  title, fields and button, "From {name}", and the Save as set notice.

The transmitter switch keeps its "rental cylinders" wording: those cylinders are
rented. `docs/user/equipment.md` describes one status, the switch, and logging
rented, borrowed or tried gear.

## Testing

Tests come first. The tests of both branches stay, changed to the one status. On
top of them:

- Each row of "Where it counts": counted, left out, or following the switch, with
  the switch on and off.
- Entity: the predicates table, and Not owned, never Retired, with the switch
  off.
- Switch: its starting value on each route in "The switch", the stored value
  back after a status changed away and back, and nothing lost from sets and
  trips by turning it off and on.
- Picker: an item with the switch on sits with the diver's gear, one with it off
  in the section, and none appears twice.
- **I own it now**: becomes Active, sets an empty purchase date, keeps an
  existing one, and has its default service clocks, not overdue. The same for a
  status changed by hand and by an agent write.
- An agent status write leaves the switch of an item already Not owned alone,
  and one that sets Retired on such an item is refused.
- Retire and Reactivate on an item Not owned move the switch alone.
- Devices: a download from a computer or transmitter already logged as Not owned
  keeps that one item, its status and its switch.
- UDDF and CSV: the status, the switch both ways, and "From" survive an export
  and import.

Check the picker, the gear list and the dive's gear list at both ends: no owned
gear and one rental, and 100 owned items with 60 that are not owned, half of
them kept, at phone and desktop widths, in light and dark.

## Left to the builder

- The badge's look, using the app's existing status badges and colours.
- Whether SQL for "a rental with the switch off" gets one shared helper.

## Landing

1. #6110 merges first, after a merge from main to clear its conflicts. Nothing
   in it needs to change for this design.
2. This branch is rebuilt on it, replacing `notOwned`, and opens as one pull
   request closing #3326. It has no schema change of its own.
3. Both ship in the same release, so no diver sees "Rental" and then another
   name for it.
