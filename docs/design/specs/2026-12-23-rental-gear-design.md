# Rental gear and transmitters on rental cylinders

Issue: #5838. Release: v1.8.9.

## Intent

A diver who rents gear wants it on their dives without the app treating it
as gear they own. The reporter owns a 3 mm wetsuit and sometimes rents a
7 mm one: the suit on a dive matters for buoyancy and for the record, but a
rented suit has no service clock, no storage location and no purchase. Today
the only way to log it is a stand-in gear item named "Rental 7mm Wetsuit",
which the app then services, locates and counts as inventory.

The same diver rents every cylinder. Their transmitter is their own and
moves from one rented tank to the next, so it never names a cylinder, and
almost every download ends with an "unassigned transmitter" warning.

Renting is common, not an edge case: most travelling divers rent cylinders,
and many rent exposure suits or a BCD.

## Goals

- A gear item can be marked as a rental and still be put on dives.
- A rental is free of every maintenance and ownership surface: service,
  location, purchase and value, ownership reports, condition findings.
- A transmitter used on rented tanks can say so once, and every "set this
  transmitter up" prompt stops for it.

## Non-goals

- Rental cost tracking (what a rental cost per day or per trip).
- A rental mark on each tank of a dive.
- Any change to the exposure protection field on a dive (#5144), the rental
  gear memory of a dive center (#2075) or trip cylinder rental slots (#2325).

## Relation to rental gear memory

Rental gear memory (#2075) records what a dive center's rental gear was
like, as notes on the center, and was deliberately built without equipment
rows. This feature is for the other need: one rented item the diver wants
on their dives as gear, with its thickness or size. The two stay separate
here. A rental item does not create a center note and a center note does
not create an item.

## Anti-goals

- A rental must never drop out of the dive gear pickers or gear sets. That
  is the whole reason to keep the item.
- Marking an item Rental must not destroy anything: switching back restores
  the item as it was.
- No saved setting of an existing diver is rewritten.

## Approaches

Three were considered; the maintainer picked the first.

1. **Rental is a new gear Status; the transmitter switch is a new column on
   the transmitter record (picked).** Status already carries ownership
   (Wanted, #2025) and was extended the same way for Spare (#1803). It is
   stored as text, so the gear half needs no schema change. The switch is
   one defaulted column. Weakness: a rental that is later retired reads
   Retired and is no longer known to be a rental, so the cost of ownership
   report lists it (with no price). Accepted.
2. **Same Status; the switch as an attribute on the transmitter's gear
   item.** No schema change at all, but the setup form would save to two
   places and every transmitter read would need a second lookup to answer
   "is it set up".
3. **Rental as its own flag beside Status, plus the switch column.** A
   rental stays a rental when retired or lost, so reports stay exact. Costs
   two schema additions, and every surface that shows a status has to deal
   with pairs such as Rental plus Needs Service.

A per-tank rental mark on the dive was ruled out earlier: it needs a schema
change and sync work on dive tanks and a tap on every dive, where the
transmitter switch fixes the warning at its source.

## Part 1: the Rental status

### The value

`EquipmentStatus.rental`, display name "Rental", stored as `rental`. It
covers borrowed gear as well. The status picker shows it after Spare, and
when it is the selected value the editor shows the helper text: "Gear you
dive but don't own. It has no service clocks, location or purchase details."

A rental is in the kit: `is_active` is true, `gearIsActive(rental)` is true
and `EquipmentItem.isFitted` is true. So with no further work it:

- appears in the dive gear pickers and can be a member of a gear set;
- is counted in dive counts, suit statistics and buoyancy and weight
  figures, which read the gear on the dive;
- can carry size, thickness, buoyancy, weight, notes, photos, tags and
  attributes;
- can be a cylinder a transmitter is linked to ("Cylinder from gear"), a
  tank's linked cylinder, and a regulator on a tank.

An older app version reads an unknown status as Active. That is the
existing behaviour for every status added since launch and is accepted.

### The rule

Rental switches off the surfaces that maintain gear or account for owning
it. Records the diver chooses to write stay.

Add `EquipmentItem.isRental` and one named predicate for "gear the diver
maintains" (fitted and not a rental), and use that predicate at each surface
below instead of repeating the status test. The repository gets the SQL
equivalent for the queries that need it.

### What a rental loses

| Surface | Behaviour for a rental |
| --- | --- |
| Service clocks | No Service clocks card on the item page. Not in the shared active-clocks set, so no list badge, no "service due" sort value or filter match, no dashboard service or coming-due panel entry, no trip service alert, no component rollup. |
| Service schedules | Creating an item as a rental attaches no schedules. Existing schedules and service records of an item that becomes a rental are kept and ignored. They count again when the status changes. Mark as serviced and the service record dialog are not offered. |
| Notifications | No service or usage reminder is scheduled. Reminders already pending for an item when it becomes a rental are cancelled, the way they are for an item that is retired; the scheduling pass only visits the gear it schedules for, so leaving the item out of the pass is not enough on its own. |
| Location | No Location card on the item page or in the editor, no location line on list tiles, no move, lend or return flow, not listed on location pages or in "gear left here" on a dive center or buddy page, not moved by the import location linker. Location history is kept and ignored. |
| Purchase | The purchase block (date, price, seller, SKU, retailer, link, owned for) is not shown on the item page, and the purchase fields are not shown in the editor. Stored values are kept. The catalogue's estimates of a spec value such as buoyancy are unaffected: they describe the item, not owning it. |
| Reports | Left out of the inventory, cost of ownership, idle gear and service reports and the insights built on them. |
| Condition | No condition findings are raised and the Condition section is not shown. Check-ins (observations) stay: they are records the diver writes. |
| Passport pages | The same cards are left off there: on the gear passport page the service clocks, recent service and location cards; on a cylinder passport the Hydro, VIP and O2 clean card with its "Track O2 clean" action. A fill of a rental cylinder never raises the "O2 clean untracked" warning, since the fix it points to is not offered. |
| Agent access | A write that adds a service schedule to a rental is refused, as it is for wanted gear. |

Everything not listed keeps its current behaviour. In particular twin set
pairing, fill history, photos, tags, the catalogue link and data-quality
detectors treat a rental like active gear. So do trips: a rental can be
added to a trip's gear, packed through a gear set and ticked on a packing
checklist, because a diver may want "collect the rental suit" on the list.
Only the trip's service alerts leave it out, through the service rule.

### Showing the status

- Item page header: a "Rental" chip, in the place the Wanted and Sold chips
  use (`headerStatusOf`).
- Gear list: Rental joins the factory default statuses of the Equipment
  list's default view, so rentals are listed by default. A diver who saved
  a custom default view keeps it unchanged and adds Rental there when they
  want it. No migration.
- Status filter, picker status filter, conflict labels and query labels
  gain the value through the exhaustive switch in
  `EquipmentStatusDisplay.localizedName`.
- The location status offers never offer or replace Rental: add it to the
  statuses `offeredStatusAfterMove` leaves alone. (Rentals are not moved,
  so this only guards a row that became a rental after a move began.)

### Status changes

- Any status to Rental: nothing is deleted. `is_active` becomes true.
- Rental to any other status: the normal rules for that status apply, and
  the kept schedules, records, location history and purchase values are
  live again. A rental changed to Active has no auto-attached schedules if
  it was created as a rental; the item page's existing way to add service
  clocks covers that.
- Bulk status change (`setStatusForMany`) accepts Rental like any other
  status.

### Import and export

Status round-trips by enum name in UDDF and backups with no change, and
the Excel export prints the English display name "Rental". The equipment
CSV has no status column today, only Active yes or no, so a rental exported
to CSV and imported again comes back as Active, as Spare gear already does.
That is accepted here; a status column for the CSV is a separate change.

## Part 2: transmitters on rental cylinders

### Storage

A new column `transmitters.on_rental_cylinders`, `BOOLEAN NOT NULL DEFAULT
0`, added by a rung at the next schema version that is free on main and
unclaimed by an open pull request at build time (main is at 465; open pull
requests claim versions up to 474 today). The column is re-asserted in
`beforeOpen` like every other additive column. The compatibility floor does
not move: the column is additive and defaulted.

The column joins every place the `is_configured` column of v316 is carried:
the table, the entity and its `copyWith` and `props`, the repository's
companion and mapper, the sync payload, the conflict field catalogue with a
label, the agent access gear document and the generated column notes. The
agent access transmitter write gains it as an optional field, default
false. It is part of a transmitter's setup, so `withSetup` and
`withSetupOf` carry it and saving one key writes it onto the item's other
keys.

### The rule

`Transmitter.isSetUp` becomes:

    onConfiguration ||
    (isConfigured && (onRentalCylinders || equipmentId != null || volumeL > 0))

Every prompt reads that getter or `setUpSerials`, so all of these stop for
a transmitter with the switch on: the unknown-transmitter data-quality
finding, the post-download notice, the Assign button on a dive's cylinders
card, the "No cylinder set up" banner on the transmitter's item page, and
the needs-setup state on the Transmitters list.

The unknown-transmitter detector's version is not bumped. Saving a
transmitter already rescans the dives that carry its serial, which retires
the existing findings.

### The setup form

In the transmitter key editor, between Role and "Cylinder from gear":

- A switch labelled "Used on rental cylinders" with the caption "For a
  transmitter you move between rented cylinders. It counts as set up."
  (English copy says cylinder, never tank: issue #5106.)
- While it is on, the "Cylinder from gear" row and its note are hidden and
  the linked cylinder is cleared on save. Turning the switch off shows the
  row again, empty.
- Preset, volume, working pressure and material stay, as an optional
  default for the tanks a download creates. The "missing size" hint is not
  shown while the switch is on.
- The switch is not shown for a transmitter that is on a configuration's
  cylinder, where the setup fields are already explained as unused.

### Where it reads

- Transmitter section on the item page and the Transmitters list: "On
  rental cylinders", followed by the size when one is set, in place of the
  cylinder name or the no-cylinder state.
- Downloads: the registry matcher treats the entry as configured. It
  applies the role, and the size when the tank has none, and links no gear
  cylinder.
- Import summary: a tank whose transmitter serial belongs to an entry with
  the switch on is left out of the "add these cylinders to your gear"
  proposals. It is a rented tank.

### Relation to Part 1

A diver can instead make a tank item with the Rental status and pick it as
the transmitter's cylinder. That needs no extra work and names the rental
on each dive. The switch is the quick route for a diver who does not want a
stand-in item. The two are exclusive on one transmitter: the switch clears
the cylinder link.

## Constraints

- Units: sizes on the transmitter lines go through the unit formatter, as
  the existing spec line does.
- Every new string is added to all shipped locales, per the l10n workflow.
- Styling comes from the APIs in `docs/developer/ui-conventions.md`.
- A new table rung goes in `lib/core/database/migrations/`, never in
  `database.dart`; `before_open.dart` is at its line limit, so the
  backstop goes with the other child-column backstops.
- `transmitter_edit_page.dart` is already past 800 lines, so the switch
  and its caption go in their own widget file.
- Both ends of the range must work: a diver with one rental and a diver
  with dozens, phone and desktop width, long item names.

## Left to the builder

- The name and home of the "gear the diver maintains" predicate, and
  whether each service surface filters the shared active list or the
  repository offers a second query.
- The exact wording of the "On rental cylinders" line when a size is set.
- Test layout. Each row of the "loses" table and each prompt in "The rule"
  needs a test that fails without the change.

## Testing

Test first, per the repository's rules. At minimum:

- Entity: `isRental`, `isFitted` for a rental, the maintained predicate.
- Service: a rental has no clocks in the shared provider, schedules no
  notification, attaches no schedules on create, and regains its clocks
  when set back to Active.
- Location, purchase block, condition section: not shown for a rental.
- Reports: each report predicate leaves a rental out.
- Transmitter: `isSetUp` and `setUpSerials` with the switch; the column
  round-trips through the repository and the sync payload; `withSetup`
  carries it; the editor hides and clears the cylinder link; the import
  proposals leave the tank out.
- Migration: the rung adds the column with default 0 and is idempotent.
