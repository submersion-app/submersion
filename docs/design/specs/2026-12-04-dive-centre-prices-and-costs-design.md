# Dive centre prices, trip and dive costs, centre tags (#5286)

Release: v1.8.8. Issue: #5286 ("More details on dive centres").

## Intent

The issue asks for two things on a dive centre: a price table (one dive, a
10-dive package, gear rental, editable predefined kinds plus the diver's own
rows such as "13 dives" or a fee for one site) and a status such as "want to
try" or "avoid".

Asked what a diver uses prices for, the answer was all of: comparing centres
while planning, estimating what a trip will cost, and recording what was
actually paid. All three ship in this one PR, decided in design.

## Goals

1. A price list on every dive centre: predefined kinds and custom rows, each
   with its own currency, plus an "as of" date for the list.
2. Centre tags: "dive centres" becomes a tag scope, so "want to try" and
   "avoid" work as site tags do.
3. Comparing centres: the centre list shows a centre's single-dive price and
   can sort by it.
4. What was paid: a trip has a Costs list of lines, each Planned or Paid; a
   dive (on a trip or not) can carry its own cost.
5. Trip estimate: from a centre's prices, the trip suggests the cheapest mix
   of singles and packages for its expected dives, which the diver adjusts
   and adds as Planned lines.
6. Insights: a "Dive spending" section, one currency at a time.

## Non-goals

- Currency conversion or exchange rates. Amounts never add across
  currencies; every total is per currency (the precedent set by the gear
  cost-of-ownership insight).
- Price history. The list has one "as of" date; editing a price overwrites
  it. Planned and paid lines keep the amount they were made with.
- Splitting a cost between buddies, receipts (documents already attach to
  trips and centres), importing prices from a website.
- Import and export formats (UDDF, CSV) for the new fields.

## Anti-goals (a failure even if it technically works)

- A cost stored on a dive or trip that the diver never entered or confirmed.
  Price-list values are offered as a one-tap fill, never written silently.
- Any total that adds two currencies together.
- Planned lines counted as money spent (in paid totals, per-dive cost or
  Insights).
- A fill cost counted twice (once as a fill event, again as a typed line).
  Fills marked as part of a package stay out of totals, as they already do
  (`trip_gas_record_builder.dart`). The "from price list" fill is not
  offered on a dive whose trip already has a Paid divePackage line from the
  dive's centre. Beyond that, typed lines and dive costs are trusted to be
  separate money.

## Constraints

- Schema is v411 today; this adds one rung. Tables in
  `lib/core/database/tables/`, the rung in `lib/core/database/migrations/`,
  never in `database.dart`.
- Every new table and column syncs, with HLC, through the existing sync
  serializers; centre prices and tag links are children of the centre, trip
  cost lines are children of the trip, following the clockless child design
  (#1769): a child change never re-stamps its parent.
- The new tag scope follows the tag scope registry (`tag_scope_tables.dart`):
  a new `applies_to_centers` flag on `tags` and a `dive_center_tags`
  junction. Existing tags do not gain the scope (default false), as with
  every earlier scope; tags created afterwards are offered everywhere
  (#4407), centres included.
- Currency handling reuses `lib/core/utils/currency.dart`: the currency
  picker leads with the diver's preferred currencies, a null currency means
  the diver's default currency (as fill and service costs already do).
- UI follows `docs/developer/ui-conventions.md`; every string localised.
- Amounts respect the diver's locale for formatting (`formatMoney`).

## Approaches considered

- **A. A table per concept (chosen).** `dive_center_prices`, `trip_costs`,
  `cost`/`cost_currency` columns on `dives`, `dive_center_tags`. Matches how
  rental notes and fills are stored; SQL can sum and sort; four synced
  additions and one rung.
- **B. Prices as a JSON column on the centre.** One field to sync, but no
  sorting by price and "from this price" links point into JSON. Rejected.
- **C. One shared expenses table** for trip lines and dive costs. One place
  to sum, but every dive list needs a join to show a cost, and a dive's cost
  stops being one value. Rejected.

## Design

### Data

**`dive_center_prices`** (new): `id`, `dive_center_id` (FK, cascade),
`kind` (text enum), `label` (text, nullable: null shows the kind's localised
name), `dive_count` (int, nullable: packages only; a single dive is 1),
`unit` (text enum: perDive, perDay, perFill, each), `amount` (real),
`currency` (text, nullable = diver default), `notes` (text, default ''),
`sort_order` (int), `created_at`, `updated_at`, `hlc`.

Kinds: `singleDive`, `divePackage`, `gearRental`, `nitrox`, `boatFee`,
`parkFee`, `course`, `custom`. Each kind has a default unit (singleDive and
perDive, divePackage each (the amount is the package total: EUR 400 for
10 dives, with EUR 40 / dive derived from `dive_count`), gearRental perDay, nitrox perFill, the rest each); the
diver may change it. An unknown stored kind or unit reads as `custom` /
`each`.

**`dive_centers.prices_as_of`** (new column, int date, nullable): when the
diver last checked the list.

**`trip_costs`** (new): `id`, `trip_id` (references trips with no
cascade, deleted by the trip repository as its other children are),
`diver_id` (the profile that entered the line), `dive_center_id`
(nullable, set null on centre delete), `source_price_id` (nullable, no FK:
the price may later change or vanish), `kind` (same enum), `description`
(text), `quantity` (real, default 1), `unit_amount` (real), `currency`
(nullable = diver default), `status` (text: planned, paid), `paid_on`
(date, required when paid; defaults to the trip's start date when a line
is added as Paid, and to today when a Planned line is marked Paid), `notes`, `sort_order`, `created_at`, `updated_at`, `hlc`.
A line's total is `quantity * unit_amount`.

**`dives.cost`** (real, nullable) and **`dives.cost_currency`** (text,
nullable = diver default).

**`tags.applies_to_centers`** (bool, default false) and
**`dive_center_tags`** (junction per the registry: `id`, `dive_center_id`,
`tag_id`, `created_at`, `hlc`).

### Centre page: Prices card

A new card on the centre detail page, edited like the other cards (unified
editing, its own card id). View mode:

```
Prices                          as of Mar 2026
  Single dive ................. EUR 45
  10-dive package ............. EUR 400   (EUR 40 / dive)
  Full gear rental ............ EUR 25 / day
  Nitrox fill ................. EUR 8 / fill
  Marine park fee (Ras Mo.) ... EGP 150
```

- Hidden in view mode when the centre has no prices; offered in edit mode
  and in the new-centre flow.
- Edit mode: rows can be reordered, edited and removed. "Add price" offers
  the predefined kinds and Custom. A package asks for its dive count. Each
  row's currency defaults to the currency of the last row added on this
  centre, else the diver's default.
- A package shows its per-dive price beside it.
- Long lists (30 rows) scroll with the page; long custom labels wrap.

### Centre tags

Centres get a tags row on the detail page and in the header editor, the same
widget sites use. Manage Tags gains the "Dive centres" scope (name, use-for
checkbox, count, narrowing line) through the exhaustive scope switches. The
centre list's filtering gains tags where the site list has them.

### Centre list: comparing

The list tile shows the single-dive price when the centre has one. A new
sort, "Single-dive price", orders centres by currency (the diver's default
currency first, then the others alphabetically) and within a currency by
amount; centres without a single-dive price come last. Packages do not take
part in the sort.

### Trip page: Costs

A seventh trip tab, **Costs**, after Dives (`TripDetailTab.costs`):

```
Costs
  [Paid]    10-dive package   Blue Ocean   EUR 400
  [Paid]    Gear rental x5    Blue Ocean   EUR 125
  [Planned] Nitrox x10        Blue Ocean   EUR  80
  [Fill]    3 fills (from cylinders)       EUR  24
  [Dive]    Dive #413 (own cost)           EUR  45
  -------------------------------------------------
  EUR   Paid 594   Planned 80   Per dive 54.00 (11 dives)
  EGP   Paid 300
  [Add line]  [Estimate from prices]
```

- Shared trips: each diver profile sees and totals only the lines it
  entered (`diver_id`). Fills stay trip-level, as today.
- Side trips: a parent trip's Costs include its side trips' lines, fills
  and dive costs (labelled with the side trip), matching how the parent
  already counts side-trip dives (`tripDivesScopeSql`). A side trip shows
  only its own.
- Lines: tap to edit; mark Planned as Paid (sets `paid_on` to today,
  amount stays editable). Add line asks for description, centre (optional),
  kind, quantity, amount, currency, status.
- Fill rows come from the trip's cylinder events with a cost, read-only here
  (edited in Cylinders). Dive rows are dives on this trip with their own
  cost, read-only here (edited on the dive).
- Totals per currency: Paid (paid lines + fills + dive costs), Planned, and
  per dive = Paid divided by the trip's logged dives (shown only when there
  is at least one logged dive).
- Empty state explains what the tab is for, with both buttons.

### Trip estimate

"Estimate from prices" asks for a centre (the trip's centres first: those on
its dives and lines), then shows its prices with a suggested mix for the
trip's expected dives: the trip's `expectedDives` (shared with the
scrubber margin estimate) when set, else trip days times
`divesPerDayTarget` when that is set, else the trip's logged dive count,
else blank for the diver to type. Always editable in the sheet; this
whole-trip fallback is new code:

```
Estimate for 12 dives at Blue Ocean
  Suggested: 10-dive package x1   EUR 400
             Single dive x2       EUR  90
             = EUR 490 (12 singles: EUR 540)
  [ ] Gear rental / day   EUR 25   qty _
  [ ] Nitrox fill         EUR  8   qty _
                     Add as planned lines
```

- The suggestion is the cheapest combination of singleDive and divePackage
  rows covering at least N dives, computed exactly by a pure function (an
  unbounded knapsack over dive counts). Buying more dives than needed is
  allowed when it is cheaper. Only rows in one currency combine; when a
  centre prices dives in more than one currency, the sheet offers a
  currency choice.
- Every quantity is editable before adding. Added lines are Planned, carry
  `source_price_id`, and keep their amounts if the price list changes later.

### Dive cost

The dive's Details card gains a Cost row beside the centre and trip rows:
amount and currency. When the dive has a centre with a singleDive price and
no cost of its own, the row offers "EUR 45 from price list" as a one-tap
fill. Nothing is stored until the diver taps it or types a value. The dive
detail view shows the cost when set. Bulk edit gains the cost too, as it has
the centre.

### Insights: Dive spending

A section built like the gear cost-of-ownership section: a currency
dropdown (the largest first), total spent, spending by year, by centre, and
per dive. Its sources are the profile's own paid trip lines (filed by
`paid_on`), fills with a cost on its trips (by fill date, package fills
excluded), and dive costs (by dive date). Planned lines never count. Per
dive divides by the dives that have a cost behind them: dives with their own
cost plus the logged dives of trips with paid lines or fills.

### Sync, backup, deletion

- New tables and columns join the sync serializers, change log and backup
  as their siblings do. Price rows and centre tag links are clockless
  children of the centre; trip cost lines of the trip.
- Deleting a centre deletes its prices and tag links; trip lines keep their
  amounts and lose the centre link. Deleting a trip deletes its lines.
  There is no centre merge flow, so none is extended.

### Agent access

Agent access gains write families for centre prices, trip cost lines, a
dive's cost and centre tag links, as other diving records have, so
`agent_write_coverage_test.dart` passes without exemptions (the exempt
list's policy keeps diving records out of it). Reads follow the existing
centre, trip and dive read families.

## Range checks

- A centre with no prices, one price, and 30; a trip with no lines and 50;
  a trip spending in three currencies; a diver with 15,000 dives in
  Insights; long custom labels; phone and desktop widths on the centre page,
  the trip Costs tab and the estimate sheet.

## Left to the builder

- Exact widget composition, card ids and file split (within the 800-line
  limit; `dive_center_detail_page.dart` is already 761 lines).
- Where the Insights section sits among existing categories.
- Sync serializer and change-log registration details, following existing
  sibling tables.
