# Fill cards

Issue: #6093. Related, not addressed here: #5797 (scrubber repack as a
consumable).

## Intent

A diver who owns tanks often buys a prepaid fill card at a home shop: 8
nitrox fills, 10 trimix fills, paid up front and punched once per cylinder
filled. Today the app cannot say how many fills are left on a card or what
the gas for a dive cost. This feature lets a diver keep each card as a gear
item, say which card each tank on a dive was filled from, see what is left,
and see each dive's share of the card's price.

Who it serves: divers who fill their own tanks at a shop, on every local
dive. A diver on rental tanks, or with no fill card, must see nothing new.

## Goals

- A fill card is a gear item with a capacity in fills, a gas kind, a price,
  the shop it came from and an optional expiry date.
- Each tank on a dive can name one card and how many fills it took.
- Fills left is always worked out from the links, never stored.
- A dive shows its fills and their share of the card price beside its own
  cost. The card's price counts as dive spending on the day it was bought.
- Air, nitrox and trimix cards stay apart: the kind sorts the tank's card
  picker and drives a one-tap suggestion.
- A card with fills left reminds the diver before it expires.

## Non-goals

- A general "consumable" framework. Scrubber repacks (#5797) run on hours
  and have other rules; nothing here is built to be shared with them.
- A typed price per fill. Only the card's price is entered.
- A dated list of fills that are not on a logged dive. One number covers
  them.
- Retiring a used-up card automatically.
- Setting a card on many dives at once (bulk edit), carrying the
  tank-to-card link in CSV or UDDF, and new query-language fields.
- Expiry notifications on desktop or web: the app delivers reminders on
  iOS and Android only.
- Fills left "as of" a past date. Counts are always as of now.
- Splitting a shared card's price between profiles. The owner paid for it.

## Anti-goals

- A diver with no fill card sees a new field, row or prompt anywhere.
- A card is linked to a tank without the diver's tap.
- The same money is counted twice (in gear reports and in dive spending, or
  in a dive's own cost and its fill share).
- A fills-left counter is stored and can disagree between two devices.
- A fill card is offered as gear worn on a dive.

## Approaches

1. **A gear item (chosen).** `fillCard` joins `EquipmentType`, in the
   existing Consumables family beside batteries and O2 cells. Purchase
   date, price, currency and seller dive centre are gear fields already;
   capacity, gas kind, other fills used and expiry are per-type attributes;
   a tank links to its card through two new `dive_tanks` columns. No new
   synced table and no new list or edit screens. The cost is keeping a card
   out of the places that assume gear is worn on a dive.
2. **Its own Fill cards page.** A new synced table and its own list, detail
   and edit screens. Clean separation and nothing to exclude, but several
   times the code for the same result on screen (a new synced table touches
   about ten sync files and eleven guard tests).
3. **Stretch trip dive packages to work without a trip.** Rejected: a
   package belongs to a trip and counts dives, and a fill is used per tank.

The maintainer chose 1 from side-by-side mockups: least code, and the card
is found where the rest of a diver's kit is.

## Decisions made by the maintainer

| Question | Decision |
| --- | --- |
| What uses a fill | Each tank on a dive, not the dive |
| Fills per tank | A count on the link: 1 by default, 2 for a twin set, editable |
| Price reaching a dive | The card counts as spent on the day bought; the dive shows its share as a line beside Cost; the dive's own cost is untouched and still counts |
| Entering the price | The gear item's purchase price and currency only; price per fill is derived and shown |
| Fills not on a logged dive | One "Other fills used" number on the card |
| Gas kind | Air, Nitrox, Trimix or Any gas; sorts the picker, never blocks a pick |
| Suggestion | One tap, never applied unasked; offered on any tank without a card (rules below) |
| Used-up card | Stays, reads "Used up", leaves the picker and suggestions; the diver retires it by hand |
| Expiry | Optional date; reminder 30 days before and on the day, phones only; "Expires in N days" text on every platform |
| Gear reports | Dive spending only: a card is left out of Cost of ownership and the inventory value |
| Home | Gear item in the Consumables family |
| Sharing | A card shared with another profile works there too; unsharing or transferring keeps the links already on dives |

## Data model

### The card

A row of `equipment` with `type = 'fillCard'`. Existing fields it uses:
name, status, notes, `purchaseDate`, `purchasePrice`, `purchaseCurrency`,
`sellerDiveCenterId`, and the purchase attributes (retailer).

New per-type attributes in `equipment_attribute_catalog.dart`:

| Key | Kind | Meaning |
| --- | --- | --- |
| `fill_capacity` | number, whole, 1 or more | Fills the card was sold with |
| `fill_gas_kind` | choice: `air`, `nitrox`, `trimix`, `any` | Unset reads as `any` |
| `other_fills_used` | number, whole, 0 or more | Fills used that are on no logged dive |
| `expires_on` | date | A calendar day, which may be in the future |

The date attribute kind stops at today in the edit form. It gains a
per-attribute "may be in the future" switch, used by `expires_on` only. Its
value is that day's midnight in UTC, so a card expires on the same day in
every timezone; the other dates keep their local midnight.

A card does not show the universal Buoyancy and Dry weight attributes or
the appearance attributes.

### The link

Two new nullable columns on `dive_tanks`:

- `fill_card_id TEXT REFERENCES equipment(id) ON DELETE SET NULL`, indexed.
- `fill_card_fills INTEGER`: null when there is no card, 1 or more when
  there is.

`DiveTank` gains `fillCardId` and `fillCardFills` with `copyWith` support
(including clearing). Every place that rebuilds a tank from its fields
carries them, as `tripCylinderId` is carried.

Before a tank write, a link that is new or changed is checked as the trip
cylinder link is: the card must exist, be a fill card and be visible to the
dive's diver profile (owned by it, or shared with it through
`equipment_shares`), or the link and count are dropped. A link the tank
already had in storage is kept as long as the card still exists and is a
fill card, whoever owns it now: the fill happened, so unsharing or
transferring a card must not make fills left rise. A count below 1 on a
linked tank is stored as 1. A hose row never has a card.

### Derived, never stored

A pure function over a card and its linked tanks gives:

- `capacity`: `fill_capacity`, or unknown.
- `usedOnDives`: the sum of `fill_card_fills` over the card's linked tanks
  on logged dives of every profile (planned dives and open drafts do not
  count, as with trip packages).
- `otherUsed`: `other_fills_used`, or 0.
- `left = capacity - usedOnDives - otherUsed`; `usedUp` when `left <= 0`;
  `over = max(0, -left)`.
- `pricePerFill = purchasePrice / capacity` when both are known and the
  capacity is above 0, in `purchaseCurrency`.

With no capacity the card shows "N used", is never used up and has no
price per fill. Linking is never refused for lack of fills: a card can go
over, and reads "Used up, 1 over".

A dive's fill share is the sum, over its tanks with a card, of
`fills * pricePerFill`, kept apart per currency. A tank whose card has no
price per fill adds fills but no money.

### Schema and sync

- One new rung above main's newest, numbered when the plan is written,
  with a column helper, a `beforeOpen` backstop, the index in
  `expected_structure.dart` and `performance_indexes.dart`, and a migration
  test on the v590 model.
- `minimumCompatibleSchemaVersion` rises to that rung, following the
  project's rule for a synced nullable column where null is a real value:
  an older build would drop the link and later publish null, erasing it
  everywhere. Older builds are held until they update. An older build also
  reads the unknown gear type as `other`, which the same hold covers.
- `fillCardId` joins the sync parent refs and the conflict reference map
  with a "Fill card" label; `fillCardFills` joins the conflict field
  catalogue; `alsoClearedWithParent` clears the count with the card.
- Wherever a card goes, both columns are nulled, the tank's clock is
  stamped and the tank is staged for sync, because `SET NULL` reaches no
  peer: deleting the gear item (`clearCylinderGearLinks`), deleting a
  diver, and applying a remote tombstone for the card.

### Copies, splits and merges

A fill happened once, so a copied tank row must not count it twice.

- The starter cylinder of a new dive and the bulk tank template: no card.
- Splitting or uncombining a dive: a tank that lands in both parts keeps
  its card on the first part that breathed it only.
- Consolidating or combining dives, and merging a dive's duplicate
  cylinders: each tank row keeps its own link. Where two tank rows fold
  into one, they are two recordings of one cylinder that was not refilled,
  so the result takes the card of the first that has one, and if both name
  the same card the larger count, never the sum.
- Bulk tank undo validates a restored link like any other write.
- A tank with a card counts as edited by the diver, so a reparse or the
  unused-gas cleanup does not drop it.

### Sharing and transfer

A fill card keeps the Share and Transfer actions every gear item has.

- A card shared with a profile is listed in that profile's gear, tank
  picker and suggestions, and fills from both profiles' dives count
  against it.
- The card's price is dive spending of its owner only. A dive of either
  profile shows its fill share.
- Unsharing or transferring a card leaves the links already on dives in
  place; it only stops new links from a profile that can no longer see it.
- On the card's page, "Dives on this card" lists the dives the viewing
  profile can open; fills on other profiles' dives are summed in one
  "N fills on other profiles' dives" row.
- The expiry reminder follows the profile the device schedules reminders
  for, as other gear reminders do, for cards that profile owns.

### Turning an existing item into a fill card

A diver may already keep a card as an "Other" item. Changing an item's type
to Fill card is allowed, and "fill card", "air card", "gas card" and "punch
card" join the type synonyms so the name-based retype offer finds it. The
item's old dive gear rows and set memberships are left as the diver made
them; the item is simply not offered for new ones.

## What the diver sees

### Gear list and type picker

"Fill card" appears in the type picker's Consumables family. In the gear
list a card's second line reads in this order of precedence: "Used up"
(with "N over" when over), "Expired {date}", "Expires in N days" (30 days
or fewer), else "N of M left" (or "N used" with no capacity). A non-active
status goes before it on the same line ("Retired · Used up"); a card only
on the wishlist shows its status alone. Service, condition and firmware
badges never show for a card.

### Card detail page

A new "Fills" section, for fill cards only:

```
Fills
  Fills left            5 of 8
  Used on dives         2
  Other fills used      [-] 1 [+]
  Price per fill        EUR 9.38
  Expires               12 Mar 2027 (in 77 days)
  Dives on this card
    #412  14 Dec 2026  Vobster Quay        1 fill
    #409  30 Nov 2026  Stoney Cove         1 fill
```

"Other fills used" is changed in place. Rows with nothing to show are left
out. The dive list is newest first, opens the dive on tap, and beyond ten
rows collapses behind "Show all" (a 100-fill card must stay usable). Gas
kind, capacity and expiry are edited with the item's other attributes.

Sections that describe worn gear are hidden for a card: exposure (dives and
hours), components, service clocks and the gear passport. Notes, photos,
observations and purchase details stay.

### Tank editor

A "Fill card" picker and a "Fills" number, shown only when the picker
would list at least one card for this dive (by the rule below) or the tank
already has a link, and never on a hose row or a planned dive. A diver
whose cards are all used up, retired or only on a wishlist sees no picker.

- Picker entries: None; then cards of the tank's gas kind; then the rest.
  Each shows its name, fills left and expiry text. A card is listed when it
  is active, has fills left and the dive is not after its expiry date; the
  tank's current card is always listed. The cards are those the dive's own
  profile owns or has shared with it. One it can no longer use is listed
  only for a tank stored with it, and never suggested.
- Picking a card sets Fills to 1, or 2 when the tank's role is twin set.
  The diver can change it. Fills is hidden while no card is picked.
- Kind match: an air mix matches Air cards, nitrox matches Nitrox, any
  helium matches Trimix. Any-gas cards follow kind matches. Pure oxygen
  matches only Any-gas cards.

### Suggestion

While a dive's tanks are being edited, a tank shows a one-tap line, "Use
{card}? (N left)", when all of these hold:

- the tank has no card, is not a hose row, has no trip cylinder link and
  the diver has not dismissed the line in this edit;
- a card matching the tank's mix (by the rule above) is active and has
  fills left;
- the dive is on or after the card's purchase date, when it has one, and
  not after its expiry date, when it has one.

With several candidates the suggested card is the one expiring soonest,
then the one bought earliest. Tapping links the card with the default
count. Nothing is linked without the tap; this differs on purpose from the
trip cylinder suggestion, which is applied and marked.

### Dive detail

- Cylinders card: a tank with a card shows "Fill card: {name}, N fills"
  (the count is left out at 1), opening the card on tap.
- Details, Cost (read-only and in the Cost editor): when any tank has a
  card, a line "Fills from cards: N fills, {money}" under the dive's cost,
  one amount per currency, the money left out when no card has a price per
  fill. The dive's own cost and any package line are unchanged.

### Insights and reports

- Dive spending gains a source per fill card with a price that the diver
  bought (any status but wanted): the card's price, dated by its purchase
  date or else its creation, filed under its seller dive centre, with no
  trip or dive. It adds to the totals, by year and by centre included, and
  is left out of the per-dive figure: being filled from a card does not put
  a dive in that figure's count, so the price would inflate the average.
- A card is left out of Cost of ownership, the inventory value (on screen
  and in the inventory PDF's total), the equipment summary's value and the
  idle gear report.
- The gear CSV and UDDF equipment exports and the inventory PDF list a card
  like any other gear item, attributes included, without tank links.

### Kept out of worn-gear screens

A fill card is not offered in the dive gear picker (including its reuse by
the planner, weight rig, bulk edit and checklists) or the set editor,
weighs nothing in buoyancy, sits in no figure zone, gets no auto-attached
service clock and is skipped by the condition findings pass. It stays
available in trip packing. Batteries and bags keep today's behaviour.

## Expiry reminder

Modelled on the document expiry reminder: one notification 30 days before
and one on the expiry day, at the diver's reminder time, only when
notifications are on, on iOS and Android.

A card is reminded about while it is active, has an expiry date in the
future and is not used up (a card with no capacity counts as having fills
left). The reminder opens the card's detail page.

It is rescheduled by the full scheduling pass, when a card is saved, and
when a tank link changes a card between used up and not; it is cancelled
when the expiry is cleared, the card is used up, retired or deleted.
`updateForEquipment` cancels every reminder of an item and re-arms only
service clocks today, so it must re-arm the card reminder too. Title and
body are localized.

## Constraints

- Counts and money respect the diver's settings: `formatMoney`, the
  diver's date format, localized number entry (`readNumber`).
- All new text is localized in every shipped locale.
- Colours, type, spacing and radii come from `docs/developer/ui-conventions.md`.
- The range to build for: no cards at all; one single-fill card; thirty
  cards, most used up; a 100-fill card; a long card name; a trimix dive
  with a twin set and two stages drawing from two cards; phone and desktop
  widths.
- New files stay under the 800-line guard; `tank_editor.dart` is already
  near 1,800 lines, so the picker goes in its own file.
- TDD throughout. Screenshots, before and after, for each screen above.

## Left to the builder

- The rung number, file placement and helper names.
- The card's icon, the Android notification channel (new or shared) and
  the notification id scheme.
- Widget structure of the Fills section, the picker and the suggestion
  line, within the layouts above.
- Whether changing a gear item's type away from fill card clears its tank
  links at once or leaves them to be dropped by the next tank write; a link
  to an item that is not a fill card is always read as no card.
- Which importers, if any, map a source's "fill card" label to the type.
- Exposing `fillCardId` and `fillCardFills` read-only in the agent access
  dive document (and regenerating the SQL column notes); agent tank writes
  do not set them, as with the trip cylinder link.
