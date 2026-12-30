# Equipment sale record: price and buyer beside "Sold on"

Source: issue #6254 ("There is no equipment object sold-on date (or it's not
very discoverable)").

## Intent

A gear item records its purchase in full (date, price, currency, seller) but a
sale only as a date. The reporter wants a sold item to carry fields matching
the purchase ones, "date, price, purchaser at least", and "Owned for" worked
out from the two dates.

Part of this is already in the app. Since #5640 a sold item has a **Sold on**
date under its status, and "Owned for" runs from the purchase to that date.
What is missing is the price and the buyer, and the reporter did not find the
date. The new fields therefore open right under the status, where the diver
has just chosen Sold.

## Goals

- A sold item records its sale price, with a currency, and its buyer.
- The buyer is a linked buddy, a linked dive centre or a typed name, exactly
  as the seller is.
- Choosing Sold in the editor shows the whole sale at once: date, price,
  currency, buyer.
- The item page shows the sale as its own group beside Purchase.
- A buddy's page lists gear sold to them; a dive centre's page lists gear sold
  to it.
- Deleting a buddy or centre, or merging buddies, never loses the buyer's
  name. (The app has no dive centre merge.)

## Non-goals

- No ownership chain: one sale per item, the diver's own.
- No profit, loss, net cost or proceeds figure. Cost of ownership, the
  inventory report and the spending insight stay as they are.
- No sale record for Retired or Lost gear, which keep only their date.
- No new gear list columns, sorting or filters for the sale.
- No "create buddy from buyer" action, and no message to the buyer.

This reverses two earlier non-goals: "No resale or ownership chain ('sold to
Lars')" in `2026-11-28-equipment-seller-design.md` (the resale half; the chain
stays out) and, in part, "No current value, depreciation or resale proceeds"
in `2026-10-31-equipment-reports-design.md` (the price is now recorded, still
not reported on).

## Anti-goals

- An item that is not Sold must never show or export a sale.
- A mistaken status change, undone before saving, must not lose what was
  stored or typed: price, currency, buyer or date.
- The Seller field must behave exactly as before.

## Decisions (made with the maintainer)

1. **Buyer mirrors the seller:** a buddy, a saved dive centre, or a typed
   name.
2. **Storage mirrors the purchase:** new `equipment` columns in one migration,
   with the buyer's name kept in an attribute as `retailer` keeps the
   seller's.
3. **Editor placement:** under the status, not in a section after Purchase
   information.

Proposed, for approval with this document:

4. **Changing Retired or Lost gear to Sold dates the sale today**, in place of
   the retirement date. See "The Sold on date".

## Approaches considered

### Storage

| | Approach | Trade-off | Outcome |
|---|---|---|---|
| 1 | Buyer links, sale price and currency as `equipment` columns | Matches the purchase in every path that already handles it, and the links get real foreign keys. Costs a migration, and devices must update before they sync again. | **Chosen** |
| 2 | Links as columns, price and currency as attributes | Saves two columns but not the migration, and money would live in two shapes. `value_unit` means a display unit, not a currency. | Dropped |
| 3 | A separate sales table, one row per item | Room for repeated sales nobody asked for; a new synced entity for the same screen. | Dropped |

### Editor placement

| | Approach | Trade-off | Outcome |
|---|---|---|---|
| 1 | Under the status | Everything appears where the diver just tapped. Purchase and sale sit apart. | **Chosen** |
| 2 | A "Sale information" section after Purchase information | Tidier pairing, but off screen on a phone after choosing Sold, which is the reporter's complaint. | Dropped |

## Design

### Data

New nullable columns on `Equipment`:

| Column | Type | Notes |
|---|---|---|
| `buyer_buddy_id` | text, references `buddies`, SET NULL | |
| `buyer_dive_center_id` | text, references `dive_centers`, SET NULL | |
| `sale_price` | real | Zero is a real value: given away |
| `sale_currency` | text | Set exactly when `sale_price` is |

- The buyer's name is a curated text attribute, key `buyer`, in
  `AttributeGroup.ownership`, present for every type. No generic attribute
  section draws that group, so the editor and the item page draw it
  themselves.
- The date stays where it is: the `ownership_end_date` attribute.
- One migration rung, no backfill, with the idempotent `beforeOpen` backstop,
  following `_assertEquipmentSellerColumns`. Number **780**: main is at 700
  and open PRs claim 701, 702, 730, 740, 750 and 760. Re-check on every merge
  from main.
- `minimumCompatibleSchemaVersion` moves to 780, for the reason v690 gives: an
  older device would drop the sale and later publish it as empty, erasing it
  everywhere. Older devices stop syncing until they update.
- `EquipmentItem` gains the four fields, a `buyer` getter, a `hasSale` helper,
  and `copyWith` / equality / mapping support.

### One rule for when a sale exists

**An item whose status is not Sold has no sale.** One pure domain function
returns an item without its four sale fields and `buyer` attribute unless the
status is `sold`. It is applied:

- in the repository's create and update, so the editor, agent writes, clones
  and imports all pass through it;
- in `nextItem` for agent writes, so the plan the diver approves shows the
  sale being cleared.

The repository's direct status writes (`retireEquipment`,
`reactivateEquipment`, `setStatusForMany`) clear the same fields in the
transaction they already use, and stage the attribute's deletion.

The editor does **not** clear on a status change. It hides the fields and
leaves the values in the sitting, so Sold to Retired and back shows them
again. The rule applies on save. A field that is hidden never blocks a save,
even if its text is not a valid number.

Sync writes rows without the repository, and `buyer` syncs as its own record,
so resolving a conflict can leave a buyer on gear that is not Sold. Readers
therefore check the status too: the entity's sale getters return nothing
unless the item is Sold, and the exports and the "Sold to" lists read through
them (the CSV Attributes column leaves `buyer` out for such an item). The
leftover goes at the item's next save. There is no repair step after a sync.

### The Sold on date

Two changes to the shared end-date rule (`ownership_end.dart`,
`gear_status_change.dart`):

- **Into Sold from Retired or Lost** the date becomes today, not the date the
  item was retired. Gear retired in 2023 and sold now would otherwise read
  "Sold on 2023" beside today's price and buyer, and sort there in the "Sold
  to" lists. Changing back in the same sitting returns the earlier date. This
  replaces part of decision 2 in `2026-12-11-equipment-ownership-end-date.md`,
  which kept the date and left the diver to correct it. Agent writes follow
  the same rule. Changes into Retired or Lost keep an existing date as today.
- **A date typed in the sitting comes back** when the status returns to the
  one it was typed under. Today only a stored date does; a typed one is
  replaced by today's.

### The buyer's links

The rules the seller has, for the buyer:

- At most one of the two links is set; the repository refuses both.
- A link is written with the name beside it; a change to `buyer` from outside
  the field (an agent, an import) is a typed buyer and drops the link; saving
  a linked item refreshes the name.
- A link resolves only against the viewing diver's own buddies and centres;
  elsewhere the stored name reads as plain text.
- A typed name equal to a buddy's name stays typed.
- The same buddy may be both seller and buyer of one item. Clearing or moving
  one role never touches the other.

`equipment_seller_links.dart`, `equipment_seller_rules.dart` and
`resolveEquipmentSeller` are extended to take the role (seller or buyer)
rather than copied. Each existing caller then handles both roles: buddy
delete, bulk delete, merge and its undo, buddy conversion, dive centre
delete, diver delete.

### Editor

Under the Status dropdown, for Sold only:

1. **Sold on**, the existing field, prefilled with today on the status change.
2. **Sale price** and **Currency** on one row, built as the purchase pair is:
   same symbol prefix, currency menu, number parsing and error text. With no
   sale currency stored, it starts on the item's purchase currency when the
   item has a purchase price, else the diver's default. A currency alone is
   not saved and does not make the sitting dirty.
3. **Buyer**, the Seller field made to take its label, keys and clear tooltip.

Retired and Lost show their date alone, as today. The fields belong to the
Details card's sitting, so save, discard and the change log apply.

### Item page

- A sold item gets a **Sale** group after Purchase in the Details card: Sold
  on, Sale price, Buyer. Rows with no value are left out, and the group with
  them.
- The Sold on row moves there from About. Retired on and Lost on stay in
  About, as does Owned for wherever it shows today.
- A linked buyer has the kind icon and opens that buddy or centre.
- Amounts use `formatMoney`, dates the diver's own format.

### Buddy and dive centre pages

`GearBoughtFromSection` gains a direction. Buddy page: "Sold to <name>"; dive
centre page: "Sold here". Each sits directly after its "Bought" counterpart
and lists Sold items whose buyer link names that buddy or centre, newest sale
first, undated last by name, first 5 then "Show all (n)". The row shows the
sale date instead of the purchase date and does not repeat the Sold status.
Hidden when empty.

### Sync

- The columns travel with the equipment row.
- Both links join the FK reference map in `sync_service.dart` as
  `nullable: true`, and `conflict_reference.dart`.
- The conflict screen labels all four fields and `buyer`, and resolves the
  links to names.

### Import and export

- **CSV:** `Sale Price` and `Sale Currency` appended after `Status`, the
  currency blank with no price, read back by the Submersion CSV parser. The
  date and the buyer already travel in the Attributes column.
- **UDDF:** `saleprice` and `salecurrency` where `purchaseprice` is written,
  so a file made to share omits them. `soldto` (the name) in a full backup
  only, as `borrowedfrom` is, because it can name a person.
- Links are not exported, as the seller's are not.
- The PDF inventory is unchanged.

### Agent access

- `sale_price` and `sale_currency` are writable; the buyer's name is writable
  as the `buyer` attribute; the two links are readable only.
- Writing any of them for an item that is not, and is not being, set to Sold
  is refused with a reason, rather than silently dropped.
- Regenerate `sql_column_notes.generated.dart`.

### Clone, fold, replace, transfer

- **Clone** keeps the sale with the status, as it keeps the purchase, the
  seller and the end date.
- **Fold** (two rows for one device): when both rows are Sold, the survivor
  fills in what it lacks, part by part as the purchase does. Price with its
  currency is one part, the buyer's link with its name another, the date a
  third. When either row is not Sold, the folded row's price and buyer are
  dropped rather than moved onto gear that is not sold.
- **Replace part** and **profile transfer** need nothing new.

### Labels

New strings in all 11 locales: the Sale group title, Sale price, Buyer, clear
buyer, "Sold to {name}", "Sold here", and the conflict and CSV labels where
those are localised. "Sold on" is reused.

### User guide

`docs/user/equipment.md` gains a short passage on recording a sale.

## Follow-up included

A UDDF backup carries neither the end-of-ownership date nor the seller's
name, so restoring one loses "Sold on" (and with it "Owned for") and the
seller. The sale would come back with a price and buyer but no date. This
change also writes and reads `ownershipenddate` (left out of shared files,
like the purchase date) and `seller` (full backup only, like `soldto`).

## Left to the builder

- Names of the role type, the rule function and the test files.
- How the Seller widget is generalised, provided its keys stay the same.
- Whether the price and currency row becomes one widget shared with the
  purchase.

## Tests

- Migration: from 700 to 780, idempotent, and a database with no buddies or
  centres table.
- Save rule: each non-Sold status, create, update, retire, reactivate, bulk
  status, clone; the deletion is staged for sync.
- Links: delete, bulk delete, merge and undo, conversion, centre delete and
  diver delete, for the buyer alone and for one buddy in both roles.
- Every existing seller test passes unchanged.
- Sync: round trip, a dangling link cleared, an older payload without the
  columns keeps local values.
- CSV and UDDF: round trip; a shared UDDF file holds no sale price, date,
  seller or buyer.
- Agent: write, refusal on unsold gear, plan shows a cleared sale.
- Readers: a stray buyer on unsold gear is neither shown nor exported.
- Date: Retired to Sold gives today and back gives the old date; Retired to
  Lost keeps it; a typed date survives a round trip; agent writes agree.
- Fold: price only, buyer only, both, and one row not Sold.
- Editor: fields for Sold only; Sold to Retired and back keeps typed values;
  hidden invalid price does not block a save; price of zero.
- Item page: Sale group with all, some and no values; date in About for
  Retired and Lost; linked buyer opens the page.
- Buddy and centre sections at 0, 1 and many items.
- Layout at phone and desktop width, with a long buyer name and a large
  price.
